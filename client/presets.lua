-- The export for job resources on the client. It answers from the ranges that the server sends, at once.
-- See "Exports for other resources" in docs/presets.md.
local ranges -- nil until the server sends the ranges of the list of this start

RegisterNetEvent("wardlock:client:ranges", function(received)
  if type(received) ~= "table" then return end
  ranges = received
  TriggerEvent("wardlock:presetsReady") -- for illenium/outfits.lua
end)

-- The model of the player's ped, if it is one of the freemode peds.
local function playerModel()
  local model = GetEntityModel(PlayerPedId())
  for _, name in ipairs(Wardlock.ClothingList.models) do
    if model == GetHashKey(name) then return name end
  end
end

local source = {
  hasList = function(number) return ranges ~= nil and ranges[number] ~= nil end,
  convert = function(...) return Wardlock.Ranges.lookup(ranges, ...) end,
}

local function convertPreset(preset, options)
  options = type(options) == "table" and options or {}
  local model = options.model or playerModel()
  source.ready = ranges ~= nil
  return Wardlock.Preset.convert(preset, { model = model, list = options.list }, source)
end

exports("convertPreset", convertPreset)
-- `provide` does not alias exports, so a renamed folder also answers the one of the default name.
if GetCurrentResourceName() ~= "dadi-wardlock" then
  AddEventHandler("__cfx_export_dadi-wardlock_convertPreset", function(set) set(convertPreset) end)
end
