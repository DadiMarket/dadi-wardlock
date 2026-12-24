-- luacheck: ignore 1
-- Runs the client and the server together with a fake game: the list goes from the natives to the server.
local COUNT = { [""] = 3, my_pack = 2 }
local HASH = { mp_m_freemode_01 = 11, mp_f_freemode_01 = 22 }
local side, handlers, out, live, clock, loads = nil, {}, {}, 0, 0, true
local players, admins, command, waits = { "1", "2" }, {}, nil, 0
local original = print
print = function(line) out[#out + 1] = line end
source = 0

local function fire(name, player, ...)
  source = player
  assert(handlers[name], name)(...)
end
RegisterNetEvent = function(name, fn) handlers[name] = fn end
AddEventHandler = function(name, fn) handlers[side .. ":" .. name] = fn end
GetCurrentResourceName = function() return "dadi-wardlock" end
-- The client starts its thread once. The server one never ends, so it is not run.
CreateThread = function(fn) if side == "client" then fn() end end
Wait = function(time) clock, waits = clock + math.max(time, 100), waits + 1 end
GetGameTimer = function() return clock end

-- Client
local me, solid = 1, 0
local function count(ped, slot, name)
  assert(live == 1 and solid == 0 and ped > 0)
  return slot == 0 and COUNT[name] or 0
end
local function total(ped, slot) return count(ped, slot, "") + count(ped, slot, "my_pack") end
local function textures(_, _, name, index) return name == "" and index + 1 or 7 end
GetNumberOfPedDrawableVariations, GetNumberOfPedPropDrawableVariations = total, total
GetNumberOfPedCollectionDrawableVariations, GetNumberOfPedCollectionPropDrawableVariations = count, count
GetNumberOfPedCollectionTextureVariations, GetNumberOfPedCollectionPropTextureVariations = textures, textures
GetPedCollectionsCount = function() return 2 end
GetPedCollectionName = function(_, i) return ({ [0] = "", "my_pack" })[i] end
GetGameBuildNumber = function() return 3407 end
GetHashKey = function(model) return assert(HASH[model]) end
RequestModel, SetModelAsNoLongerNeeded = function() end, function() end
HasModelLoaded = function() return loads end
PlayerPedId = function() return 1 end
GetEntityCoords = function() return { x = 1.0, y = 2.0, z = 3.0 } end
CreatePed = function(_, hash, _, _, _, _, network)
  assert(network == false)
  live, solid = live + 1, solid + 1
  return hash
end
FreezeEntityPosition, SetEntityVisible = function() end, function() end
SetEntityCollision = function(ped, on, physics)
  assert(ped > 0 and on == false and physics == false)
  solid = solid - 1
end
DeletePed = function() live = live - 1 end
NetworkIsSessionStarted = function() return true end
TriggerServerEvent = function(name, ...) fire(name, me, ...) end
TriggerLatentServerEvent = function(name, speed, ...) assert(speed > 0) fire(name, me, ...) end

-- Server
TriggerClientEvent = function(name, player, ...) me = player fire(name, 65535, ...) end
IsPlayerAceAllowed = function(player, ace) assert(ace == "command.wardlock_list") return admins[player] and 1 or 0 end
GetPlayerIdentifierByType = function(player, kind) assert(kind == "license") return "license:" .. player end
GetPlayers = function() return players end
RegisterCommand = function(name, fn, restricted)
  assert(name == "wardlock_list" and restricted == true, "the command must be restricted")
  command = fn
end

dofile("config.lua")
side = "server"
for _, file in ipairs({ "shared/config.lua", "shared/clothing_list.lua", "server/clothing_list.lua",
  "server/list_requests.lua", "server/main.lua" }) do dofile(file) end
side = "client"
dofile("client/clothing_list.lua") -- player 1 is ready, reads the list and sends it

assert(live == 0, "the ped must be deleted")
assert(Wardlock.currentList == nil, "one client that is not an administrator is not enough")
me = 2
TriggerServerEvent("wardlock:server:ready")
local current = assert(Wardlock.currentList, table.concat(out, "\n"))
local slot = current.list.peds.mp_f_freemode_01.component[1]
assert(slot.total == 5)
assert(table.concat(slot.textures[1], " ") == "1 2 3" and table.concat(slot.textures[2], " ") == "7 7")
assert(out[#out] == "[wardlock] clothing list ready: 20 garments, game build 3407, new or with changes", out[#out])

-- From the console: administrators first, and a list without changes.
players, admins = { "1", "2", "3" }, { [3] = true }
command(0) -- player 3 has not loaded yet
assert(me == 1)
me = 3
TriggerServerEvent("wardlock:server:ready")
command(0)
assert(me == 3 and out[#out]:find("without changes", 1, true), out[#out])
-- From a player: that one first.
admins[2] = true
command(2)
assert(me == 2)

-- A model that does not load ends with an error, without peds left behind, and the next player is asked.
loads = false
command(0)
assert(live == 0 and table.concat(out, "\n"):find("mp_m_freemode_01 did not load", 1, true))
assert(Wardlock.currentList.text == current.text)
loads = true

-- Stopping the resource in the middle deletes the ped; stopping another one does not.
GetPedCollectionsCount = function()
  handlers["client:onResourceStop"]("other")
  assert(live == 1)
  handlers["client:onResourceStop"]("dadi-wardlock")
  assert(live == 0)
  error("stopped")
end
players = { "1" }
command(0)
assert(live == 0)

-- Many garments are read in several frames.
GetPedCollectionsCount, COUNT[""], waits = function() return 2 end, 1000, 0
command(0)
assert(waits >= 20, waits)
print = original
