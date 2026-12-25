dofile("shared/clothing_list.lua")
dofile("server/clothing_list.lua")
dofile("server/packs.lua")
dofile("server/registry.lua")
dofile("server/saves.lua")
local Saves = Wardlock.Saves
local M = "mp_m_freemode_01"

local function check(save, allowed, note)
  local got, text = Saves.canSave(save)
  assert(got == allowed, tostring(got) .. " " .. tostring(text))
  if note then assert(text and text:find(note, 1, true), tostring(text)) else assert(text == nil, text) end
end

-- In every slot: 0 to 2 are of the base game, 3 and 4 of `sick`, 5 of `fine`. With `before`, `sick` is the last one.
local function build(before)
  local list = dofile("tests/sample_list.lua")()
  for _, ped in pairs(list.peds) do
    ped.collections = before and { "", "fine", "sick" } or { "", "sick", "fine" }
    for kind, slots in pairs(Wardlock.ClothingList.slots) do
      for i = 1, slots do
        local sick, fine = { 1, 1 }, { 1 }
        ped[kind][i] = { total = 6, textures = { { 1, 1, 1 }, before and fine or sick, before and sick or fine } }
      end
    end
  end
  return assert(Wardlock.ClothingList.check(list))
end
local function clothes(component, prop, hair)
  return {
    player = "ABC", model = M, hair = hair,
    components = { { component_id = 11, drawable = component, texture = 0 } },
    props = { { prop_id = 0, drawable = prop, texture = 0 } },
  }
end

-- Blocked at the start, also with a clothing list.
check({}, false, "has not been checked")
local registry = Wardlock.Registry.load(dofile("tests/fake_database.lua")())
Wardlock.registry = registry
assert(registry:register(build(true)) == 1)
assert(registry:register(build()) == 2)
check(clothes(0, 0), false, "has not been checked")

Saves.open()
check({}, true)
check({ player = "ABC" }, true)
check(clothes(3, 3, 3), true)
check(clothes("anything", {}), true)

Saves.close()
check({}, false, "no reason")
assert(not pcall(Saves.open, { players = {} }))
check({}, false, "no reason") -- an error does not open them
Saves.close("the correction failed")
check(clothes(0, 0), false, "the correction failed")

-- With a paused pack: its players, and the clothes that include it.
Saves.open({ collections = { "sick" }, players = { "XYZ", 42 } })
check({}, true, "paused")
check({ player = "ABC" }, true, "paused")
check({ player = "XYZ" }, false, "the player has")
check({ player = 42 }, false, "the player has")
check({ player = "42" }, false, "the player has")
for number, allowed in pairs({ [0] = true, [2] = true, [3] = false, [4] = false, [5] = true, [6] = false }) do
  check(clothes(number, -1), allowed, allowed and "paused" or "the clothes include")
  check(clothes(0, number), allowed, allowed and "paused" or "the clothes include")
  check(clothes(0, 0, number), allowed, allowed and "paused" or "the clothes include")
end
check({ model = "a_m_y_beach_01", components = {}, props = {} }, true, "paused")

-- What it cannot understand is not allowed while a pack is paused.
for _, bad in ipairs({ -1, 1.5, "3", {}, false, 0 / 0 }) do check(clothes(bad, 0), false, "the clothes include") end
for _, edit in ipairs({
  function(save) save.components = nil end,
  function(save) save.props = "x" end,
  function(save) save.components[1] = 5 end,
  function(save) save.components[1].component_id = 99 end,
  function(save) save.components[1].component_id = -1 end,
  function(save) save.props[1].prop_id = nil end,
}) do
  local save = clothes(0, 0)
  edit(save)
  check(save, false, "the clothes include")
end
-- Before the database has been read, and before there is a list, nothing is known.
Wardlock.registry = nil
check(clothes(0, 0), false, "the clothes include")
Wardlock.registry = Wardlock.Registry.load(dofile("tests/fake_database.lua")())
check(clothes(0, 0), false, "the clothes include")
Wardlock.registry = registry
check(clothes(0, 0), true, "paused")

-- Opening without a pause, or closing, forgets the paused packs.
Saves.open()
check({ player = "XYZ" }, true)
Saves.open({ collections = {}, players = { "XYZ" } })
Saves.close("later")
Saves.open()
check({ player = "XYZ" }, true)
