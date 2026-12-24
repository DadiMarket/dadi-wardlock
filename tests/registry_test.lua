dofile("shared/clothing_list.lua")
dofile("server/clothing_list.lua")
dofile("server/registry.lua")
local List, Registry = Wardlock.ClothingList, Wardlock.Registry
local sample, database = dofile("tests/sample_list.lua"), dofile("tests/fake_database.lua")
local M, F = "mp_m_freemode_01", "mp_f_freemode_01"

local function same(got, want) assert(got == want, ("got %s, want %s"):format(tostring(got), tostring(want))) end
-- A list where every component slot of both peds has these collections: { name, textures of each garment }.
local function build(...)
  local list = sample()
  for _, ped in pairs(list.peds) do
    ped.collections = {}
    for c, item in ipairs({ ... }) do ped.collections[c] = item[1] end
    for kind, slots in pairs(List.slots) do
      for i = 1, slots do
        local slot = { total = 0, textures = {} }
        for c, item in ipairs({ ... }) do
          slot.textures[c] = kind == "component" and item[2] or {}
          slot.total = slot.total + #slot.textures[c]
        end
        ped[kind][i] = slot
      end
    end
  end
  return assert(List.check(list))
end
local function id(registry, collection, index)
  return registry:idAt(registry.current, M, "component", 11, collection, index)
end

-- An empty database.
local db = database()
local registry = Registry.load(db)
same(db.created, 2)
same(registry.current, 0)
same(registry:text(), nil)
same(registry:list(1), nil)
same(registry:idAt(1, M, "component", 0, "", 0), nil)
same(registry:positionOf(1), nil)

-- Every garment gets a unique ID: 12 slots of 2 peds, with 2 + 3 garments.
local base, pack = { "", { 4, 1 } }, { "my_pack", { 2, 2, 2 } }
local number, added = registry:register(build(base, pack))
same(number, 1)
same(added, 120)
local seen = {}
for _, row in ipairs(db.garments) do
  assert(math.type(row.id) == "integer" and row.id > 0 and not seen[row.id])
  seen[row.id] = true
end
same(#db.garments, 120)
local jacket = id(registry, "my_pack", 1)
assert(jacket and jacket ~= registry:idAt(1, F, "component", 11, "my_pack", 1))
assert(jacket ~= registry:idAt(1, M, "component", 10, "my_pack", 1))
local collection, index = registry:positionOf(jacket)
same(collection, "my_pack")
same(index, 1)

-- `-1`, and positions that do not exist, have no ID.
same(id(registry, "my_pack", -1), nil)
same(registry:idAt(1, M, "prop", 0, "", -1), nil)
same(id(registry, "my_pack", 3), nil)
same(id(registry, "other", 0), nil)

-- The same list again changes nothing, not even with another game build.
local again = build(base, pack)
again.build = 9999
number, added = registry:register(again)
same(number, 1)
same(added, 0)
same(db.transactions, 1)

-- Another pack before this one: the numbers move, and the IDs stay.
number, added = registry:register(build(base, { "a_pack", { 1 } }, pack))
same(number, 2)
same(added, 24)
same(id(registry, "my_pack", 1), jacket)

-- Garments at the end of the pack get new IDs, and the rest keep theirs.
number, added = registry:register(build(base, { "a_pack", { 1 } }, { "my_pack", { 2, 2, 2, 5 } }))
same(number, 3)
same(added, 24)
same(id(registry, "my_pack", 1), jacket)
local last = id(registry, "my_pack", 3)
assert(last > jacket)

-- A removed pack keeps its IDs, and recovers them when it comes back, also after a restart.
number, added = registry:register(build(base))
same(number, 4)
same(added, 0)
same((registry:positionOf(jacket)), "my_pack")
local restarted = Registry.load(db)
same(restarted.current, 4)
same(restarted:text(), registry:text())
number, added = restarted:register(build(base, { "my_pack", { 2, 2, 2, 5 } }))
same(number, 5)
same(added, 0)
same(id(restarted, "my_pack", 1), jacket)
same(id(restarted, "my_pack", 3), last)

-- After a restart, the same list is not stored again, and new IDs do not repeat old ones.
restarted = Registry.load(db)
same(restarted:register(build(base, { "my_pack", { 2, 2, 2, 5 } })), 5)
same(#db.lists, 5)
restarted:register(build(base, { "new", { 1 } }))
local unique = {}
for _, row in ipairs(db.garments) do
  assert(not unique[row.id], "repeated ID")
  unique[row.id] = true
end
assert(id(restarted, "new", 0) > last)

-- The previous lists are kept as they were.
local first = restarted:list(1)
same(List.encode(first), List.encode(build(base, pack)))
same(first.build, 3407)
same(first.peds[M].component[1].total, 5)
same(math.type(first.peds[M].component[1].textures[1][1]), "integer")
same(restarted:list(1), first)
same(restarted:list(99), nil)
local mixed = assert(List.check(sample()))
same(List.encode(List.decode(List.encode(mixed), 1)), List.encode(mixed))
assert(List.check(List.decode(List.encode(mixed), 1)), "a decoded list is a valid list")

-- If the database fails, nothing changes in memory and the same list can be tried again.
for _, how in ipairs({ true, "raises" }) do
  db = database()
  registry = Registry.load(db)
  registry:register(build(base))
  db.broken = how
  local reason
  number, reason = registry:register(build(base, pack))
  same(number, nil)
  assert(reason:find("could not be saved", 1, true))
  same(registry.current, 1)
  same(id(registry, "my_pack", 0), nil)
  db.broken = nil
  number, added = registry:register(build(base, pack))
  same(number, 2)
  same(added, 72)
end
db.broken = true
assert(not pcall(Registry.load, db), "loading must not hide an error of the database")
db.broken = nil

-- Two registries of the same database: it rejects the second list, and nothing is mixed.
db.during = function()
  db.during = nil
  same(Registry.load(db):register(build(base, { "fast", { 1 } })), 3)
end
same(registry:register(build(base, { "slow", { 1 } })), nil)
same(registry.current, 2)
same(id(registry, "slow", 0), nil)
registry = Registry.load(db)
same(registry.current, 3)
assert(id(registry, "fast", 0))
same(registry:idAt(3, M, "component", 11, "slow", 0), nil)

-- A list that arrives while another one is being saved does not reach the database, and the first one is saved.
db = database()
local onPause = function() end
registry = Registry.load(db, function() onPause() end)
local large = {}
for i = 1, 100 do large[i] = 1 end
local tried = 0
local function second()
  local result, reason = registry:register(build(base, pack))
  same(result, nil)
  same(reason, "another list is being saved")
  tried = tried + 1
end
onPause, db.during = second, second
number, added = registry:register(build({ "", large }))
same(number, 1)
same(added, 2400)
same(db.transactions, 1)
assert(tried > 3, "it was tried before, during and after the transaction: " .. tried)
onPause, db.during = function() end, nil

-- The next list is accepted after one that ended, one that failed, and one that raised an error.
same(registry:register(build(base, { "ended", large })), 2)
db.broken = true
same(registry:register(build(base, { "failed", large })), nil)
db.broken = nil
same(registry:register(build(base, { "failed", large })), 3)
onPause = function() error("stopped here") end
local ok, problem = pcall(registry.register, registry, build(base, { "raised", large }))
assert(not ok and problem:find("stopped here", 1, true), "the error must not be hidden")
same(registry.current, 3)
onPause = function() end
same(registry:register(build(base, { "raised", large })), 4)

-- A garment that moved has two rows: each list gives the garment that was there.
db = database()
Registry.load(db):register(build(base))
db.lists[2] = { number = 2, build = 1, content = List.encode(build({ "", { 4, 1, 1 } })) }
local moved
for _, row in ipairs(db.garments) do
  if row.ped == M and row.slot == 11 and row.local_index == 1 then moved = row.id end
end
db.garments[#db.garments + 1] = { id = moved, first_list = 2, ped = M, kind = "component", slot = 11, collection = "",
  local_index = 2 }
registry = Registry.load(db)
same(registry:idAt(1, M, "component", 11, "", 1), moved)
same(registry:idAt(1, M, "component", 11, "", 2), nil)
same(registry:idAt(2, M, "component", 11, "", 2), moved)
same(select(2, registry:positionOf(moved)), 2)
-- Its old position is free, so what is there in the next list is a new garment.
registry:register(build({ "", { 4, 7, 1 } }))
assert(id(registry, "", 1) ~= moved and id(registry, "", 2) == moved)
same(registry:idAt(1, M, "component", 11, "", 1), moved)

-- Many garments go in several queries.
db = database()
local many = {}
for i = 1, 1000 do many[i] = 1 end
registry = Registry.load(db)
same(select(2, registry:register(build({ "", many }))), 24000)
same(#db.garments, 24000)
same(db.largest, 500)
restarted = Registry.load(db) -- in pages
same(id(restarted, "", 999), id(registry, "", 999))
same(restarted.lastId, 24000)

-- The name of a collection comes from a client: it cannot change the query.
local evil = "x') -- ? é (9 'a\\"
db = database()
registry = Registry.load(db)
same(select(2, registry:register(build(base, { evil, { 1 } }))), 72)
same(#db.garments, 72)
same((Registry.load(db):positionOf(id(registry, evil, 0))), evil)

-- The work is spread over frames. If it stops at any of them, the list is saved completely or not at all.
db = database()
Registry.load(db):register(build(base))
local before, after = #db.garments, 4800
local some = table.move(many, 1, 200, 1, {})
local frames = 0
repeat
  registry = Registry.load(db, function() if coroutine.isyieldable() then coroutine.yield() end end)
  local work = coroutine.create(function() return registry:register(build({ "", some })) end)
  for _ = 0, frames do assert(coroutine.resume(work)) end
  local finished = coroutine.status(work) == "dead"
  same(registry.current, finished and 2 or 1)
  same(registry:text(), db.lists[registry.current].content)
  local stored = #db.lists == 2
  same(#db.garments, stored and after or before)
  same(Registry.load(db).current, #db.lists)
  if stored and not finished then -- stopped after saving: it is there after a restart
    same(id(registry, "", 199), nil)
    assert(id(Registry.load(db), "", 199))
  end
  frames = frames + 1
until stored
assert(frames > 8, "4,800 garments cannot be done in a few frames: " .. frames)

-- Together with the converter: a saved number follows its garment.
dofile("server/converter.lua")
db = database()
registry = Registry.load(db)
registry:register(build({ "", { 1, 1, 1 } }, pack))
local converter = Wardlock.Converter.new(registry:source())
local function convert(from, saved, want, status)
  local result = converter:convert(from, M, "component", 11, saved)
  same(result.number, want)
  same(result.status, status)
end
convert(1, 4, 4, "ok")
registry:register(build({ "", { 1, 1, 1 } }, { "dlc", { 1, 1 } }, pack))
convert(1, 4, 6, "ok")
convert(1, 2, 2, "ok")
convert(2, 4, 4, "ok")
registry:register(build({ "", { 1, 1, 1 } }))
convert(1, 4, 4, "missing")
convert(1, 6, 6, "not in list")
registry:register(build({ "", { 1, 1, 1, 1 } }, pack))
convert(1, 4, 5, "ok")
convert(2, 6, 5, "ok")
registry = Registry.load(db)
converter = Wardlock.Converter.new(registry:source())
convert(1, 4, 5, "ok")
