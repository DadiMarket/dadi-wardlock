dofile("server/converter.lua")

local M, F = "mp_m_freemode_01", "mp_f_freemode_01"

-- Builds a list. Each slot says how many garments each collection has.
local function list(collections, component0, prop0)
  local function slot(counts)
    local result = { total = 0, textures = {} }
    for c = 1, #collections do
      result.textures[c] = {}
      for i = 1, counts and counts[c] or 0 do result.textures[c][i] = 1 end
      result.total = result.total + #result.textures[c]
    end
    return result
  end
  local built = { build = 3407, peds = {} }
  for _, model in ipairs({ M, F }) do
    local ped = { collections = collections, component = {}, prop = {} }
    for i = 1, 12 do ped.component[i] = slot(i == 1 and component0 or nil) end
    for i = 1, 13 do ped.prop[i] = slot(i == 1 and prop0 or nil) end
    built.peds[model] = ped
  end
  return built
end

local function same(got, want, name)
  assert(got == want and math.type(got) == math.type(want),
    ("%s: got %s, want %s"):format(name or "value", tostring(got), tostring(want)))
end

-- List 1: base 0-2, pack 3-6, last 7-8. List 2: a DLC and an empty collection come before the pack.
local lists = {
  list({ "", "pack", "last" }, { 3, 4, 2 }, { 1, 2, 0 }),
  list({ "", "dlc", "empty", "pack", "last" }, { 3, 5, 0, 4, 2 }, { 1, 1, 0, 2, 0 }),
}
-- The registry of the test: the ID says the first position of the garment. `moved` has the ones with another one now.
local reads = 0
local moved, unknown = {}, {}
local function name(...) return table.concat({ ... }, "/") end
local paused = {} -- by list and collection
local source = {
  current = 2,
  isPaused = function(number, _, collection) return paused[number .. collection] == true end,
  list = function(number)
    reads = reads + 1
    return lists[number]
  end,
  idAt = function(number, ...)
    assert(lists[number], "asked for a list that does not exist")
    local id = name(...)
    return not unknown[id] and id or nil
  end,
  positionOf = function(id)
    if moved[id] ~= nil then
      if not moved[id] then return nil end
      return moved[id][1], moved[id][2]
    end
    local collection, index = id:match("^[^/]+/[^/]+/[^/]+/([^/]*)/(%d+)$")
    return collection, tonumber(index)
  end,
}
local converter = Wardlock.Converter.new(source)

local function check(from, kind, slot, number, want, status, collection, index)
  local got = converter:convert(from, M, kind, slot, number)
  local label = ("list %s, %s %s, number %s"):format(tostring(from), tostring(kind), tostring(slot), tostring(number))
  same(got.status, status, label)
  if want == want then same(got.number, want, label) else assert(got.number ~= got.number, label) end
  same(got.collection, collection, label)
  same(got.index, index, label)
  assert((got.id ~= nil) == (status == "ok" or status == "missing"
    or status == "paused" and index ~= nil), label .. ": id")
  return got
end

-- The first and the last garment of each collection.
check(1, "component", 0, 0, 0, "ok", "", 0)
check(1, "component", 0, 2, 2, "ok", "", 2)
check(1, "component", 0, 3, 8, "ok", "pack", 0)
check(1, "component", 0, 6, 11, "ok", "pack", 3)
check(1, "component", 0, 7, 12, "ok", "last", 0)
check(1, "component", 0, 8, 13, "ok", "last", 1)
check(1, "prop", 0, 0, 0, "ok", "", 0)
check(1, "prop", 0, 1, 2, "ok", "pack", 0)
check(1, "prop", 0, 2, 3, "ok", "pack", 1)
same(check(1, "component", 0, 3, 8, "ok", "pack", 0).id, name(M, "component", 0, "pack", 0), "id")
same(converter:convert(1, F, "component", 0, 3).id, name(F, "component", 0, "pack", 0), "id of the other ped")

-- A list converted to itself gives the same number, also around the empty collection.
for number = 0, 13 do
  local got = converter:convert(2, M, "component", 0, number)
  same(got.status, "ok")
  same(got.number, number)
  assert(got.collection ~= "empty")
end

-- Nothing is worn.
check(1, "prop", 0, -1, -1, "none")
check(1, "component", 0, -1, -1, "none")
check(1, "prop", 0, -1.0, -1, "none")
check(9, "prop", 0, -1, -1, "none")

-- JSON can give 12.0. The result is an integer. A number that cannot be converted is returned as it was.
check(1, "component", 0, 3.0, 8, "ok", "pack", 0)
check(1, "component", 0, 9.0, 9.0, "not in list")
for _, number in ipairs({ 9, -2, 3.5, math.huge, -math.huge, 0 / 0, 2 ^ 70, math.maxinteger, "3", true, {} }) do
  check(1, "component", 0, number, number, "not in list")
end
same(converter:convert(1, M, "component", 0, nil).status, "not in list")

-- Lists, peds and slots that do not exist.
for _, from in ipairs({ 0, 3, -1, "1", 0 / 0, {} }) do check(from, "component", 0, 3, 3, "unknown list") end
same(converter:convert(nil, M, "component", 0, 3).status, "unknown list")
same(converter:convert(1, "a_m_y_hipster_01", "component", 0, 3).status, "not in list")
same(converter:convert(1, nil, "component", 0, 3).status, "not in list")
check(1, "component", 12, 0, 0, "not in list")
check(1, "component", -1, 0, 0, "not in list")
check(1, "component", "0", 0, 0, "not in list")
check(1, "component", nil, 0, 0, "not in list")
check(1, "component", 0.5, 0, 0, "not in list")
check(1, "prop", 13, 0, 0, "not in list")
check(1, "collections", 0, 0, 0, "not in list")
check(1, nil, 0, 0, 0, "not in list")
check(1, "component", 1, 0, 0, "not in list") -- a slot without garments
check(1, "component", 0.0, 3, 8, "ok", "pack", 0)

-- The registry does not know the garment.
unknown[name(M, "component", 0, "pack", 0)] = true
check(1, "component", 0, 3, 3, "not in list")
unknown = {}

-- Garments that moved inside the pack, or to another collection (archive #20).
local function move(collection, index, to)
  moved[name(M, "component", 0, collection, index)] = to
end
move("pack", 0, { "pack", 3 })
move("pack", 1, { "last", 1 })
check(1, "component", 0, 3, 11, "ok", "pack", 3)
check(1, "component", 0, 4, 13, "ok", "last", 1)

-- A garment that is not there now keeps its number: no position, no collection, or a shorter collection.
move("pack", 0, false)
check(1, "component", 0, 3, 3, "missing")
for _, to in ipairs({ { "gone", 0 }, { "empty", 0 }, { "pack", 4 }, { "last", 2 } }) do
  move("pack", 0, to)
  local got = converter:convert(1, M, "component", 0, 3)
  same(got.status, "missing")
  same(got.number, 3)
  same(got.collection, to[1])
  same(got.index, to[2])
end
moved = {}

-- The current list changes while the converter is in use.
lists[3] = list({ "", "last", "pack" }, { 3, 2, 4 })
source.current = 3
check(1, "component", 0, 3, 5, "ok", "pack", 0)
check(2, "component", 0, 8, 5, "ok", "pack", 0)
source.current = 4
check(1, "component", 0, 3, 3, "unknown list")
source.current = nil
check(1, "component", 0, 3, 3, "unknown list")
source.current = 2

-- A list that did not exist can appear later.
lists[4] = list({ "", "pack" }, { 0, 4 })
check(4, "component", 0, 0, 8, "ok", "pack", 0)

-- The lists are read once, and nobody changes them.
local function text(value)
  if type(value) ~= "table" then return tostring(value) end
  local parts = {}
  for key, item in pairs(value) do parts[#parts + 1] = tostring(key) .. "=" .. text(item) end
  table.sort(parts)
  return "{" .. table.concat(parts, ",") .. "}"
end
local before = text(lists)
converter, reads = Wardlock.Converter.new(source), 0
for _ = 1, 50 do
  for number = 0, 8 do same(converter:convert(1, M, "component", 0, number).status, "ok") end
end
same(reads, 2)
same(text(lists), before)

-- A paused pack: its numbers are kept if it is paused now, or if it was in the list of the number.
converter = Wardlock.Converter.new(source)
check(1, "component", 0, 4, 9, "ok", "pack", 1)
paused["2pack"] = true
check(1, "component", 0, 4, 4, "paused", "pack", 1)
check(2, "component", 0, 9, 9, "paused", "pack")
check(1, "component", 0, 7, 12, "ok", "last", 0)
paused = { ["1pack"] = true }
check(1, "component", 0, 4, 4, "paused", "pack")
check(2, "component", 0, 9, 9, "ok", "pack", 1)
