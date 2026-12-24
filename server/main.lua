exports("canSave", Wardlock.Saves.canSave)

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

local registry -- nil until the database has been read
local requests = Wardlock.ListRequests.new({
  ask = function(player, id) TriggerClientEvent("wardlock:client:readList", player, id) end,
  isAdmin = isAdmin,
  identity = function(player) return GetPlayerIdentifierByType(player, "license") end,
  now = os.time,
  previous = function() return registry:text() end,
  accept = function(list)
    local number, added = registry:register(list)
    if not number then
      print(("[wardlock] %s. Run `%s` to try again"):format(added, COMMAND))
      return
    end
    local garments = 0
    for _, ped in pairs(list.peds) do
      for kind in pairs(Wardlock.ClothingList.slots) do
        for _, slot in ipairs(ped[kind]) do garments = garments + slot.total end
      end
    end
    print(("[wardlock] clothing list %d ready: %d garments, %d new, game build %d"):format(
      number, garments, added, list.build))
  end,
  log = function(message) print("[wardlock] " .. message) end,
})

requests.done = true -- nobody is asked until the registry is ready

RegisterNetEvent("wardlock:server:ready", function() requests:ready(source) end)
RegisterNetEvent("wardlock:server:list", function(id, list) requests:received(source, id, list) end)
RegisterNetEvent("wardlock:server:listFailed", function(id) requests:failed(source, id) end)
AddEventHandler("playerDropped", function() requests:dropped(source) end)

-- Asks the clients that are ready: the first ones of the list, then the other administrators, then the rest.
local function askPlayers(first)
  local players, others = first, {}
  for _, id in ipairs(GetPlayers()) do
    local player = tonumber(id)
    local group = isAdmin(player) and players or others
    if player ~= first[1] then group[#group + 1] = player end
  end
  table.move(others, 1, #others, #players + 1, players)
  return requests:restart(players)
end

CreateThread(function()
  local ok, result = pcall(Wardlock.Registry.load, Wardlock.Database)
  if not ok then
    print("[wardlock] stopped: the garment registry could not be read: " .. tostring(result))
    return
  end
  registry = result
  Wardlock.registry = registry
  askPlayers({})
  while true do
    Wait(5000)
    requests:tick()
  end
end)

-- Restricted: a player needs the permission `command.wardlock_list`. Administrators are asked first.
RegisterCommand(COMMAND, function(source)
  if not registry then
    print("[wardlock] the garment registry is not ready")
    return
  end
  print("[wardlock] reading the clothing list again")
  if askPlayers({ source }) == 0 then print("[wardlock] it will start when a player has loaded") end
end, true)
