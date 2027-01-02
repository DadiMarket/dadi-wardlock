-- luacheck: ignore 1
-- Runs qb-clothing/saves.lua with a fake server.lua, which registers the same events as the one of qb-clothing 1.2.0.
-- With the folder of qb-clothing as argument, it runs with its real server.lua.
local folder = arg and arg[1]
-- Before 3be6799 (2026-05-19), its server file was server/main.lua.
local function exists(path)
  local file = io.open(path)
  return file and file:close() and path
end
local SERVER = folder and (exists(folder .. "/server.lua") or folder .. "/server/main.lua")
dofile("shared/clothing_list.lua")
dofile("server/clothing_list.lua")
dofile("server/packs.lua")
dofile("server/registry.lua")
dofile("server/qb_clothing.lua")
dofile("server/saves.lua")
local Saves = Wardlock.Saves
local Json = dofile("tests/sample_json.lua")
local HASH = 1885233650

local function same(got, want, name)
  assert(got == want, ("%s: got %s, want %s"):format(name or "value", tostring(got), tostring(want)))
end

-- FiveM: the events are as in its scheduler.lua, where RegisterNetEvent calls the global AddEventHandler.
local clock, handlers, threads, writes, notices, out, reads
local started, folderName = true, nil
local original = print
print = function(line) out[#out + 1] = line end
GetGameTimer = function() return clock end
Wait = function() coroutine.yield() end
CreateThread = function(fn) threads[#threads + 1] = coroutine.create(fn) end
GetConvar = function(_, default) return folderName or default end
json = { decode = Json.decode, encode = Json.encode }
TriggerClientEvent = function(name, player, text, kind)
  if name ~= "QBCore:Notify" then return end
  same(kind, "error")
  notices[#notices + 1] = player .. " " .. text
end
-- qb-core exports each function since 9adb33b (2025-01-25). Before, they were only in its core object.
local oldCore, noPlayer, exported = false, false, {}
local function getPlayer(player)
  if noPlayer then return nil end
  return { PlayerData = { citizenid = "citizen" .. player } }
end
local function call(_, name)
  if name == "GetCoreObject" then
    return function() return { Functions = { CreateCallback = function() end, GetPlayer = getPlayer } } end
  end
  if oldCore then error("No such export " .. name .. " in resource qb-core") end
  return function(_, player) return getPlayer(player) end
end
exports = setmetatable({}, { __call = function(_, name, fn) exported[name] = fn end, __index = function(_, resource)
  if resource == "qb-core" then return setmetatable({}, { __index = call }) end
  same(resource, folderName or "dadi-wardlock")
  return { canSave = function(_, save)
    if not started then error("No such export canSave") end
    return Saves.canSave(save)
  end }
end })
local function write(sql)
  writes[#writes + 1] = sql:match("INTO ([%w_]+)") or sql:match("DELETE FROM ([%w_]+)") and "delete" or "?"
end
MySQL = {
  query = setmetatable({ await = function(sql)
    if sql:find("FROM playerskins", 1, true) then reads = reads + 1 end
    return {}
  end },
    { __call = function(_, sql, _, done) write(sql) if done then done() end end }),
  insert = function(sql, _, done) write(sql) if done then done() end end,
}

local function fakeServer()
  RegisterServerEvent("qb-clothing:saveSkin", function(model, skin)
    if model ~= nil and skin ~= nil then write("DELETE FROM playerskins") write("INSERT INTO playerskins") end
  end)
  RegisterServerEvent("qb-clothes:loadPlayerSkin", function() reads = reads + 1 end)
  RegisterServerEvent("qb-clothes:saveOutfit", function(_, model, skin)
    if model ~= nil and skin ~= nil then write("INSERT INTO player_outfits") end
  end)
end

local function start(after)
  clock, handlers, threads, writes, notices, out, reads = 100000, {}, {}, {}, {}, {}, 0
  function AddEventHandler(name, fn)
    handlers[name] = handlers[name] or {}
    table.insert(handlers[name], fn)
  end
  function RegisterNetEvent(name, fn) if fn then return AddEventHandler(name, fn) end end
  RegisterServerEvent = RegisterNetEvent
  local server = folder and function() dofile(SERVER) end or fakeServer
  if after then server() end
  dofile("qb-clothing/saves.lua")
  if not after then server() end
  for _ = 1, 2 do for _, thread in ipairs(threads) do
    if coroutine.status(thread) ~= "dead" then assert(coroutine.resume(thread)) end
  end end
end
local function trigger(name, player, ...)
  source = player
  for _, fn in ipairs(handlers[name] or {}) do fn(...) end
  source = nil
end
local function skin(torso, hat)
  return { torso2 = { item = torso, texture = 0 }, hat = { item = hat or 0, texture = 0 }, face = { item = 999 } }
end
-- Saves the current clothes and an outfit. Returns what was written.
local function save(player, clothes, model)
  writes = {}
  trigger("qb-clothing:saveSkin", player, model or HASH, type(clothes) == "table" and Json.encode(clothes) or clothes)
  trigger("qb-clothes:saveOutfit", player, "name", model or HASH, clothes)
  return table.concat(writes, " ")
end
local ALL = "delete playerskins player_outfits"

-- Blocked: nothing is written, and the player sees why, once.
start()
same(out[1], "[wardlock] saves of qb-clothing are blocked until wardlock allows them")
same(exported.wardlockProtects(), true, "wardlock can know it")
same(save(1, skin(1)), "")
same(#notices, 1)
assert(notices[1]:find("1 Clothes are being updated", 1, true))
same(#out, 2)
assert(out[2]:find("did not save: the clothing has not been checked", 1, true), out[2])
clock = clock + 5000
save(1, skin(1))
same(#notices, 2)
same(#out, 2, "the console does not repeat it")

-- Open: everything is saved as before, once.
Saves.open()
same(save(1, skin(1)), ALL)
-- wardlock stopped, or its folder has another name.
started = false
same(save(1, skin(1)), "")
started, folderName = true, "other"
same(save(1, skin(1)), ALL)
folderName = nil

-- An older qb-core, without the export. The server.lua of qb-clothing needs it too, but server/main.lua does not.
if not folder or SERVER:find("main.lua", 1, true) then
  oldCore = true
  same(save(1, skin(1)), ALL, "with the core object")
  oldCore = false
end
-- qb-core does not know the player: nothing is saved, and the console does not blame wardlock.
if not folder then
  noPlayer, out, clock = true, {}, clock + 60000
  same(save(1, skin(1)), "", "without a player")
  assert(out[1]:find("did not save: qb-core does not say who the player is", 1, true), out[1])
  noPlayer = false
end

-- After a correction, who had loaded the clothes cannot save until they are loaded again.
trigger("qb-clothes:loadPlayerSkin", 1)
same(reads, 1)
same(save(1, skin(1)), ALL)
Saves.close()
notices = {}
trigger("wardlock:clothesCorrected", "")
Saves.open()
same(#notices, 1)
assert(notices[1]:find("/refreshskin", 1, true))
same(save(1, skin(1)), "", "with the clothes of before")
same(save(2, skin(1)), ALL, "a player who loaded nothing, as a new character")
trigger("qb-clothes:loadPlayerSkin", 1)
same(reads, 2)
same(save(1, skin(1)), "", "the client has not put them on yet")
clock = clock + 5000
same(save(1, skin(1)), ALL)
-- A correction while they load: they can be the old ones.
trigger("wardlock:clothesCorrected", "")
trigger("qb-clothes:loadPlayerSkin", 1)
trigger("wardlock:clothesCorrected", "")
clock = clock + 5000
same(save(1, skin(1)), "")
trigger("playerDropped", 1)
same(save(1, skin(1)), ALL, "another player with the same number")

-- A paused pack: numbers 3 and 4 of each slot.
local list = dofile("tests/sample_list.lua")()
for _, ped in pairs(list.peds) do
  ped.collections = { "", "sick" }
  for kind, slots in pairs(Wardlock.ClothingList.slots) do
    for i = 1, slots do ped[kind][i] = { total = 5, textures = { { 1, 1, 1 }, { 1, 1 } } } end
  end
end
Wardlock.registry = Wardlock.Registry.load(dofile("tests/fake_database.lua")())
assert(Wardlock.registry:register(assert(Wardlock.ClothingList.check(list))))
Saves.open({ collections = { "sick" }, players = { "citizen2" } })
same(save(1, skin(2, 2)), ALL)
same(save(1, skin(2, 0)), ALL, "without a hat")
same(save(1, skin(2, -1)), ALL)
same(save(1, skin(3)), "")
same(save(1, skin(2, 4)), "")
same(save(1, skin(2), -1667301416), ALL, "the other ped, with sign")
same(save(1, skin(3), -1667301416), "")
same(save(1, skin(3), 12345), ALL, "another ped")
same(save(2, skin(2)), "", "a player with clothes of the pack")
same(save(1, skin(9)), "", "a number that is not in the list")
same(save(1, skin("x")), "")
same(save(1, "broken"), "")
Saves.open()
same(save(1, skin(3)), ALL)

-- In the wrong place, it says that it protects nothing.
start(true)
assert(out[1]:find("saves are not protected", 1, true) and out[1]:find("before the server file", 1, true), out[1])
same(exported.wardlockProtects(), false)
print = original
print("qb_clothing_saves: ok" .. (folder and ", with the real " .. SERVER:match("server.*$") or ""))
