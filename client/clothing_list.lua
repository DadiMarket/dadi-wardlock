local List = Wardlock.ClothingList
local LOAD_LIMIT = 10000 -- milliseconds to load a model
local STEP = 200 -- garments read in one frame
local SPEED = 100000 -- bytes per second to send the list

local natives = {
  component = {
    total = GetNumberOfPedDrawableVariations,
    count = GetNumberOfPedCollectionDrawableVariations,
    textures = GetNumberOfPedCollectionTextureVariations,
  },
  prop = {
    total = GetNumberOfPedPropDrawableVariations,
    count = GetNumberOfPedCollectionPropDrawableVariations,
    textures = GetNumberOfPedCollectionPropTextureVariations,
  },
}

local ped -- the invisible ped that is being read

local function removePed()
  if ped then DeletePed(ped) end
  ped = nil
end

local function readSlots(kind, collections)
  local game, slots, sinceWait = natives[kind], {}, 0
  for slot = 0, List.slots[kind] - 1 do
    local textures = {}
    for c, name in ipairs(collections) do
      local list = {}
      for index = 0, game.count(ped, slot, name) - 1 do
        list[index + 1] = game.textures(ped, slot, name, index)
        sinceWait = sinceWait + 1
        if sinceWait >= STEP then
          sinceWait = 0
          Wait(0)
        end
      end
      textures[c] = list
    end
    slots[slot + 1] = { total = game.total(ped, slot), textures = textures }
  end
  return slots
end

local function readPed(model)
  local hash = GetHashKey(model)
  RequestModel(hash)
  local limit = GetGameTimer() + LOAD_LIMIT
  while not HasModelLoaded(hash) do
    if GetGameTimer() > limit then error(model .. " did not load") end
    Wait(0)
  end
  local at = GetEntityCoords(PlayerPedId())
  ped = CreatePed(4, hash, at.x, at.y, at.z, 0.0, false, true)
  SetModelAsNoLongerNeeded(hash)
  if ped == 0 then
    ped = nil
    error(model .. " was not created")
  end
  FreezeEntityPosition(ped, true)
  SetEntityVisible(ped, false, false)
  SetEntityCollision(ped, false, false)

  local collections = {}
  for i = 0, GetPedCollectionsCount(ped) - 1 do
    collections[i + 1] = GetPedCollectionName(ped, i)
  end
  local result = {
    collections = collections,
    component = readSlots("component", collections),
    prop = readSlots("prop", collections),
  }
  removePed()
  return result
end

local reading, wanted = false, nil
RegisterNetEvent("wardlock:client:readList", function(token)
  wanted = token -- if the server asks again while it is reading, the answer is for the last request
  if reading then return end
  reading = true
  CreateThread(function()
    local list = { build = GetGameBuildNumber(), peds = {} }
    local ok, reason = pcall(function()
      for _, model in ipairs(List.models) do list.peds[model] = readPed(model) end
    end)
    removePed()
    reading = false
    if ok then
      TriggerLatentServerEvent("wardlock:server:list", SPEED, wanted, list)
    else
      print("[wardlock] the clothing list could not be read: " .. tostring(reason))
      TriggerServerEvent("wardlock:server:listFailed", wanted)
    end
  end)
end)

-- Also runs when the resource restarts with players connected.
CreateThread(function()
  while not NetworkIsSessionStarted() do Wait(500) end
  TriggerServerEvent("wardlock:server:ready")
end)

AddEventHandler("onResourceStop", function(name)
  if name == GetCurrentResourceName() then removePed() end
end)
