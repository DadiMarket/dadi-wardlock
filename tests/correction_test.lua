for _, file in ipairs({ "shared/clothing_list.lua", "server/clothing_list.lua", "server/packs.lua",
  "server/registry.lua", "server/converter.lua", "server/illenium.lua",
  "server/qb_clothing.lua", "server/correction.lua" }) do dofile(file) end
local Correction, List = Wardlock.Correction, Wardlock.ClothingList
local Json, sample = dofile("tests/sample_json.lua"), dofile("tests/sample_list.lua")
local M = "mp_m_freemode_01"

local function same(got, want, name)
  assert(got == want, ("%s: got %s, want %s"):format(name or "", tostring(got), tostring(want)))
end
-- A list where every component slot has these collections: { name, how many garments }.
local function build(...)
  local list = sample()
  for _, ped in pairs(list.peds) do
    ped.collections = {}
    for c, item in ipairs({ ... }) do ped.collections[c] = item[1] end
    for kind, slots in pairs(List.slots) do
      for i = 1, slots do
        local slot = { total = 0, textures = {} }
        for c, item in ipairs({ ... }) do
          slot.textures[c] = {}
          for g = 1, kind == "component" and item[2] or 0 do slot.textures[c][g] = 1 end
          slot.total = slot.total + #slot.textures[c]
        end
        ped[kind][i] = slot
      end
    end
  end
  return assert(List.check(list))
end
-- The jacket 412 is of `my_pack`. With the DLC it is 432, and with `other` before, 437.
local before = build({ "", 400 }, { "my_pack", 20 })
local after = build({ "", 400 }, { "dlc", 20 }, { "my_pack", 20 })
local later = build({ "", 400 }, { "other", 5 }, { "dlc", 20 }, { "my_pack", 20 })
local without = build({ "", 400 })

local function jacket(number, extra)
  local item = { component_id = 11, drawable = number, texture = 0 }
  for key, value in pairs(extra or {}) do item[key] = value end
  return Json.encode({ item })
end
local function skin(number)
  return Json.encode({ model = M, components = Json.decode(jacket(number)), props = {}, hair = { style = 0 } })
end

-- The queries of the correction, on tables in memory. The ones of server/backup.lua have their own test.
local world
local function start(version, ...)
  local registry = Wardlock.Registry.load(dofile("tests/fake_database.lua")())
  for _, list in ipairs({ ... }) do assert(registry:register(list)) end
  world = {
    registry = registry, corrections = {}, copies = {}, kept = {}, writes = 0, version = version,
    types = { playerskins = { id = "int", model = "varchar", skin = "text" },
      player_outfits = { id = "int", model = "varchar", components = "text", props = "text" } },
    sizes = {},
    tables = { playerskins = {}, player_outfits = {} },
  }
end
local db = {}
function db.query(sql, values)
  if world.broken then error("no connection") end
  if sql:find("CREATE TABLE", 1, true) then return {} end
  if sql:find("SELECT `run` FROM `wardlock_corrections`", 1, true) then
    assert(sql:find("`version` = ? AND `finished_at` IS NOT NULL ORDER BY `id` DESC LIMIT 1", 1, true))
    for i = #world.corrections, 1, -1 do
      local row = world.corrections[i]
      if row.version == values[1] and row.finished then return { { run = row.run } } end
    end
    return {}
  end
  if sql:find("FROM `wardlock_corrections`", 1, true) then
    local rows = {}
    for i, row in ipairs(world.corrections) do
      rows[i] = { run = row.run, version = row.version, to_list = row.to, finished = row.finished and 1 or 0 }
    end
    return rows
  end
  if sql:find("SELECT DISTINCT `%w+` AS `owner`") then
    local rows, seen, asked = {}, {}, {}
    assert(#values <= 100 and select(2, sql:gsub("?", "")) == #values)
    for _, record in ipairs(values) do asked[record] = true end
    local column, name, key = sql:match("`(%w+)` AS `owner` FROM `([%w_]+)` WHERE `(%w+)` IN")
    for _, row in ipairs(world.tables[name]) do
      if asked[tostring(row[key])] and not seen[row[column]] then
        seen[row[column]], rows[#rows + 1] = true, { owner = row[column] }
      end
    end
    return rows
  end
  if sql:find("OFFSET ?", 1, true) then -- a page of the garments of a run
    local rows, skip = {}, values[2]
    local limit = tonumber(sql:match("LIMIT (%d+)"))
    assert(limit < 1000)
    for _, row in ipairs(world.kept) do
      if row.run == values[1] then
        skip = skip - 1
        if skip < 0 and #rows < limit then
          rows[#rows + 1] = { table_name = row.table, record = row.record, ped = row.ped, kind = row.kind,
            slot = row.slot, number = row.number, list = row.list }
        end
      end
    end
    return rows
  end
  if sql:find("information_schema", 1, true) then
    local rows, asked = {}, {}
    for _, name in ipairs(values) do asked[name] = true end
    for name, columns in pairs(world.types) do
      for field, kind in pairs(columns) do
        if asked[name] then rows[#rows + 1] = { name = name, field = field, kind = kind, size = world.sizes[field] } end
      end
    end
    return rows
  end
  if sql:find("FROM `wardlock_%l+`") or sql:find("FROM `wardlock_kept_garments`", 1, true) then
    -- values: the table, the records of the page and the run
    local rows, asked = {}, {}
    assert(select(2, sql:gsub("?", "")) == #values, "wrong number of values")
    for i = 2, #values - 1 do asked[values[i]] = true end
    for _, row in ipairs(sql:find("wardlock_backups", 1, true) and world.copies or world.kept) do
      if row.table == values[1] and row.run == values[#values] and asked[row.record] then rows[#rows + 1] = row end
    end
    return rows
  end
  local name, key, limit = sql:match("FROM `([%w_]+)` .-ORDER BY `([%w_]+)` LIMIT (%d+)$")
  local rows = {}
  assert((values[1] ~= nil) == (sql:find("> ?", 1, true) ~= nil), sql)
  for _, row in ipairs(world.tables[name]) do
    if (values[1] == nil or row[key] > values[1]) and #rows < tonumber(limit) then
      local copy = {}
      for column in sql:match("^SELECT (.-) FROM"):gmatch("`([%w_]+)`") do copy[column] = row[column] end
      rows[#rows + 1] = copy
    end
  end
  return rows
end
function db.update(sql, values)
  if sql:find("^INSERT IGNORE INTO `wardlock_kept_garments`") then
    assert(#values > 0 and #values % 8 == 0 and select(2, sql:gsub("?", "")) == #values)
    for i = 1, #values, 8 do
      local v = table.move(values, i, i + 7, 1, {})
      local row = { run = v[1], table = v[2], record = v[3], ped = v[4], kind = v[5], slot = v[6], number = v[7],
        list = v[8] }
      local repeated = false
      for _, other in ipairs(world.kept) do
        local equal = true
        for key, value in pairs(row) do equal = equal and (key == "list" or other[key] == value) end
        repeated = repeated or equal
      end
      if not repeated then world.kept[#world.kept + 1] = row end
    end
    return #values // 8
  end
  if sql:find("^DELETE FROM `wardlock_kept_garments`") then
    assert(sql:find("`version` = 5 AND `finished_at` IS NOT NULL ORDER BY `id` DESC LIMIT 1", 1, true))
    assert(#values == 2 and select(2, sql:gsub("?", "")) == 2)
    local last, left = nil, {}
    for _, row in ipairs(world.corrections) do if row.version == 5 and row.finished then last = row.run end end
    for _, row in ipairs(world.kept) do
      if row.run ~= last or row.table ~= values[1] or row.record ~= values[2] then left[#left + 1] = row end
    end
    local deleted = #world.kept - #left
    world.kept = left
    return deleted
  end
  if sql:find("^INSERT IGNORE INTO `wardlock_corrections`") then
    for _, row in ipairs(world.corrections) do if row.run == values[1] then return 0 end end
    world.corrections[#world.corrections + 1] =
      { run = values[1], version = values[2], from = values[3], to = values[4] }
    return 1
  end
  for _, row in ipairs(world.corrections) do
    if row.run == values[1] then
      row.finished = true
      return 1
    end
  end
  return 0
end
local function find(name, record)
  for _, row in ipairs(world.tables[name]) do
    if tostring(row.id or row.identifier) == tostring(record) then return row end
  end
end
Wardlock.Backup = {
  apply = function(_, run, change)
    if world.onApply then world.onApply(change) end
    if world.fail == change.record then return nil, "the transaction failed" end
    for _, copy in ipairs(world.copies) do
      assert(copy.run ~= run or copy.table ~= change.table or copy.record ~= tostring(change.record), "changed twice")
    end
    local row = find(change.table, change.record)
    for _, column in ipairs(change.columns) do if row[column.name] ~= column.from then return "skipped" end end
    world.copies[#world.copies + 1] =
      { run = run, table = change.table, record = tostring(change.record), columns = change.columns }
    for _, column in ipairs(change.columns) do row[column.name] = column.to end
    world.writes = world.writes + 1
    return "changed"
  end,
}

local function correct(options, errors)
  options = options or {}
  options.version = options.version or world.version
  return Correction.run({ db = db, registry = world.registry, json = Json, configErrors = errors or {} }, options)
end
local function outfit(id, components, model)
  world.tables.player_outfits[#world.tables.player_outfits + 1] =
    { id = id, model = model or M, components = components, props = "[]" }
end
local function counts(report)
  local r, g = report.records, report.garments
  return ("%d read, %d changed, %d unchanged, %d already, %d skipped, %d failed; %d converted, %d right, %d missing, "
    .. "%d uncertain"):format(r.read, r.changed, r.unchanged, r.already, r.skipped, r.failed, g.converted, g.right,
    g.missing, g.uncertain)
end
local function refused(text, ...)
  local report, reason = correct(...)
  assert(report == nil and reason:find(text, 1, true), tostring(reason))
end

-- 5.x: the numbers of list 1 become the ones of list 2.
local function example()
  start(5, before, after)
  world.tables.playerskins[1] = { id = 1, model = M, skin = skin(412) }
  outfit(1, jacket(412))
  outfit(2, jacket(3))
  outfit(3, jacket(900))
  outfit(4, "broken")
  outfit(5, jacket(1), "a_m_y_beach_01")
end
example()
local dry = assert(correct({ dryRun = true }))
same(counts(dry), "6 read, 2 changed, 4 unchanged, 0 already, 0 skipped, 0 failed; 2 converted, 2 right, 0 missing, "
  .. "1 uncertain")
same(dry.finished, false)
same(world.writes, 0, "a dry run writes nothing")
same(#world.corrections + #world.kept, 0, "a dry run writes nothing")
same(find("player_outfits", 1).components, jacket(412))

local report = assert(correct())
same(counts(report), counts(dry), "the dry run says what the correction does")
same(report.run, "illenium-5-1-2")
same(report.finished, true)
same(find("player_outfits", 1).components, jacket(432))
same(find("playerskins", 1).skin, skin(432))
same(find("player_outfits", 2).components, jacket(3))
same(find("player_outfits", 3).components, jacket(900), "what is not found keeps its value")
-- The copy has the whole record, so undoing sees what a player saved later in a column that did not change.
for _, copy in ipairs(world.copies) do
  if copy.table == "player_outfits" then
    same(copy.record, "1")
    same(#copy.columns, 2)
    same(copy.columns[2].name, "props")
    same(copy.columns[2].from, "[]")
    same(copy.columns[2].to, "[]")
  end
end
same(#report.list, 2)
same(report.list[1].group, "converted")
same(report.list[1].ped, M)
same(report.list[1].number, 412)
same(report.list[1].to, 432)
same(report.list[1].count, 2, "equal garments are one line")
same(report.list[1].example, "playerskins 1")
same(report.list[2].group, "uncertain")
same(report.list[2].status, "not in list")
same(#report.problems, 2)
same(report.problems[1].record, "player_outfits 4")
same(report.problems[1].reason, "it cannot be read")
same(report.problems[2].reason, "other ped")

-- Again, it does nothing, also with clothes that a player saved later with the new numbers.
outfit(6, jacket(412))
refused("nothing to correct")
same(find("player_outfits", 6).components, jacket(412))
same(find("player_outfits", 1).components, jacket(432))

-- When the clothing changes again, it starts from the last corrected list.
world.registry:register(later)
report = assert(correct())
same(report.run, "illenium-5-2-3")
same(find("player_outfits", 1).components, jacket(437))
same(find("player_outfits", 6).components, jacket(417), "412 was of the DLC in list 2")
-- A pack that was removed.
world.registry:register(without)
report = assert(correct())
same(report.garments.missing, 3)
same(find("player_outfits", 1).components, jacket(437))
-- A list where a pack changed inside, and an administrator confirms that its garments did not move.
local function confirmed(list)
  assert(world.registry:register(list))
  for _, pack in ipairs(world.registry:paused()) do
    assert(pack.collection == "zpack" and world.registry:confirm(pack.ped, pack.collection))
  end
end
-- The pack comes back after two migrations without it, and `zpack` has that number: it is still the same garment.
local function removed(first, missing)
  start(5, before)
  outfit(1, jacket(412))
  outfit(2, jacket(3))
  if first then first() end
  world.registry:register(build({ "", 400 }, { "zpack", 50 }))
  report = assert(correct())
  same(report.garments.missing, missing or 1)
  same(report.finished, true)
  same(find("player_outfits", 1).components, jacket(412))
  outfit(3, jacket(412)) -- saved with list 2, so it is zpack 12
  confirmed(build({ "", 400 }, { "zpack", 60 }))
  report = assert(correct())
  same(report.garments.missing, missing or 1)
  same(report.list[1].list, 1, "the report says which list the number belongs to")
end
removed()
world.registry:register(build({ "", 400 }, { "my_pack", 20 }, { "zpack", 60 }))
report = assert(correct())
same(report.garments.missing, 0)
same(find("player_outfits", 1).components, jacket(412))
same(find("player_outfits", 3).components, jacket(432))
-- After that, its number is of the new list.
world.registry:register(build({ "", 400 }, { "dlc", 7 }, { "my_pack", 20 }, { "zpack", 60 }))
assert(correct())
same(find("player_outfits", 1).components, jacket(419))
-- Also when the server moves to 6.x while the pack is not there, and it takes more than one migration.
removed()
confirmed(build({ "", 400 }, { "zpack", 61 }))
assert(correct({ version = 6 }))
world.registry:register(build({ "", 400 }, { "dlc", 7 }, { "my_pack", 20 }, { "zpack", 61 }))
assert(correct({ version = 6 }))
same(find("player_outfits", 1).components,
  jacket(412, { collection = "my_pack", localIndex = 12, collectionDrawable = 412 }))
same(find("player_outfits", 3).components,
  jacket(412, { collection = "zpack", localIndex = 12, collectionDrawable = 412 }))
-- A record that a player saved again is of the current list, also if it has the same number. See `Correction.saved`.
for _, comesBack in ipairs({ false, true }) do
  removed(function()
    outfit(4, jacket(412))
    world.types.users = { identifier = "varchar", skin = "text" }
    world.tables.users = { { identifier = "char1:a", skin = skin(412) }, { identifier = "char1:b", skin = skin(412) } }
  end, 4)
  local kept = #world.kept
  same(Correction.saved(db, "player_outfits", 4), 1)
  same(Correction.saved(db, "users", "char1:a"), 1)
  same(Correction.saved(db, "player_outfits", 3), 0, "it had no garment of another list")
  same(#world.kept, kept - 2, "the rows of the older run stay, to undo the last one")
  world.registry:register(comesBack and build({ "", 400 }, { "my_pack", 20 }, { "zpack", 60 })
    or build({ "", 400 }, { "dlc", 20 }, { "zpack", 60 }))
  assert(correct())
  same(find("player_outfits", 4).components, jacket(432), "zpack 12")
  same(Json.decode(find("users", "char1:a").skin).components[1].drawable, 432, "zpack 12")
  -- Nobody saved these ones: they are still my_pack 12.
  same(find("player_outfits", 1).components, jacket(412))
  same(Json.decode(find("users", "char1:b").skin).components[1].drawable, 412)
end
-- A number that the player changed does not belong to the old list anymore.
removed()
find("player_outfits", 1).components = jacket(413)
world.registry:register(build({ "", 400 }, { "my_pack", 20 }, { "zpack", 60 }))
assert(correct())
same(find("player_outfits", 1).components, jacket(433))

-- The old number counts only until the garment is converted, also if that migration is interrupted.
removed()
outfit(4, jacket(3))
local function changeAfterFirst(change)
  if change.record == 3 then world.registry:register(build({ "", 400 }, { "dlc", 9 }, { "my_pack", 20 })) end
end
world.onApply = changeAfterFirst
world.registry:register(build({ "", 400 }, { "dlc", 7 }, { "my_pack", 20 }, { "zpack", 60 }))
same(assert(correct()).finished, false)
same(find("player_outfits", 1).components, jacket(419))
find("player_outfits", 1).components = jacket(412) -- the player chose my_pack 5 of the interrupted list
world.onApply = nil
assert(correct())
same(find("player_outfits", 1).components, jacket(414))
-- An interrupted migration on 6.x changes no number: what has no collection is still of list 1.
start(6, before, build({ "", 400 }, { "new", 30 }))
outfit(1, Json.encode({ { component_id = 11, drawable = 412 }, { component_id = 8, drawable = 3 } }))
world.fail = 2
outfit(2, jacket(3))
same(assert(correct()).finished, false)
same(#world.copies, 1)
same(#world.kept, 0, "6.x does not need to write them")
world.fail = nil
world.registry:register(build({ "", 400 }, { "dlc", 7 }, { "my_pack", 20 }))
same(assert(correct()).finished, true)
same(Json.decode(find("player_outfits", 1).components)[1].collection, "my_pack")

-- A failed record leaves it unfinished, and the next time only the rest is corrected.
example()
world.fail = 1
report = assert(correct())
same(report.finished, false)
same(report.records.failed, 2)
same(report.problems[1].reason, "the transaction failed")
world.fail = nil
outfit(7, jacket(413))
world.fail = 7
report = assert(correct())
same(report.records.changed, 2)
same(report.records.failed, 1)
world.fail = nil
report = assert(correct())
same(report.records.already, 2)
same(report.records.changed, 1)
same(report.finished, true)
same(find("player_outfits", 1).components, jacket(432), "it is not converted twice")
same(#world.corrections, 1)

-- The clothing changes in the middle: what was changed is in list 2, and the rest in list 1.
local function changeList()
  world.registry:register(later)
  world.onApply = nil
end
local function interrupt()
  example()
  world.onApply = changeList
  report = assert(correct())
  same(report.finished, false)
  assert(report.stopped:find("changed again", 1, true))
  same(find("playerskins", 1).skin, skin(432))
end
interrupt()
dry = assert(correct({ dryRun = true }))
report = assert(correct())
same(counts(report), counts(dry))
same(report.run, "illenium-5-1-3")
same(report.finished, true)
same(find("playerskins", 1).skin, skin(437))
same(find("player_outfits", 1).components, jacket(437))
refused("nothing to correct")
-- A player saved one that was already changed: its numbers are of list 2.
interrupt()
find("playerskins", 1).skin = skin(433)
assert(correct())
same(find("playerskins", 1).skin, skin(438))
-- Interrupted twice, and the second time in the second record.
interrupt()
local function failOutfits(change) world.fail = change.table == "player_outfits" and 1 or nil end
world.onApply = failOutfits
report = assert(correct())
same(report.finished, false)
world.onApply, world.fail = nil, nil
world.registry:register(build({ "", 400 }, { "other", 9 }, { "dlc", 20 }, { "my_pack", 20 }))
report = assert(correct())
same(report.run, "illenium-5-1-4")
same(report.finished, true)
same(find("playerskins", 1).skin, skin(441))
same(find("player_outfits", 1).components, jacket(441))
world.registry:register(after)
assert(correct())
same(find("playerskins", 1).skin, skin(432), "interrupted runs before the last finished one do not count")
-- Interrupted on 5.x, and it continues on 6.x.
interrupt()
report = assert(correct({ version = 6 }))
same(report.run, "illenium-6-1-3")
for _, garment in ipairs(report.list) do if garment.number == 432 then same(garment.list, 2) end end
same(Json.decode(find("playerskins", 1).skin).components[1].localIndex, 12)

-- A record that a player saves in the meantime is not overwritten.
example()
local function saveMeanwhile(change)
  if change.table == "player_outfits" then find("player_outfits", 1).components = jacket(5) end
end
world.onApply = saveMeanwhile
report = assert(correct())
same(report.records.skipped, 1)
same(find("player_outfits", 1).components, jacket(5))
same(report.problems[1].record, "player_outfits 1")
same(report.finished, false, "on 5.x its numbers can be of the old list, so it is tried again")
world.onApply = nil
same(assert(correct()).finished, true)
same(find("player_outfits", 1).components, jacket(5))
-- On 6.x the player saved the collection too.
example()
world.onApply = saveMeanwhile
report = assert(correct({ version = 6 }))
same(report.records.skipped, 1)
same(report.finished, true)

-- 6.x: the collection is added to the records that do not have it, also when no number moved.
local saved = { collection = "my_pack", localIndex = 12, collectionDrawable = 412 }
start(6, before)
outfit(1, jacket(412))
report = assert(correct())
same(report.run, "illenium-6-1-1")
same(find("player_outfits", 1).components, jacket(412, saved))
refused("nothing to correct")
world.registry:register(after)
outfit(2, jacket(412)) -- it still has no collection, so its number is from before 6.x
report = assert(correct())
same(report.run, "illenium-6-1-2")
same(find("player_outfits", 1).components, jacket(412, saved))
same(find("player_outfits", 2).components, jacket(412, saved))
-- What has no collection is still from list 1: a migration on 6.x does not change that.
world.registry:register(later)
outfit(3, jacket(412))
same(assert(correct()).run, "illenium-6-1-3")
same(find("player_outfits", 3).components, jacket(412, saved))
-- A server that corrected on 5.x and then moves to 6.x.
example()
correct()
report = assert(correct({ version = 6 }))
same(report.run, "illenium-6-2-2")
same(find("player_outfits", 1).components,
  jacket(432, { collection = "my_pack", localIndex = 12, collectionDrawable = 432 }))
-- The columns of 6.x must be `text`.
start(6, before)
world.types.player_outfits.props = "varchar"
refused("player_outfits.props")
same(#world.corrections, 0)

-- A text that does not fit is not written, and it is not finished.
example()
world.sizes.components = #jacket(412) - 1
report = assert(correct())
same(report.finished, false)
same(report.records.failed, 1)
assert(report.problems[1].reason:find("`components` is too small", 1, true))
same(find("player_outfits", 1).components, jacket(412))

-- More records than a page, a table and a column that do not exist, and values that are not text.
start(5, before, after)
world.tables.playerskins, world.types.playerskins, world.types.player_outfits.props = nil, nil, nil
for id = 1, 250 do outfit(id, jacket(412)) end
find("player_outfits", 200).components = nil
find("player_outfits", 201).components = {}
report = assert(correct())
same(report.records.read, 250)
same(report.records.changed, 248)
same(#report.problems, 1)

-- It refuses to start, and changes nothing.
example()
refused("config.lua is not valid: Debug", nil, { "Debug must be true or false" })
refused("the clothing system is not known", { version = 4 })
world.broken = true
refused("no connection")
world.broken = nil
local nested
local function correctAgain() nested = select(2, correct()) end
world.onApply = correctAgain
correct()
same(nested, "another correction is running")
start(5)
refused("no clothing list")

-- A pack that changed inside is paused: its garments keep their number, and the others are corrected.
start(5, build({ "", 400 }, { "my_pack", 20 }, { "zpack", 10 }))
outfit(1, jacket(412))
outfit(2, jacket(425))
world.registry:register(build({ "", 400 }, { "dlc", 5 }, { "my_pack", 21 }, { "zpack", 10 }))
report = assert(correct())
same(report.finished, true)
same(report.garments.paused, 1)
same(report.garments.converted, 1)
same(find("player_outfits", 1).components, jacket(412))
same(find("player_outfits", 2).components, jacket(431), "zpack 5")
refused("nothing to correct")
-- A garment that was saved while the pack was paused, and the ones from before, are found after it is confirmed.
outfit(3, jacket(425)) -- the new one, my_pack 20
for _, pack in ipairs(world.registry:paused()) do assert(world.registry:confirm(pack.ped, pack.collection)) end
world.registry:register(build({ "", 400 }, { "my_pack", 21 }, { "zpack", 10 }))
report = assert(correct())
same(report.garments.paused, 0)
same(find("player_outfits", 1).components, jacket(412))
same(find("player_outfits", 2).components, jacket(426))
same(find("player_outfits", 3).components, jacket(420))
-- Without another change of the clothing, confirming it is enough to correct them.
start(5, before)
outfit(1, jacket(412))
world.registry:register(build({ "", 400 }, { "dlc", 5 }, { "my_pack", 21 }))
assert(correct())
same(find("player_outfits", 1).components, jacket(412))
assert(world.registry:confirm(M, "my_pack"))
assert(correct())
same(find("player_outfits", 1).components, jacket(417))
-- The players who have garments of a paused pack. The others, and the job outfits, are not in the list.
start(5, build({ "", 400 }, { "my_pack", 20 }, { "zpack", 10 }))
world.tables.playerskins = { { id = 1, citizenid = "A", model = M, skin = skin(412) },
  { id = 2, citizenid = "B", model = M, skin = skin(425) } }
outfit(1, jacket(412))
outfit(2, jacket(413))
outfit(3, jacket(900))
for i, owner in ipairs({ "A", "C", "D" }) do world.tables.player_outfits[i].citizenid = owner end
world.tables.management_outfits = { { id = 7, model = M, components = jacket(412), props = "[]" } }
world.types.management_outfits = world.types.player_outfits
for i = 1, 700 do
  outfit(100 + i, jacket(412))
  world.tables.player_outfits[#world.tables.player_outfits].citizenid = "many " .. i
end
local function players()
  local list = Correction.pausedPlayers(db, world.registry, 5)
  table.sort(list)
  return #list, table.concat(list, " ", 1, math.min(2, #list))
end
same(players(), 0, "nothing was corrected yet")
assert(correct())
same(players(), 0)
world.registry:register(build({ "", 400 }, { "dlc", 5 }, { "my_pack", 21 }, { "zpack", 10 }))
assert(correct())
local total, first = players()
same(total, 702)
same(first, "A C")
-- After the pause ends they are not blocked, also if something was saved in the meantime.
world.kept[#world.kept + 1] = { run = "illenium-5-1-2", table = "playerskins", record = "2", ped = M,
  kind = "component", slot = 11, number = 425, list = 2 } -- my_pack in the list where it was paused
same(players(), 703)
-- The paused pack is removed from the server: it blocks nobody. If it comes back, still changed, it does again.
world.registry:register(build({ "", 400 }, { "dlc", 5 }, { "zpack", 10 }))
same(players(), 0)
world.registry:register(build({ "", 400 }, { "dlc", 5 }, { "my_pack", 21 }, { "zpack", 10 }))
same(players(), 703)
world.registry:register(build({ "", 400 }, { "my_pack", 20 }, { "zpack", 10 }))
same(players(), 0)

-- Each clothing system has its own state, so the runs of one do not say anything of the clothes of the other.
local QB = Wardlock.QbClothing.VERSION
start(5, before)
outfit(1, jacket(412))
world.registry:register(after)
assert(correct().finished)
same(Correction.pending(db, 5, 2), nil)
same(Correction.pending(db, QB, 2).run, "qb-clothing-1-1-2")
same(Correction.pending(db, QB, 2).from, 1)
world.corrections[#world.corrections + 1] = { run = "qb-clothing-1-1-2", version = QB, to = 2, finished = true }
same(Correction.pending(db, QB, 2), nil)
same(Correction.pending(db, QB, 3).run, "qb-clothing-1-2-3")
same(Correction.pending(db, 5, 3).run, "illenium-5-2-3")
same(Correction.pending(db, 6, 3).run, "illenium-6-2-3")
