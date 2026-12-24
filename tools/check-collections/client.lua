-- luacheck: ignore 113 143
-- luacheck: globals CheckCollections

-- Every message is sent through here so the output always has the same prefix.
local function say(message, ...)
  print("[check-collections] " .. message:format(...))
end

local function slots(last)
  local list = {}
  for slot = 0, last do list[#list + 1] = slot end
  return list
end

local function apiFor(ped)
  return {
    collectionsCount = function() return GetPedCollectionsCount(ped) end,
    collectionName = function(i) return GetPedCollectionName(ped, i) end,
    component = {
      slots = slots(11),
      total = function(slot) return GetNumberOfPedDrawableVariations(ped, slot) end,
      count = function(slot, name) return GetNumberOfPedCollectionDrawableVariations(ped, slot, name) end,
      nameFromGlobal = function(slot, global) return GetPedCollectionNameFromDrawable(ped, slot, global) end,
      localFromGlobal = function(slot, global) return GetPedCollectionLocalIndexFromDrawable(ped, slot, global) end,
      globalFromLocal = function(slot, name, i) return GetPedDrawableGlobalIndexFromCollection(ped, slot, name, i) end,
    },
    prop = {
      slots = slots(12),
      total = function(slot) return GetNumberOfPedPropDrawableVariations(ped, slot) end,
      count = function(slot, name) return GetNumberOfPedCollectionPropDrawableVariations(ped, slot, name) end,
      nameFromGlobal = function(slot, global) return GetPedCollectionNameFromProp(ped, slot, global) end,
      localFromGlobal = function(slot, global) return GetPedCollectionLocalIndexFromProp(ped, slot, global) end,
      globalFromLocal = function(slot, name, i) return GetPedPropGlobalIndexFromCollection(ped, slot, name, i) end,
    },
  }
end

local MODELS = { "mp_m_freemode_01", "mp_f_freemode_01" }

local testPed

local function removePed()
  if testPed then DeletePed(testPed) end
  testPed = nil
end

local function run()
  say("game build %d", GetGameBuildNumber())
  for _, model in ipairs(MODELS) do
    local hash = GetHashKey(model)
    RequestModel(hash)
    local deadline = GetGameTimer() + 10000
    while not HasModelLoaded(hash) do
      if GetGameTimer() > deadline then
        break
      end
      Wait(0)
    end
    if not HasModelLoaded(hash) then
      say("%s: the model did not load", model)
      say("%s: FAIL", model)
      SetModelAsNoLongerNeeded(hash)
    else
      local at = GetEntityCoords(PlayerPedId())
      local ped = CreatePed(4, hash, at.x, at.y, at.z, 0.0, false, true)
      if ped ~= 0 then
        testPed = ped
        FreezeEntityPosition(ped, true)
        SetEntityVisible(ped, false, false)
        local result
        local ok, message = pcall(function()
          result = CheckCollections.run(apiFor(ped), function() Wait(0) end)
        end)
        removePed()
        SetModelAsNoLongerNeeded(hash)
        if not ok then
          say("error: %s", message)
          say("%s: FAIL", model)
        else
          say("%s: %d collections", model, #result.collections)
          for i, name in ipairs(result.collections) do
            say("  %d: '%s'", i - 1, name)
          end
          say("%s: %d drawables checked, %d failures", model, result.checked, result.failed)
          for _, failure in ipairs(result.failures) do
            say("  %s", failure)
          end
          if result.checked == 0 or #result.failures > 0 then
            say("%s: FAIL", model)
          else
            say("%s: PASS", model)
          end
        end
      else
        say("%s: the ped was not created", model)
        say("%s: FAIL", model)
        SetModelAsNoLongerNeeded(hash)
      end
    end
  end
end

local inProgress = false
RegisterCommand("wardlock_check_collections", function()
  if inProgress then
    say("a check is already running")
    return
  end
  inProgress = true
  CreateThread(function()
    local ok, message = pcall(run)
    inProgress = false
    if not ok then
      say("error: %s", message)
    end
  end)
end, false)

-- Stopping the resource in the middle of a check must not leave the ped behind.
AddEventHandler("onResourceStop", function(name)
  if name == GetCurrentResourceName() then removePed() end
end)
