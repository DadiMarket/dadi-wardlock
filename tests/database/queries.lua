-- Runs the modules of server/ on a real database. run.mjs starts it, and answers each query that it writes.
for _, file in ipairs({ "shared/clothing_list.lua", "server/clothing_list.lua", "server/packs.lua",
  "server/registry.lua", "server/converter.lua", "server/illenium.lua", "server/qb_clothing.lua", "server/backup.lua",
  "server/correction.lua",
  "server/undo.lua", "server/automatic.lua", "server/saves.lua" }) do dofile(file) end

local List, Saves = Wardlock.ClothingList, Wardlock.Saves
local Json = dofile("tests/sample_json.lua")
local sample = dofile("tests/sample_list.lua")

local H = { Json = Json, M = "mp_m_freemode_01", F = "mp_f_freemode_01" }
local M, F = H.M, H.F

-- Protocol: one JSON line for each call, and one Lua literal for each answer.
-- The values are a list that can end in nil, or have holes: they are NULL.
local function encodeValues(values)
  local last, parts = 0, {}
  for index in pairs(values or {}) do last = math.max(last, index) end
  for i = 1, last do parts[i] = values[i] == nil and "null" or Json.encode(values[i]) end
  return "[" .. table.concat(parts, ",") .. "]"
end

local function call(line)
  io.stdout:write(line, "\n")
  io.stdout:flush()
  local answer = assert(load("return " .. assert(io.stdin:read("l"), "run.mjs did not answer")))()
  if answer.error then error(answer.error, 0) end
  return answer.value
end

local function statement(kind, sql, values)
  return call(('{"kind":"%s","query":%s,"values":%s}'):format(kind, Json.encode(sql), encodeValues(values)))
end

local db = {
  query = function(sql, values) return statement("query", sql, values) end,
  update = function(sql, values) return statement("update", sql, values) end,
  transaction = function(queries)
    local parts = {}
    for i, item in ipairs(queries) do
      parts[i] = ('{"query":%s,"values":%s}'):format(Json.encode(item.query), encodeValues(item.values))
    end
    return call(('{"kind":"transaction","queries":[%s]}'):format(table.concat(parts, ",")))
  end,
}
H.db = db

H.DIED = "the database stopped answering"

-- A database that stops after `limit` writes, like a server that stops in the middle: nothing works after that.
-- Without a limit, it only counts the writes.
function H.flaky(limit)
  local flaky = { writes = 0, dead = false }
  local function guard(write, work, ...)
    if write and not flaky.dead then
      flaky.dead = limit ~= nil and flaky.writes >= limit
      if not flaky.dead then flaky.writes = flaky.writes + 1 end
    end
    if flaky.dead then error(H.DIED, 0) end
    return work(...)
  end
  function flaky.query(...) return guard(false, db.query, ...) end
  function flaky.update(...) return guard(true, db.update, ...) end
  function flaky.transaction(...) return guard(true, db.transaction, ...) end
  return flaky
end

function H.same(got, want, name)
  if got ~= want then
    error(("%s: got %s, want %s"):format(name or "value", tostring(got), tostring(want)), 2)
  end
end
local same = H.same

-- The clothing system of the tables: 5 or 6 for illenium-appearance, and QB for qb-clothing.
local QB = Wardlock.QbClothing.VERSION
H.version = 5
-- qb-clothing only has two of the tables, and all the clothes of a record in one column.
local function isQb() return H.version == QB end
function H.has(tableName) return not isQb() or tableName == "playerskins" or tableName == "player_outfits" end

-- Empty tables of the clothing system and of wardlock, and the saves as after a restart.
function H.reset(version)
  H.version = version
  call(('{"kind":"reset","version":%d}'):format(version))
  Wardlock.Backup.setup(db)
  Wardlock.Correction.setup(db)
  Saves.close()
  return Wardlock.Registry.load(db)
end

-- The clothing of the server, as the test knows it: packs in order, { name, jacket = , hat = , hair = }, with how many
-- garments each one has. Jackets are component 11, hats are prop 0 and hair styles are component 2.
local SLOT = { jacket = { "component", 11 }, hat = { "prop", 0 }, hair = { "component", 2 } }
local KINDS = { "jacket", "hat", "hair" }
H.KINDS = KINDS

function H.list(packs)
  local list = sample()
  for _, ped in pairs(list.peds) do
    ped.collections = {}
    for c, pack in ipairs(packs) do ped.collections[c] = pack[1] end
    for _, kind in ipairs(List.kinds) do
      for i = 1, List.slots[kind] do
        local slot = { total = 0, textures = {} }
        for c, pack in ipairs(packs) do
          slot.textures[c] = {}
          for name, place in pairs(SLOT) do
            if place[1] == kind and place[2] == i - 1 then
              for g = 1, pack[name] or 0 do slot.textures[c][g] = 1 end
            end
          end
          slot.total = slot.total + #slot.textures[c]
        end
        ped[kind][i] = slot
      end
    end
  end
  return assert(List.check(list))
end

-- The number of a garment in these packs, or nil if its pack is not there. It does not use the code under test.
function H.number(packs, pack, kind, index)
  local before = 0
  for _, other in ipairs(packs) do
    if other[1] == pack then return before + index end
    before = before + (other[kind] or 0)
  end
end

function H.register(registry, packs)
  local number, reason = registry:register(H.list(packs))
  assert(number, reason)
  return number
end

-- A saved record: which garment each of its numbers is, and the number that the database must have.
-- `worn` is { jacket = { pack, index }, ... }; only the skins have hair.
local SKINS = { playerskins = true, users = true }
function H.record(packs, tableName, id, worn, model)
  local record = { table = tableName, id = id, model = model or M, items = {} }
  for kind, garment in pairs(worn) do
    if kind ~= "hair" or SKINS[tableName] or isQb() then
      record.items[kind] = { pack = garment[1], index = garment[2],
        number = assert(H.number(packs, garment[1], kind, garment[2])) }
    end
  end
  return record
end

-- What a finished correction must leave: the number of today of each garment that is on the server, and the same number
-- as before for the others. Peds that are not freemode are not changed.
function H.settled(record, packs)
  local result = { table = record.table, id = record.id, model = record.model, raw = record.raw, items = {} }
  for kind, item in pairs(record.items) do
    local now = (record.model == M or record.model == F) and H.number(packs, item.pack, kind, item.index)
    result.items[kind] = { pack = item.pack, index = item.index, number = now or item.number }
  end
  return result
end

local function entry(item, id, slot, collection)
  local value = { texture = 0, drawable = item.number }
  if id then value[id] = slot end
  if collection then
    value.collection, value.localIndex, value.collectionDrawable = item.pack, item.index, item.number
  end
  return value
end

-- The clothes as qb-clothing saves them: the face is there too, and it must not change.
local QB_NAMES = { jacket = "torso2", hat = "hat", hair = "hair" }
local function qbSkin(items)
  local skin = { face = { item = 401, texture = 0, defaultItem = 0, defaultTexture = 0 } }
  for kind, item in pairs(items) do
    skin[QB_NAMES[kind]] = { item = item.number, texture = 0, defaultItem = 0, defaultTexture = 0 }
  end
  return { skin = Json.encode(skin) }
end

-- The texts of the columns of a record, as the database must have them. `six(kind, item)` says which garments have
-- their collection saved, as on illenium-appearance 6.x.
function H.columns(record, six)
  if record.raw then return record.raw end
  local items = record.items
  if isQb() then return qbSkin(items) end
  local freemode = record.model == M or record.model == F
  local function has(kind) return six and freemode and six(kind, items[kind]) end
  local components = items.jacket and { entry(items.jacket, "component_id", 11, has("jacket")) } or {}
  local props = items.hat and { entry(items.hat, "prop_id", 0, has("hat")) } or {}
  local hair
  if items.hair then
    hair = entry(items.hair, nil, nil, has("hair"))
    hair.style, hair.drawable, hair.texture = hair.drawable, nil, nil
  end
  if SKINS[record.table] then
    return { skin = Json.encode({ model = record.model, components = components, props = props, hair = hair }) }
  end
  return { components = Json.encode(components), props = Json.encode(props) }
end

local KEY = { playerskins = "id", users = "identifier", player_outfits = "id", management_outfits = "id",
  starter_outfits = "id" }
local COLUMNS = { playerskins = { "skin" }, users = { "skin" }, player_outfits = { "components", "props" },
  management_outfits = { "components", "props" }, starter_outfits = { "components", "props" } }
local function columnsOf(name) return isQb() and { "skin" } or COLUMNS[name] end
-- qb-clothing saves the hash of the ped.
local HASHES = { [M] = "1885233650", [F] = "-1667301416" }
local function modelOf(record) return isQb() and (HASHES[record.model] or "-1") or record.model end
local EXTRA = {
  playerskins = function(r) return { citizenid = r.owner or ("citizen" .. r.id), model = modelOf(r) } end,
  users = function() return {} end,
  player_outfits = function(r)
    return { citizenid = r.owner or ("citizen" .. r.id), outfitname = "outfit" .. r.id, model = modelOf(r),
      outfitId = isQb() and "outfit-" .. r.id or nil }
  end,
  management_outfits = function(r) return { job_name = "police", type = "Job", model = modelOf(r) } end,
  starter_outfits = function(r) return { name = "starter" .. r.id, gender = "male", model = modelOf(r) } end,
}

function H.insert(records)
  local byTable, names = {}, {}
  for _, record in ipairs(records) do
    if not byTable[record.table] then
      byTable[record.table], names[#names + 1] = {}, record.table
    end
    table.insert(byTable[record.table], record)
  end
  for _, name in ipairs(names) do
    local columns, marks, values = { KEY[name] }, {}, {}
    for column in pairs(EXTRA[name](byTable[name][1])) do columns[#columns + 1] = column end
    for _, column in ipairs(columnsOf(name)) do columns[#columns + 1] = column end
    for _, record in ipairs(byTable[name]) do
      local row, texts = EXTRA[name](record), H.columns(record)
      row[KEY[name]] = record.id
      for column, text in pairs(texts) do row[column] = text end
      for _, column in ipairs(columns) do values[#values + 1] = row[column] end
      marks[#marks + 1] = "(" .. ("?, "):rep(#columns - 1) .. "?)"
    end
    db.update(("INSERT INTO `%s` (`%s`) VALUES %s"):format(name, table.concat(columns, "`, `"),
      table.concat(marks, ", ")), values)
  end
end

-- A player saves a record that exists.
function H.save(record, six)
  local sets, values = {}, {}
  local texts = H.columns(record, six)
  for _, column in ipairs(columnsOf(record.table)) do
    sets[#sets + 1], values[#values + 1] = ("`%s` = ?"):format(column), texts[column]
  end
  values[#values + 1] = record.id
  same(db.update(("UPDATE `%s` SET %s WHERE `%s` = ?"):format(record.table, table.concat(sets, ", "),
    KEY[record.table]), values), 1, "saved records")
end

-- Returns the saved texts of the tables of these records: ["table id"] = { column = text }, and how many there are.
function H.read(records)
  local names, seen, result, total = {}, {}, {}, 0
  for _, record in ipairs(records) do
    if not seen[record.table] then seen[record.table], names[#names + 1] = true, record.table end
  end
  for _, name in ipairs(names) do
    for _, row in ipairs(db.query(("SELECT `%s` AS `key`, `%s` FROM `%s`"):format(KEY[name],
      table.concat(columnsOf(name), "`, `"), name))) do
      local id = name .. " " .. row.key
      row.key = nil
      result[id], total = row, total + 1
    end
  end
  return result, total
end

function H.matches(row, record, six)
  if not row then return false end
  for column, text in pairs(H.columns(record, six)) do
    if row[column] ~= text then return false end
  end
  return true
end

-- Fails, saying what is not as it must be.
function H.differ(row, record, name, six)
  for column, text in pairs(H.columns(record, six)) do
    local got = (row or {})[column]
    if got ~= text then
      error(("%s: %s %s, column %s, is %s, want %s"):format(name, record.table, tostring(record.id), column,
        tostring(got), text), 2)
    end
  end
end

-- Every record has, byte for byte, the texts that it must have, and there are no others.
function H.compare(records, name, six)
  local rows, total = H.read(records)
  same(total, #records, name .. ": records in the database")
  for _, record in ipairs(records) do
    local id = record.table .. " " .. record.id
    if not H.matches(rows[id], record, six) then H.differ(rows[id], record, name, six) end
  end
end

function H.count(sql, values) return db.query(sql, values)[1].total end

function H.correct(registry, options, database)
  options = options or {}
  options.version = options.version or H.version
  return Wardlock.Correction.run({ db = database or db, registry = registry, json = Json, configErrors = {} }, options)
end

function H.finished(registry, options)
  local report, reason = H.correct(registry, options)
  assert(report, reason)
  assert(report.finished, "the correction did not finish: "
    .. (report.stopped or (report.problems[1] and report.problems[1].reason) or "?"))
  return report
end

-- The automatic correction of the server, with the real saves.
function H.automatic(registry)
  local messages = {}
  local automatic = Wardlock.Automatic.new({
    db = db, registry = registry, json = Json, saves = Saves,
    version = function() return H.version end, corrected = function() end, wait = function() end,
    log = function(message) messages[#messages + 1] = message end,
  })
  automatic.messages = messages
  return automatic
end

local function ok(name) io.stderr:write("ok: ", name, "\n") end

-- 1. The registry.
local function registryScenario()
  local first = { "", jacket = 400, hat = 200, hair = 30 }
  local packs = { first }
  for _, name in ipairs({ "my_pack", "My_Pack", [[o'brien "q" \ ?]], "ropa_é_ñ", "x`; --" }) do
    packs[#packs + 1] = { name, jacket = 150, hat = 60, hair = 5 }
  end
  local registry = H.reset(5)
  same(H.register(registry, packs), 1)
  local stale = Wardlock.Registry.load(db)
  local loaded = Wardlock.Registry.load(db)
  same(loaded.current, 1)
  same(loaded:text(), List.encode(H.list(packs)), "the text of the stored list")

  local used, total = {}, 0
  for _, ped in ipairs(List.models) do
    for _, pack in ipairs(packs) do
      for _, kind in ipairs(KINDS) do
        local part, slot = SLOT[kind][1], SLOT[kind][2]
        for index = 0, pack[kind] - 1 do
          local id = registry:idAt(1, ped, part, slot, pack[1], index)
          assert(id and not used[id], "a garment without its own ID in " .. pack[1])
          used[id], total = true, total + 1
          same(loaded:idAt(1, ped, part, slot, pack[1], index), id, "the ID after loading, " .. pack[1])
          local collection, at = loaded:positionOf(id)
          same(collection, pack[1], "the collection after loading")
          same(at, index, "the index after loading")
        end
      end
    end
  end
  assert(total > 1000, "the registry must need more than two pages")
  same(H.count("SELECT COUNT(*) AS `total` FROM `wardlock_garments`"), total, "stored garments")

  table.insert(packs, 2, { "added", jacket = 3 })
  same(H.register(registry, packs), 2)
  local function stored()
    local lists = db.query("SELECT `number`, `content` FROM `wardlock_lists` ORDER BY `number`")
    return ("%d %s %d"):format(#lists, lists[#lists].content,
      H.count("SELECT COUNT(*) AS `total` FROM `wardlock_garments`"))
  end
  local before = stored()
  packs[2] = { "other", jacket = 7 }
  local number, reason = stale:register(H.list(packs))
  same(number, nil, "a registry that did not see the last list")
  same(reason, "the clothing list could not be saved in the database")
  same(stored(), before, "a rejected list writes nothing")
  ok("registry: " .. total .. " garments stored and loaded, special names, a stale registry is rejected")
end

-- The packs of most scenarios. `gone` is removed, and `added` moves the numbers of `main`.
local base = { "", jacket = 400, hat = 10, hair = 5 }
local main = { "main", jacket = 40, hat = 8, hair = 3 }
local gone = { "gone", jacket = 10, hat = 2 }
local added = { "added", jacket = 5, hat = 3, hair = 2 }
local BEFORE, AFTER = { base, main, gone }, { base, added, main }

-- Records in every table of the clothing system: jackets of `main` and the base game, one removed garment, and two that
-- are skipped.
local function wardrobe(outfits, version)
  H.version = version
  local records = {}
  local function add(name, ...)
    if H.has(name) then records[#records + 1] = H.record(BEFORE, name, ...) end
  end
  for i = 1, outfits do
    add("player_outfits", i, { jacket = i % 7 == 0 and { "", i % 400 } or { "main", i % 40 },
      hat = { "main", i % 8 } })
  end
  for i = 1, 3 do
    add("playerskins", i, { jacket = { "main", i }, hat = { "main", i }, hair = { "main", i % 3 } },
      i == 3 and F or M)
    add("management_outfits", i, { jacket = { "main", 10 + i }, hat = { "", i } })
  end
  for i = 1, 2 do add("users", "char" .. i .. ":abc", { jacket = { "main", 20 + i }, hair = { "main", 1 } }) end
  add("player_outfits", outfits + 1, { jacket = { "gone", 2 }, hat = { "gone", 1 } })
  add("player_outfits", outfits + 2, { jacket = { "main", 1 } })
  records[#records].raw = isQb() and { skin = "broken" } or { components = "broken", props = "[]" }
  add("player_outfits", outfits + 3, { jacket = { "main", 1 } }, "a_m_y_beach_01")
  return records
end

local function settledAll(records, packs)
  local result = {}
  for i, record in ipairs(records) do result[i] = H.settled(record, packs) end
  return result
end

local function corrected(records)
  local registry = H.reset(H.version)
  H.register(registry, BEFORE)
  H.register(registry, AFTER)
  H.insert(records)
  return registry
end

local function state()
  local parts = {}
  for _, sql in ipairs({
    "SELECT CONCAT_WS('|', `run`, `table_name`, `record`, `column_name`, `original`, `changed`) AS `line` "
      .. "FROM `wardlock_backups` ORDER BY `run`, `table_name`, `record`, `column_name`",
    "SELECT CONCAT_WS('|', `run`, `table_name`, `record`, `ped`, `kind`, `slot`, `number`, `list`) AS `line` "
      .. "FROM `wardlock_kept_garments` ORDER BY `run`, `table_name`, `record`, `ped`, `kind`, `slot`, `number`",
    "SELECT CONCAT_WS('|', `run`, `from_list`, `to_list`, `finished_at` IS NOT NULL) AS `line` "
      .. "FROM `wardlock_corrections` ORDER BY `id`",
  }) do
    for _, row in ipairs(db.query(sql)) do parts[#parts + 1] = row.line end
  end
  return table.concat(parts, "\n")
end

-- 2. A correction.
local function correctionScenario(version)
  local records = wardrobe(120, version)
  local registry = corrected(records)
  local want = settledAll(records, AFTER)
  local changed, converted = 0, 0
  for i, record in ipairs(records) do
    if not record.raw then
      local any = false
      for kind, item in pairs(record.items) do
        if item.number ~= want[i].items[kind].number then converted, any = converted + 1, true end
      end
      if any then changed = changed + 1 end
    end
  end

  local dry = assert(H.correct(registry, { dryRun = true }))
  H.compare(records, "after a dry run")
  same(state(), "", "what a dry run writes")
  same(dry.finished, false)
  same(dry.records.read, #records, "records that the dry run read")
  same(dry.records.changed, changed, "records that the dry run would change")

  local report = H.finished(registry)
  H.compare(want, "after the correction")
  same(report.records.read, #records)
  same(report.records.changed, changed, "changed records")
  same(report.records.failed, 0)
  same(report.garments.converted, converted, "converted garments")
  same(report.garments.missing, 2, "missing garments")
  local broken
  for _, problem in ipairs(report.problems) do
    if problem.reason == "it cannot be read" then broken = problem.record end
  end
  same(broken, "player_outfits 122", "the record with a broken text")
  local kept = {}
  for i, row in ipairs(db.query("SELECT CONCAT_WS(' ', `table_name`, `record`, `kind`, `slot`, `number`, `list`) "
    .. "AS `line` FROM `wardlock_kept_garments` ORDER BY `kind`")) do kept[i] = row.line end
  same(table.concat(kept, ", "), ("player_outfits 121 component 11 %d 1, player_outfits 121 prop 0 %d 1"):format(
    records[#records - 2].items.jacket.number, records[#records - 2].items.hat.number), "kept garments")
  same(select(2, H.correct(registry)), "there is nothing to correct")
  ok(("correction: dry run writes nothing, then %d of %d records change, missing garments are kept"):format(
    changed, #records))
end

-- 3. A server that stops in the middle, and a transaction that fails.
local function interruptionScenario(version)
  local records = wardrobe(105, version)
  local registry = corrected(records)
  local want = settledAll(records, AFTER)
  local function restore()
    for _, name in ipairs({ "playerskins", "users", "player_outfits", "management_outfits", "wardlock_backups",
      "wardlock_kept_garments", "wardlock_corrections" }) do
      if name:find("wardlock_", 1, true) or H.has(name) then db.update("DELETE FROM `" .. name .. "`") end
    end
    H.insert(records)
  end

  local counter = H.flaky()
  assert(H.correct(registry, nil, counter).finished)
  H.compare(want, "without interruption")
  local whole, writes = state(), counter.writes

  local partial = 0
  for _, limit in ipairs({ 0, 1, 2, 3, writes // 2, writes - 2, writes - 1 }) do
    restore()
    local report, reason = H.correct(registry, nil, H.flaky(limit))
    same(report, nil, "a correction that stops after " .. limit .. " writes")
    same(reason, H.DIED, "the reason")
    local rows, old, new = H.read(records), 0, 0
    for i, record in ipairs(records) do
      local row = rows[record.table .. " " .. record.id]
      local isOld, isNew = H.matches(row, record), H.matches(row, want[i])
      assert(isOld or isNew, record.table .. " " .. record.id .. " is half converted")
      if not isNew then old = old + 1 elseif not isOld then new = new + 1 end
    end
    if old > 0 and new > 0 then partial = partial + 1 end
    H.finished(registry)
    H.compare(want, "continued after " .. limit .. " writes")
    same(state(), whole, "copies, kept garments and runs after " .. limit .. " writes")
  end
  assert(partial > 0, "no interruption left the work half done")

  -- The database rejects one query of a transaction, so the whole record is rolled back.
  restore()
  local rejected = H.flaky()
  local transaction, broke = rejected.transaction, false
  function rejected.transaction(queries)
    if not broke then
      broke = true
      queries[#queries + 1] = { query = "INSERT INTO `wardlock_lists` (`number`, `build`, `content`) VALUES (1, 1, '')",
        values = {} }
    end
    return transaction(queries)
  end
  local report = assert(H.correct(registry, nil, rejected))
  same(report.records.failed, 1, "records of a rejected transaction")
  same(report.finished, false)
  same(H.count("SELECT COUNT(*) AS `total` FROM `wardlock_backups` WHERE `table_name` = 'playerskins' "
    .. "AND `record` = '1'"), 0, "copies of the rolled back record")
  same(H.read(records)["playerskins 1"].skin, H.columns(records[106]).skin, "the rolled back record")
  H.finished(registry)
  H.compare(want, "after the rejected transaction")

  -- The clothing changes before an interrupted correction continues: each record has its own list.
  restore()
  H.correct(registry, nil, H.flaky(writes // 2))
  local later = { base, { "extra", jacket = 7, hat = 1, hair = 1 }, added, main }
  H.register(registry, later)
  H.finished(registry)
  H.compare(settledAll(records, later), "after a new list in the middle")
  ok("interruption: same result byte for byte after 7 stop points, a rejected transaction and a new list")
end

-- 4. A paused pack.
local function pausedScenario(version)
  H.version = version
  local paused = { "p", jacket = 4, hat = 2, hair = 2 }
  local grown = { "p", jacket = 5, hat = 3, hair = 3 }
  local other = { "other", jacket = 6, hat = 2, hair = 2 }
  local first, second = { base, paused, other }, { base, added, other, grown }
  local records, owners = {}, {}
  -- More than one page of kept garments (500) and of owners (100).
  for i = 1, 170 do
    records[#records + 1] = H.record(first, "playerskins", i,
      { jacket = { "p", i % 4 }, hat = { "p", i % 2 }, hair = { "p", i % 2 } })
    owners[#owners + 1] = "citizen" .. i
  end
  local function add(tableName, id, worn, owner)
    if not H.has(tableName) then return end
    records[#records + 1] = H.record(first, tableName, id, worn)
    if owner then owners[#owners + 1] = owner end
  end
  add("users", "char1:p", { jacket = { "p", 1 } }, "char1:p")
  add("users", "char2:o", { jacket = { "other", 1 } })
  add("player_outfits", 500, { jacket = { "p", 2 } }, "citizen500")
  add("player_outfits", 501, { jacket = { "other", 2 }, hat = { "other", 1 } })
  add("management_outfits", 1, { jacket = { "p", 3 } })

  local registry = H.reset(version)
  Wardlock.registry = registry -- Saves reads it, as server/main.lua sets it
  H.register(registry, first)
  H.insert(records)
  local automatic = H.automatic(registry)
  automatic:run()
  assert(Saves.canSave({ player = "citizen1" }), "saves must open: " .. tostring(automatic.messages[1]))
  H.register(registry, second)
  Saves.close("the clothing changed")
  automatic:run()

  -- The garments of the paused pack keep their number, and the others move.
  local want = {}
  for i, record in ipairs(records) do
    want[i] = H.settled(record, second)
    for kind, item in pairs(want[i].items) do
      if item.pack == "p" then item.number = record.items[kind].number end
    end
  end
  H.compare(want, "with a paused pack")
  assert(H.count("SELECT COUNT(*) AS `total` FROM `wardlock_kept_garments`") > 500)
  local players = Wardlock.Correction.pausedPlayers(db, registry, version)
  table.sort(players)
  table.sort(owners)
  same(table.concat(players, " "), table.concat(owners, " "), "the players with paused clothes")
  local function canSave(player, pack)
    return (Saves.canSave({ player = player, model = M, props = {}, components =
      { { component_id = 11, drawable = H.number(second, pack, "jacket", 1) } } }))
  end
  same(canSave("citizen501", "other"), true, "a player without paused clothes")
  same(canSave("citizen1", "other"), false, "a player with paused clothes")
  same(canSave("citizen170", "other"), false, "a player of the last page")
  same(canSave("citizen501", "p"), false, "clothes of the paused pack")

  assert(registry:confirm(M, "p"))
  assert(registry:confirm(F, "p"))
  automatic:run()
  H.compare(settledAll(records, second), "after the pack was confirmed")
  same(#Wardlock.Correction.pausedPlayers(db, registry, version), 0, "players after the confirmation")
  same(canSave("citizen1", "p"), true, "saving after the confirmation")
  ok(("paused pack: %d owners block their saves, and their clothes move after confirm"):format(#owners))
end

-- 5. A pack that is removed and comes back, while another one has its numbers.
local function returnScenario(version)
  H.version = version
  local first = { base, gone, main }
  local without = { base, main, { "new", jacket = 10, hat = 2 } }
  local back = { base, { "new", jacket = 10, hat = 2 }, main, gone }
  local records = {}
  for i = 1, 8 do
    records[#records + 1] = H.record(first, "player_outfits", i, { jacket = { "gone", i }, hat = { "gone", i % 2 } })
    records[#records + 1] = H.record(first, "playerskins", i, { jacket = { "main", i }, hat = { "main", i % 8 } })
  end
  local registry = H.reset(version)
  H.register(registry, first)
  H.insert(records)
  H.register(registry, without)
  H.finished(registry)
  local middle = settledAll(records, without)
  H.compare(middle, "without the pack")
  same(middle[1].items.jacket.number, H.number(without, "main", "jacket", 1), "another garment has that number now")
  H.register(registry, back)
  H.finished(registry)
  H.compare(settledAll(middle, back), "with the pack again")
  ok("removed pack: its garments keep their number, and are the same ones when it comes back")
end

-- 6. illenium-appearance 6.x.
local function sixScenario()
  local records = wardrobe(10, 5)
  local registry = corrected(records)
  H.finished(registry)
  local want = settledAll(records, AFTER)
  H.compare(want, "on 5.x")

  local before = state()
  local report, reason = H.correct(registry, { version = 6 })
  same(report, nil, "6.x with the narrow columns of 5.x")
  for _, column in ipairs({ "player_outfits.components", "player_outfits.props", "management_outfits.components",
    "management_outfits.props" }) do
    assert(reason:find("must be `text` first", 1, true) and reason:find(column, 1, true), reason)
  end
  H.compare(want, "after the refusal")
  same(state(), before, "what the refusal writes")

  -- The changes that illenium-appearance 6.x makes to the tables.
  for _, name in ipairs({ "player_outfits", "management_outfits" }) do
    db.query("ALTER TABLE `" .. name .. "` MODIFY `props` text, MODIFY `components` text")
  end
  db.query("ALTER TABLE `player_outfits` ADD COLUMN `hair` varchar(255) DEFAULT NULL")
  db.query("CREATE TABLE `starter_outfits` (`id` int(11) NOT NULL AUTO_INCREMENT, `name` varchar(50) NOT NULL, "
    .. "`gender` varchar(10) NOT NULL, `model` varchar(50) NOT NULL, `props` text NOT NULL, "
    .. "`components` text NOT NULL, PRIMARY KEY (`id`), KEY `model` (`model`)) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4")
  local starter = H.record(AFTER, "starter_outfits", 1, { jacket = { "added", 2 }, hat = { "main", 3 } })
  H.insert({ starter })
  records[#records + 1], want[#want + 1] = starter, starter
  db.update("UPDATE `player_outfits` SET `hair` = ? WHERE `id` = 1",
    { Json.encode({ style = H.number(AFTER, "main", "hair", 2) }) })

  H.finished(registry, { version = 6 })
  local function six(_, item) return H.number(AFTER, item.pack, "jacket", 0) ~= nil end
  H.compare(want, "on 6.x", six)
  local hair = db.query("SELECT `hair` FROM `player_outfits` WHERE `id` = 1")[1].hair
  local style = H.number(AFTER, "main", "hair", 2)
  same(hair, Json.encode({ style = style, collection = "main", localIndex = 2, collectionDrawable = style }), "hair")
  ok("6.x: narrow columns are refused, then every garment on the server gets its collection")
end

-- 7. A player saves between the read and the write.
local function backupScenario(version)
  local records = wardrobe(5, version)
  local registry = corrected(records)
  local player = H.record(BEFORE, "player_outfits", 2, { jacket = { "main", 30 }, hat = { "", 4 } })
  local racing = H.flaky()
  local transaction, saved = racing.transaction, false
  function racing.transaction(queries)
    local values = queries[1].values
    if not saved and values[2] == "player_outfits" and values[4] == "2" then
      saved = true
      H.save(player)
    end
    return transaction(queries)
  end
  local report = assert(H.correct(registry, nil, racing))
  assert(saved, "the player did not save")
  same(report.records.skipped, 1, "skipped records")
  same(report.finished, false)
  local want = settledAll(records, AFTER)
  want[2] = player
  H.compare(want, "with the clothes of the player")
  same(H.count("SELECT COUNT(*) AS `total` FROM `wardlock_backups` WHERE `table_name` = 'player_outfits' "
    .. "AND `record` = '2'"), 0, "copies of the skipped record")
  H.finished(registry)
  want[2] = H.settled(player, AFTER)
  H.compare(want, "after the next call")
  ok("backup: a record saved between the read and the write is skipped and keeps the clothes of the player")
end

-- 8. Undo.
local function undoScenario(version)
  local records = wardrobe(510, version) -- more than one page of the undo (500)
  local registry = corrected(records)
  local automatic = H.automatic(registry)
  automatic:run()
  local want = settledAll(records, AFTER)
  H.compare(want, "corrected")
  local run = Wardlock.Undo.list(db)[1].run

  -- A player saves one record after the correction, and another one is new.
  local player = H.record(AFTER, "player_outfits", 3, { jacket = { "added", 4 }, hat = { "added", 1 } })
  assert(Saves.canSave({ player = "citizen3" }))
  H.save(player)
  local new = H.record(AFTER, "player_outfits", 900, { jacket = { "main", 7 } })
  H.insert({ new })
  local original = {}
  for i, record in ipairs(records) do original[i] = record end
  original[3], want[3] = player, player
  original[#original + 1], want[#want + 1] = new, new

  local half = false
  for _, limit in ipairs({ 0, 1, 2, 4, 5, 200 }) do
    automatic.deps.db = H.flaky(limit)
    local result, reason = automatic:undo(run)
    same(result, nil, "an undo that stops after " .. limit .. " writes")
    same(reason, H.DIED, "the reason")
    assert(not Saves.canSave({}), "saves must stay closed")
    local rows, old, newer = H.read(original), 0, 0
    for i, record in ipairs(original) do
      local row = rows[record.table .. " " .. record.id]
      local isOld, isNew = H.matches(row, record), H.matches(row, want[i])
      assert(isOld or isNew, record.table .. " " .. record.id .. " is neither corrected nor undone")
      if not isNew then old = old + 1 elseif not isOld then newer = newer + 1 end
    end
    half = half or (old > 0 and newer > 0)
  end
  assert(half, "no interruption left the undo half done")
  automatic.deps.db = db
  local result = assert(automatic:undo(run))
  same(result.runs, 1)
  same(result.kept, 1, "records that a player changed later")
  H.compare(original, "after the undo")
  assert(not Saves.canSave({}), "saves must stay closed after an undo")

  automatic:run()
  local again = settledAll(original, AFTER)
  again[3], again[#again] = player, new
  H.compare(again, "corrected again")
  assert(Saves.canSave({}))
  ok("undo: everything is as before except later saves, after 6 interrupted tries; the next correction is right")
end

-- 9. Text that is not ASCII: `playerskins` is latin1 and the other tables are utf8mb4.
local function accentScenario()
  H.version = 5
  local LABEL = "Le\u{F3}n \u{D1}and\u{FA} \u{20AC}"
  -- The same record, with a label in each garment: `raw` are the texts that the database must have.
  local function labelled(record, six)
    local texts = {}
    for column, text in pairs(H.columns(record, six)) do
      texts[column] = text:gsub('"texture":0', '"label":"' .. LABEL .. '","texture":0')
    end
    return setmetatable({ raw = texts }, { __index = record })
  end
  local names = { "playerskins", "users", "player_outfits" }
  local before, after = {}, {}
  for i, name in ipairs(names) do
    local record = H.record(BEFORE, name, tostring(i), { jacket = { "main", 5 } })
    before[i], after[i] = labelled(record), labelled(H.settled(record, AFTER))
  end

  local registry = corrected(before)
  local automatic = H.automatic(registry)
  automatic:run()
  H.compare(after, "with accents, corrected")
  assert(Saves.canSave({}), "the saves must open")
  local result = assert(automatic:undo(Wardlock.Undo.list(db)[1].run))
  same(result.kept, 0, "records that the undo did not put back")
  H.compare(before, "with accents, undone")

  -- A player saves the latin1 record between the read and the write, and only an accent changes.
  registry = corrected(before)
  local racing = H.flaky()
  local transaction, saved = racing.transaction, false
  local player = { skin = before[1].raw.skin:gsub("\u{F3}", "o") }
  function racing.transaction(queries)
    if not saved and queries[1].values[2] == "playerskins" then
      saved = true
      same(db.update("UPDATE `playerskins` SET `skin` = ? WHERE `id` = ?", { player.skin, before[1].id }), 1)
    end
    return transaction(queries)
  end
  local report = assert(H.correct(registry, nil, racing))
  assert(saved, "the player did not save")
  same(report.records.skipped, 1, "skipped records")
  same(H.read({ before[1] })["playerskins 1"].skin, player.skin, "the clothes of the player")

  -- On 6.x, a garment already has a collection with an accent, and another one of the same skin has none yet.
  local packs = { base, { "ropa_le\u{F3}n", jacket = 40, hat = 8 } }
  registry = H.reset(6)
  H.register(registry, packs)
  local skin = H.record(packs, "playerskins", "1", { jacket = { packs[2][1], 5 }, hat = { packs[2][1], 2 } })
  local half = { raw = H.columns(skin, function(kind) return kind == "jacket" end) }
  H.insert({ setmetatable(half, { __index = skin }) })
  H.finished(registry, { version = 6 })
  H.compare({ skin }, "6.x, a collection with an accent", function() return true end)
  ok("accents: corrected, undone, and a save of a player that only changes an accent is kept")
end

local function laterSaveScenario()
  local before = { { "", jacket = 400, hat = 10 }, { "main", jacket = 20, hat = 8 } }
  local after = { before[1], { "added", jacket = 5, hat = 3 }, before[2] }
  for _, empty in ipairs({ false, true }) do
    -- The correction changes the jackets. The hats are of the base game, or there are none and the column is NULL.
    local function outfit(packs, id, hat)
      return H.record(packs, "player_outfits", id, { jacket = { "main", 1 }, hat = hat })
    end
    local hat = not empty and { "", 2 } or nil
    local registry = H.reset(5)
    H.register(registry, before)
    local records = { outfit(before, 1, hat), outfit(before, 2, hat) }
    H.insert(records)
    if empty then db.update("UPDATE `player_outfits` SET `props` = NULL", {}) end
    H.finished(registry, { version = 5 })
    H.register(registry, after)
    local automatic = H.automatic(registry)
    automatic:run()
    assert(Saves.canSave({}), "the saves must open")
    -- The player only changes the hat.
    local player = outfit(after, 1, { "added", 1 })
    H.save(player)
    local result = assert(automatic:undo(Wardlock.Undo.list(db)[1].run))
    same(result.kept, 1, "records that a player changed later")
    same(result.restored, 1, "records that nobody changed later")
    assert(H.matches(H.read({ player })["player_outfits 1"], player), "after the undo: what the player saved later")
    local row = db.query("SELECT `components`, `props` FROM `player_outfits` WHERE `id` = 2", {})[1]
    same(row.components, H.columns(records[2]).components, "the jacket that nobody changed")
    if empty then same(row.props, nil, "the empty column") end
    local left = Wardlock.Undo.list(db)
    same(left[1].records, 1, "the record that was kept")
    same(#left, 2, "an empty column does not hide the correction before")
    automatic:run()
    assert(H.matches(H.read({ player })["player_outfits 1"], player), "corrected again: what the player saved later")
  end
  ok("later save: a record saved after the correction keeps all its garments, also if a column was empty")
end

-- A pack was replaced, and the player chose a garment of the new one that has the same number. The next correction must
-- read it with the list of now, and the outfit that nobody saved keeps its old number.
local function chosenAgainScenario()
  H.version = 5
  local game = { "", jacket = 400, hat = 10 }
  local old = { game, { "main", jacket = 20, hat = 8 } }
  local replaced = { game, { "new", jacket = 20, hat = 8 } }
  local later = { game, { "added", jacket = 5, hat = 3 }, { "new", jacket = 20, hat = 8 } }
  local function outfit(packs, id, pack) return H.record(packs, "player_outfits", id, { jacket = { pack, 1 } }) end
  local registry = H.reset(5)
  H.register(registry, old)
  local records = { outfit(old, 1, "main"), outfit(old, 2, "main") }
  H.insert(records)
  H.finished(registry, { version = 5 })
  H.register(registry, replaced)
  local automatic = H.automatic(registry)
  automatic:run()
  H.compare(records, "without their pack, they keep the number")
  local player = outfit(replaced, 1, "new")
  same(H.columns(player).components, H.columns(records[1]).components, "the same number")
  H.save(player)
  same(Wardlock.Correction.saved(db, "player_outfits", 1), 1, "garments that are forgotten")
  same(Wardlock.Correction.saved(db, "player_outfits", 1), 0, "the second time")
  H.register(registry, later)
  automatic:run()
  H.compare({ outfit(later, 1, "new"), records[2] }, "after the next correction")
  ok("chosen again: a garment with the number of a removed one is corrected as the new one")
end

-- The copies of old corrections are deleted, and the last one can still be undone.
local function oldCopiesScenario(version)
  local records = wardrobe(20, version)
  local registry = corrected(records)
  local automatic = H.automatic(registry)
  automatic:run() -- to list 2
  H.register(registry, BEFORE)
  automatic.deps.db = H.flaky(9) -- to list 3, interrupted
  automatic:run()
  automatic.deps.db = db
  H.register(registry, { base, gone, added, main })
  automatic:run() -- to list 4, and it finishes
  local middle = H.read(records)
  H.register(registry, { base, main, added, gone })
  automatic:run() -- to list 5
  local last = H.read(records)

  local runs = Wardlock.Undo.copies(db)
  same(#runs, 4, "corrections with copies")
  assert(runs[1].reason, "the last one cannot be deleted")
  assert(not runs[2].reason and runs[3].reason and not runs[4].reason, "the interrupted one waits for the one after it")
  local count = "SELECT COUNT(*) AS `total` FROM `wardlock_backups` WHERE `run` = ?"
  local kept = "SELECT COUNT(*) AS `total` FROM `wardlock_kept_garments`"
  local garments, needed = H.count(kept), H.count(count, { runs[1].run })
  same(Wardlock.Undo.deleteCopies(db, runs[1].run), nil)
  for i = 2, 4 do
    same(H.count(count, { runs[i].run }), runs[i].copies, "the number that it shows")
    same(Wardlock.Undo.deleteCopies(db, runs[i].run), runs[i].copies, "deleted copies")
    same(H.count(count, { runs[i].run }), 0)
  end
  same(H.count(count, { runs[1].run }), needed, "the copies of the last one")
  same(H.count(kept), garments, "the kept garments")

  local function equal(rows, want, name)
    for id, row in pairs(want) do
      for column, text in pairs(row) do same(rows[id][column], text, name .. ": " .. id) end
    end
  end
  equal(H.read(records), last, "deleting changes no clothes")
  assert(automatic:undo(runs[1].run))
  equal(H.read(records), middle, "undone")
  automatic:run()
  equal(H.read(records), last, "corrected again")
  ok("old copies: deleted, and the last correction is undone and made again as before")
end

-- An interrupted correction says which list its records belong to. Its copies can only go after the ones of the next
-- correction: if that one could be undone without them, these garments would be taken as others.
local function copiesOrderScenario(version)
  H.version = version
  local pad = function(name) return { name, jacket = 7, hat = 2, hair = 2 } end
  local lists = { { base, main }, { base, pad("x"), main }, { base, pad("x"), pad("y"), main },
    { base, pad("x"), pad("y"), pad("z"), main } }
  local registry = H.reset(version)
  H.register(registry, lists[1])
  local records = {}
  for i = 1, 6 do records[i] = H.record(lists[1], "player_outfits", i, { jacket = { "main", i } }) end
  H.insert(records)
  local automatic = H.automatic(registry)
  automatic:run()
  for i = 2, 4 do -- every record moves in each one, and the first one stops in the middle
    H.register(registry, lists[i])
    automatic.deps.db = i == 2 and H.flaky(3) or db
    automatic:run()
  end
  H.compare(settledAll(records, lists[4]), "corrected")

  local runs = Wardlock.Undo.copies(db)
  same(#runs, 3, "corrections with copies")
  local half, later = runs[3].run, runs[2].run
  same(select(2, Wardlock.Undo.deleteCopies(db, half)), "first delete the copies of " .. later)
  assert(Wardlock.Undo.deleteCopies(db, later))
  assert(Wardlock.Undo.deleteCopies(db, half))
  for _ = 1, 2 do assert(automatic:undo(Wardlock.Undo.list(db)[1].run)) end
  automatic:run()
  H.compare(settledAll(records, lists[4]), "undone twice and corrected again")
  ok("old copies: the ones of an interrupted correction go after the ones of the next")
end

-- After the correction, a player chooses the garment that now has the number of before, so the text is the same one.
local function sameTextScenario(version)
  H.version = version
  local before = { { "", jacket = 400, hat = 10 }, { "main", jacket = 20, hat = 8 } }
  local after = { before[1], { "added", jacket = 5, hat = 3 }, before[2] }
  local registry = H.reset(version)
  H.register(registry, before)
  local records = {}
  for i = 1, 2 do
    records[i] = H.record(before, "player_outfits", i, { jacket = { "main", 1 }, hat = { "", 2 } })
  end
  H.insert(records)
  H.finished(registry)
  H.register(registry, after)
  local automatic = H.automatic(registry)
  automatic:run()
  local player = H.record(after, "player_outfits", 1, { jacket = { "added", 1 }, hat = { "", 2 } })
  assert(H.matches(H.columns(player), records[1]), "the text of before")
  H.save(player)

  local run = Wardlock.Undo.list(db)[1].run
  for limit = 0, 4 do -- the mark, the correction that opens again, and each record
    automatic.deps.db = H.flaky(limit)
    if automatic:undo(run) then break end
    assert(H.matches(H.read({ player })["player_outfits 1"], player), "an undo that stops after " .. limit)
  end
  automatic.deps.db = db
  local result = assert(automatic:undo(run))
  same(result.kept, 1, "records that a player changed later")
  same(Wardlock.Undo.list(db)[1].records, 1, "the copies of the other record are deleted")
  H.compare({ player, records[2] }, "after the undo")
  automatic:run()
  H.compare({ player, H.settled(records[2], after) }, "corrected again")
  ok("same text: a garment saved later with the number of before is not taken as the old one")
end

-- qb-clothing saves the current clothes by deleting the row and inserting another one, so their `id` changes.
local function newRowScenario()
  H.version = QB
  local records = { H.record(BEFORE, "playerskins", 1, { jacket = { "main", 5 }, hat = { "main", 2 } }),
    H.record(BEFORE, "playerskins", 2, { jacket = { "main", 6 }, hat = { "main", 3 } }) }
  local registry = corrected(records)
  local automatic = H.automatic(registry)
  automatic:run()
  local player = H.record(AFTER, "playerskins", 3, { jacket = { "added", 1 }, hat = { "main", 2 } })
  player.owner = "citizen1"
  db.update("DELETE FROM `playerskins` WHERE `citizenid` = ?", { "citizen1" })
  H.insert({ player })
  local result = assert(automatic:undo(Wardlock.Undo.list(db)[1].run))
  same(result.restored, 1, "records that nobody saved later")
  H.compare({ player, records[2] }, "after the undo")
  automatic:run()
  H.compare({ player, H.settled(records[2], AFTER) }, "corrected again")
  ok("new row: clothes that were saved again with another id are not changed by the undo or the next correction")
end

registryScenario()
-- qb-clothing only saves numbers, like 5.x, so it passes the same tests.
for _, version in ipairs({ 5, QB }) do
  io.stderr:write(version == QB and "qb-clothing" or "illenium-appearance 5.x", "\n")
  correctionScenario(version)
  interruptionScenario(version)
  pausedScenario(version)
  returnScenario(version)
  backupScenario(version)
  undoScenario(version)
  sameTextScenario(version)
  oldCopiesScenario(version)
  copiesOrderScenario(version)
end
newRowScenario()
sixScenario()
accentScenario()
laterSaveScenario()
chosenAgainScenario()

-- 10. Random changes.
local random = dofile("tests/database/random.lua")
for _, version in ipairs({ 5, QB }) do random(H, ok, version) end
