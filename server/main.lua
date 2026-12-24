local errors = Wardlock.checkConfig(Config)
for i = 1, #errors do
  print(("[wardlock] %s"):format(errors[i]))
end
if #errors == 0 then
  print("[wardlock] started")
end
if #errors > 0 then return end

local COMMAND = "wardlock_list"

local function isAdmin(player)
  local allowed = IsPlayerAceAllowed(player, "command." .. COMMAND)
  return allowed == true or allowed == 1
end

local requests = Wardlock.ListRequests.new({
  ask = function(player, id) TriggerClientEvent("wardlock:client:readList", player, id) end,
  isAdmin = isAdmin,
  identity = function(player) return GetPlayerIdentifierByType(player, "license") end,
  now = os.time,
  -- The last list is only kept until the resource stops. The registry will keep the lists (#19).
  previous = function() return Wardlock.currentList and Wardlock.currentList.text end,
  accept = function(list, text, changed)
    Wardlock.currentList = { list = list, text = text }
    local garments = 0
    for _, ped in pairs(list.peds) do
      for kind in pairs(Wardlock.ClothingList.slots) do
        for _, slot in ipairs(ped[kind]) do garments = garments + slot.total end
      end
    end
    print(("[wardlock] clothing list ready: %d garments, game build %d, %s"):format(
      garments, list.build, changed and "new or with changes" or "without changes"))
  end,
  log = function(message) print("[wardlock] " .. message) end,
})

RegisterNetEvent("wardlock:server:ready", function() requests:ready(source) end)
RegisterNetEvent("wardlock:server:list", function(id, list) requests:received(source, id, list) end)
RegisterNetEvent("wardlock:server:listFailed", function(id) requests:failed(source, id) end)
AddEventHandler("playerDropped", function() requests:dropped(source) end)

CreateThread(function()
  while true do
    Wait(5000)
    requests:tick()
  end
end)

-- Restricted: a player needs the permission `command.wardlock_list`. Administrators are asked first.
RegisterCommand(COMMAND, function(source)
  print("[wardlock] reading the clothing list again")
  local players, others = { source }, {}
  for _, id in ipairs(GetPlayers()) do
    local player = tonumber(id)
    local group = isAdmin(player) and players or others
    if player ~= source then group[#group + 1] = player end
  end
  table.move(others, 1, #others, #players + 1, players)
  if requests:restart(players) == 0 then print("[wardlock] it will start when a player has loaded") end
end, true)
