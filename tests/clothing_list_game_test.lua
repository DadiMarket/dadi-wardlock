-- luacheck: ignore 1
-- Runs the client and the server together with a fake game: the list goes from the natives to the server.
local COUNT = { [""] = 3, my_pack = 2 }
local HASH = { mp_m_freemode_01 = 11, mp_f_freemode_01 = 22 }
local side, handlers, out, live, clock, loads = nil, {}, {}, 0, 0, true
local players, admins, command, waits, readWaits = { "1", "2" }, {}, nil, 0, 0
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
local convars = {}
SetConvarReplicated = function(name, value) convars[name] = value end
-- The client runs its thread at once. The one of the server is run later, until the wait of its loop.
local server
-- Other threads of the server, such as the one that builds the ranges, run at once.
local permissions -- the loop that looks at who can use the commands
CreateThread = function(fn)
  if side == "client" then return fn() end
  if not server then server = coroutine.wrap(fn) return end
  local thread = coroutine.create(fn)
  assert(coroutine.resume(thread))
  if coroutine.status(thread) ~= "dead" then permissions = thread end
end
local corrected = 0
-- wardlock tells the script inside illenium-appearance that the presets can be converted.
local presetsReady = { client = 0, server = 0 }
TriggerEvent = function(name)
  if name == "wardlock:clothesCorrected" then corrected = corrected + 1 return end
  assert(name == "wardlock:presetsReady", name)
  local where = handlers["wardlock:client:ranges"] and source == 65535 and "client" or "server"
  presetsReady[where] = presetsReady[where] + 1
end
local exported = { client = {}, server = {} }
exports = function(name, fn) exported[side][name] = fn end
Wait = function(time)
  if time == 5000 or time == 30000 then return coroutine.yield() end
  clock, waits = clock + math.max(time, 100), waits + 1
end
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
GetEntityModel = function() return HASH.mp_f_freemode_01 end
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
TriggerLatentServerEvent = function(name, speed, ...) assert(speed > 0) readWaits = waits fire(name, me, ...) end

-- Server
TriggerClientEvent = function(name, player, ...) me = player fire(name, 65535, ...) end
local rangesSent, got = 0, {}
TriggerLatentClientEvent = function(name, player, speed, ...)
  assert(player ~= -1, "the ranges are only sent to the clients that are ready")
  assert(speed > 0)
  rangesSent, got[player] = rangesSent + 1, (got[player] or 0) + 1
  fire(name, 65535, ...)
end
IsPlayerAceAllowed = function(player, ace)
  assert(ace == "command.wardlock")
  return admins[tonumber(player)] and 1 or 0
end
GetPlayerIdentifierByType = function(player, kind) assert(kind == "license") return "license:" .. player end
GetPlayers = function() return players end
-- The files of illenium-appearance, which wardlock only reads, and the files it saves.
local clothing, saved = { ["shared/blacklist.lua"] = "Config.Blacklist = {}" }, {}
LoadResourceFile = function(resource, file)
  assert(resource == "illenium-appearance", resource)
  return clothing[file]
end
SaveResourceFile = function(resource, file, text, length)
  assert(resource == "dadi-wardlock" and length == -1)
  saved[file] = text
  return true
end
RegisterCommand = function(name, fn, restricted)
  assert(name == "wardlock" and restricted == true, "the command must be restricted")
  command = function(player) fn(player, { "list" }) end
end

dofile("config.lua")
Wardlock = { Database = dofile("tests/fake_database.lua")() }
side = "server"
-- Its own test covers the correction. Here it only matters when it runs.
local corrections, automatic = 0, nil
Wardlock.Backup = { setup = function(db) assert(db == Wardlock.Database) end }
Wardlock.Correction = { setup = Wardlock.Backup.setup }
Wardlock.Automatic = { new = function(deps)
  automatic = deps
  return { run = function()
    assert(not deps.saves.canSave({}), "saves are closed before a changed list is stored")
    corrections = corrections + 1
  end }
end }
json = {}
for _, file in ipairs({ "shared/config.lua", "shared/clothing_list.lua", "shared/preset.lua", "shared/ranges.lua",
  "server/clothing_list.lua", "server/config_report.lua", "server/converter.lua", "server/list_requests.lua",
  "server/packs.lua", "server/qb_clothing.lua", "server/registry.lua", "server/saves.lua", "server/commands.lua",
  "server/main.lua" }) do dofile(file) end
side = "client"
local asked = 0
local trigger = TriggerClientEvent
TriggerClientEvent = function(name, ...)
  if name == "wardlock:client:readList" then asked = asked + 1 end
  trigger(name, ...)
end
dofile("client/clothing_list.lua")
dofile("client/presets.lua")
local replies = 0
handlers["wardlock:client:reply"] = function() replies = replies + 1 end
-- The suggestions of the chat: the names that each player has now.
local suggestions, sentTo = {}, 0
handlers["wardlock:client:commands"] = function(list)
  sentTo, suggestions[me] = sentTo + 1, {}
  for i, item in ipairs(list) do suggestions[me][i] = item.name end
end
-- Player 1 is ready before the database has been read: nobody is asked yet.
command(0)
assert(asked == 0 and Wardlock.registry == nil and out[#out]:find("registry is not ready", 1, true), out[#out])
server() -- player 1 reads the list and sends it
assert(asked == 1)

assert(exported.server.canSave({}) == false, "saves start blocked")
assert(live == 0, "the ped must be deleted")
assert(Wardlock.registry.current == 0, "one client that is not an administrator is not enough")

-- Presets of other resources: nothing is converted until the list of this start is accepted.
local preset = {
  components = { { component_id = 0, drawable = 4, texture = 1 } },
  outfitData = { torso2 = { item = 3, texture = 0 } },
}
local function convertPreset(where, options)
  return exported[where].convertPreset(preset, options)
end
local _, problems = convertPreset("server", { model = "mp_f_freemode_01" })
assert(#problems == 1 and problems[1].status == "not ready")
_, problems = convertPreset("client")
assert(#problems == 1 and problems[1].status == "not ready")
players = { "1", "2", "4" } -- player 4 is connected, but its client is still loading
me = 2
TriggerServerEvent("wardlock:server:ready")
assert(Wardlock.registry.current == 1, table.concat(out, "\n"))
local slot = Wardlock.registry:list(1).peds.mp_f_freemode_01.component[1]
assert(slot.total == 5)
assert(table.concat(slot.textures[1], " ") == "1 2 3" and table.concat(slot.textures[2], " ") == "7 7")
assert(out[#out] == "[wardlock] clothing list 1 ready: 20 garments, 20 new, game build 3407", out[#out])
assert(corrections == 1, "each accepted list starts the correction")
assert(select(2, exported.server.canSave({})):find("the clothing changed", 1, true))
assert(automatic.registry == Wardlock.registry and automatic.json == json and automatic.wait == Wait)
-- The version comes from the files of the clothing resource.
assert(automatic.version() == nil and select(2, automatic.version()):find("Config.ClothingResource", 1, true))
clothing["server/database/playeroutfits.lua"] = ""
assert(automatic.version() == 5)
clothing["server/database/starteroutfits.lua"] = ""
assert(automatic.version() == 6)
automatic.corrected()
assert(corrected == 1)
-- illenium/saves.lua says that a record was saved again. An error of the database does not stop anything.
local forgotten
Wardlock.Correction.saved = function(db, name, record) forgotten = { db, name, record } end
handlers["server:wardlock:recordSaved"]("player_outfits", 7)
assert(forgotten[1] == Wardlock.Database and forgotten[2] == "player_outfits" and forgotten[3] == 7)
assert(not handlers["wardlock:recordSaved"], "a client must not be able to send it")
Wardlock.Correction.saved = function() error("no connection", 0) end
handlers["server:wardlock:recordSaved"]("users", "a")
assert(out[#out]:find("users a was saved, but its old garments were not forgotten: no connection", 1, true), out[#out])
-- The configuration report is saved, and it is not printed when there is nothing to fix.
assert(saved["reports/config.txt"]:find("Nothing to fix.", 1, true), saved["reports/config.txt"])

-- Now both sides convert, the client from the ranges it received. Slot 11 has no garments.
assert(rangesSent == 2 and got[1] == 1 and got[2] == 1 and not got[4], "the clients that are ready get them once")
assert(presetsReady.server == 1 and presetsReady.client == 2, "both sides say that the presets are ready")
-- A client that asks again and again gets them only once.
me = 2
TriggerServerEvent("wardlock:server:ready")
TriggerServerEvent("wardlock:server:ready")
assert(rangesSent == 2, "player 2 already has the ranges")
-- The one that was loading gets them when it is ready.
me = 4
TriggerServerEvent("wardlock:server:ready")
assert(rangesSent == 3 and got[4] == 1, "player 4 gets the ranges when it is ready")
me = 2
for _, where in ipairs({ "server", "client" }) do
  local converted
  converted, problems = convertPreset(where, { model = "mp_f_freemode_01" })
  assert(converted.components[1].drawable == 4 and converted.components[1].texture == 1, where)
  assert(#problems == 1 and problems[1].key == "outfitData.torso2" and problems[1].status == "not in list", where)
  assert(preset.components[1].drawable == 4, "the preset is not modified")
end
_, problems = convertPreset("server", {})
assert(problems[1].status == "unknown model", "the server needs the model")
_, problems = convertPreset("client", { list = 9 })
assert(problems[1].status == "unknown list")

-- From another resource. FiveM packs what crosses an export: a function becomes a table with a reference and a
-- metatable whose __gc deletes it, and on the way back a reference becomes a function again.
local references, added, deleted = {}, 0, 0
local reference = { __gc = function(self) deleted = deleted + 1 references[self.__cfx_functionReference] = nil end }
local function pack(value, back)
  if type(value) == "function" then
    added = added + 1
    references[added] = value
    return setmetatable({ __cfx_functionReference = added }, reference)
  end
  if type(value) ~= "table" then return value end
  if back and value.__cfx_functionReference then
    local fn = references[value.__cfx_functionReference]
    return function(...) return fn(...) end
  end
  local copy = {}
  for k, v in pairs(value) do copy[k] = pack(v, back) end
  return copy
end
local function fromResource(where, value, options)
  local converted, list = exported[where].convertPreset(pack(value), pack(options))
  return pack(converted, true), pack(list, true)
end
for _, where in ipairs({ "server", "client" }) do
  local applied = 0
  local job = { onApply = function() applied = applied + 1 end, components = { { component_id = 0, drawable = 2 } } }
  local converted, list = fromResource(where, job, { model = "mp_f_freemode_01" })
  assert(#list == 0 and converted.components[1].drawable == 2, where)
  collectgarbage()
  collectgarbage()
  assert(deleted <= added, "a reference is never deleted twice")
  converted.onApply()
  assert(applied == 1, "the function of the preset still works: " .. where)
end

-- From the console: administrators first, and a list without changes.
players, admins = { "1", "2", "3" }, { [3] = true }
command(0) -- player 3 has not loaded yet
assert(me == 1)
me = 3
TriggerServerEvent("wardlock:server:ready")
command(0)
assert(me == 3 and out[#out]:find("list 1 ready: 20 garments, 0 new", 1, true), out[#out])
-- From a player: that one first.
admins[2] = true
command(2)
assert(me == 2 and replies == 1, "who writes the command gets the answer")

-- Only who has the permission gets the suggestions, also if it changes while playing.
assert(#suggestions[3] == 11 and suggestions[3][8] == "wardlock list" and not suggestions[1] and not suggestions[4])
assert(not suggestions[2], "player 2 got the permission after joining")
assert(coroutine.resume(permissions))
assert(#suggestions[2] == 11)
local before = sentTo
assert(coroutine.resume(permissions))
assert(sentTo == before, "nothing is sent again without changes")
fire("chat:init", 2)
fire("chat:init", 1)
fire("chat:init", 9)
assert(sentTo == before + 1 and not suggestions[1], "a chat that starts gets them again")
admins[2] = nil
assert(coroutine.resume(permissions))
assert(#suggestions[2] == 0)
admins[2] = true

-- If the list cannot be saved, it says how to try again.
COUNT.my_pack, Wardlock.Database.broken = 3, true
command(0)
assert(Wardlock.registry.current == 1 and out[#out]:find("could not be saved", 1, true), out[#out])
Wardlock.Database.broken = nil
-- Hair has no garments in this fake game, so the number is not in the list. The whitelist fails when it runs.
clothing["shared/blacklist.lua"] = "Config.Blacklist = { female = { hair = { { drawables = { 7 } } } } }"
clothing["shared/whitelist.lua"] = "Config.Whitelist = vector3(1, 2, 3)"
command(0)
assert(out[#out - 2] == "[wardlock] clothing list 2 ready: 24 garments, 0 new, game build 3407", out[#out - 2])
assert(out[#out - 1]:find("[wardlock] clothing packs:\nmp_m_freemode_01 my_pack: PAUSED since list 2", 1, true),
  out[#out - 1])
_, problems = convertPreset("server", { model = "mp_f_freemode_01" })
assert(problems[1].status == "paused", "a preset with garments of a paused pack")
local report = "wardlock: numbers in the clothing configuration, compared with clothing list 2\n"
  .. "shared/whitelist.lua: could not be read: shared/whitelist.lua:1: attempt to call a nil value (global 'vector3')\n"
  .. "shared/blacklist.lua (numbers of list 1)\n"
  .. "  Blacklist mp_f_freemode_01 hair: 7 not in list\n"
  .. "0 numbers did not move\n"
assert(saved["reports/config.txt"] == report, saved["reports/config.txt"])
assert(out[#out] == "[wardlock] illenium-appearance: " .. report, out[#out])
clothing["shared/whitelist.lua"] = nil
COUNT.my_pack = 2
command(0)
assert(Wardlock.registry.current == 3 and out[#out - 2]:find("0 new", 1, true), out[#out - 2])
assert(out[#out - 1]:find("my_pack: it is as it was before", 1, true), out[#out - 1])
assert(out[#out]:find("compared with clothing list 3", 1, true), "a changed list checks the files again")

-- A model that does not load ends with an error, without peds left behind, and the next player is asked.
loads = false
command(0)
assert(live == 0 and table.concat(out, "\n"):find("mp_m_freemode_01 did not load", 1, true))
assert(Wardlock.registry.current == 3)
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
admins[1] = true
command(0)
assert(readWaits >= 20, readWaits)
assert(waits > readWaits, "the server must also use several frames")
-- If the database cannot be read, nobody is asked and it says why.
side, Wardlock.Database.broken, server = "server", true, nil
dofile("server/main.lua")
assert(convars.wardlock_resource == "dadi-wardlock", "the scripts inside illenium-appearance need the folder name")
server()
assert(out[#out]:find("the database could not be read", 1, true), out[#out])
asked = 0
fire("wardlock:server:ready", 1)
command(0)
assert(asked == 0)

-- The functions of oxmysql.
local function await(answer) return { await = function(...) return answer, ... end } end
MySQL = { query = await("rows"), update = await(3), transaction = await(true) }
dofile("server/database.lua")
local db, answer, sql, values = Wardlock.Database
answer, sql, values = db.query("a", 1)
assert(answer == "rows" and sql == "a" and values == 1)
answer, sql, values = db.update("b", 2)
assert(answer == 3 and sql == "b" and values == 2)
answer, sql = db.transaction("c")
assert(answer == true and sql == "c")
-- A renamed folder also answers the exports of the default name. FiveM does not do it with `provide`.
local ALIASES = { "server:__cfx_export_dadi-wardlock_canSave", "server:__cfx_export_dadi-wardlock_convertPreset",
  "client:__cfx_export_dadi-wardlock_convertPreset" }
for _, name in ipairs(ALIASES) do assert(not handlers[name], "with the default name, exports() is enough") end
GetCurrentResourceName = function() return "my-wardlock" end
side = "server"
dofile("server/main.lua")
side = "client"
dofile("client/presets.lua")
for _, name in ipairs(ALIASES) do
  local from, export = name:match("^(%a+):.+_(%a+)$")
  local given
  handlers[name](function(fn) given = fn end)
  assert(given and given == exported[from][export], name)
end

print = original
