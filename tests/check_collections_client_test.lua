-- luacheck: ignore 1
-- Runs the whole command with a fake game: two collections, only in slot 0.
local COUNT = { [""] = 3, my_pack = 2 }
local NAMES = { [0] = "", [1] = "my_pack" }
local HASH = { mp_m_freemode_01 = 11, mp_f_freemode_01 = 22 }
local handler, out, clock, loads, broken, created = nil, {}, 0, true, false, {}
local live, released = 0, 0

local function count(ped, slot, name) assert(created[ped]) return slot == 0 and COUNT[name] or 0 end
local function total(ped, slot) return count(ped, slot, "") + count(ped, slot, "my_pack") end
local function name(ped, slot, i) assert(created[ped] and slot == 0) return i < 3 and "" or "my_pack" end
local function index(ped, slot, i) assert(created[ped] and slot == 0) return i < 3 and i or i - 3 end
local function global(ped, slot, collection, i)
  assert(created[ped] and slot == 0)
  if broken then return 99 end
  return collection == "" and i or i + 3
end
GetPedCollectionsCount = function(ped) assert(created[ped]) return 2 end
GetPedCollectionName = function(_, i) return NAMES[i] end
GetNumberOfPedDrawableVariations, GetNumberOfPedPropDrawableVariations = total, total
GetNumberOfPedCollectionDrawableVariations, GetNumberOfPedCollectionPropDrawableVariations = count, count
GetPedCollectionNameFromDrawable, GetPedCollectionNameFromProp = name, name
GetPedCollectionLocalIndexFromDrawable, GetPedCollectionLocalIndexFromProp = index, index
GetPedDrawableGlobalIndexFromCollection, GetPedPropGlobalIndexFromCollection = global, global
GetGameBuildNumber = function() return 3258 end
GetHashKey = function(model) return assert(HASH[model]) end
RequestModel = function() end
HasModelLoaded = function() return loads end
SetModelAsNoLongerNeeded = function() released = released + 1 end
GetGameTimer = function() return clock end
Wait = function() clock = clock + 100 end
PlayerPedId = function() return 1 end
GetEntityCoords = function() return { x = 1.0, y = 2.0, z = 3.0 } end
CreatePed = function(_, hash, _, _, _, _, network)
  assert(network == false, "the ped must be local")
  live = live + 1
  created[hash * 10] = true
  return hash * 10
end
FreezeEntityPosition = function(ped, on) assert(created[ped] and on == true) end
SetEntityVisible = function(ped, on) assert(created[ped] and on == false) end
DeletePed = function(ped) assert(created[ped]) created[ped] = nil live = live - 1 end
CreateThread = function(fn) fn() end
RegisterCommand = function(command, fn, restricted)
  assert(command == "wardlock_check_collections" and restricted == false)
  handler = fn
end
local stop
AddEventHandler = function(event, fn)
  assert(event == "onResourceStop")
  stop = fn
end
GetCurrentResourceName = function() return "check-collections" end

print = function(line) out[#out + 1] = line end

dofile("tools/check-collections/logic.lua")
dofile("tools/check-collections/client.lua")

local function run()
  out = {}
  handler()
  assert(live == 0, "the ped must be deleted")
  return table.concat(out, "\n")
end
local function has(text, wanted) assert(text:find(wanted, 1, true), "missing '" .. wanted .. "' in:\n" .. text) end

local text = run()
has(text, "[check-collections] game build 3258")
has(text, "mp_m_freemode_01: 2 collections")
has(text, "  0: ''")
has(text, "  1: 'my_pack'")
has(text, "mp_m_freemode_01: 10 drawables checked, 0 failures")
has(text, "mp_m_freemode_01: PASS")
has(text, "mp_f_freemode_01: PASS")
assert(released == 2)

broken = true
text = run()
has(text, "mp_m_freemode_01: 10 drawables checked, 10 failures")
has(text, "  component 0 'my_pack' 1: global is 99, expected 4")
has(text, "mp_m_freemode_01: FAIL")
broken = false

COUNT = { [""] = 0, my_pack = 0 }
has(run(), "mp_f_freemode_01: FAIL")
COUNT = { [""] = 3, my_pack = 2 }

loads = false
text = run()
has(text, "mp_m_freemode_01: the model did not load")
has(text, "mp_f_freemode_01: FAIL")
loads = true

-- An error deletes the ped and does not leave the command blocked.
local original = GetPedCollectionName
GetPedCollectionName = function() error("boom") end
has(run(), "boom")
GetPedCollectionName = original
has(run(), "mp_f_freemode_01: PASS")

-- Stopping the resource in the middle deletes the ped; stopping another one does not.
GetPedCollectionName = function()
  stop("other")
  assert(live == 1)
  stop("check-collections")
  assert(live == 0)
  error("stopped")
end
has(run(), "stopped")
GetPedCollectionName = original
