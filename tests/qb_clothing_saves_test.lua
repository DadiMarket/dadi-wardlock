-- luacheck: ignore 1
-- Runs qb-clothing/saves.lua with a fake server.lua, which registers the same events as the one of qb-clothing 1.2.0.
-- With the folder of qb-clothing as argument, it runs with its real server.lua.
local folder = arg and arg[1]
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
local function call(_, name)
  if name == "GetCoreObject" then return function() return { Functions = { CreateCallback = function() end } } end end
  return function(_, player) return { PlayerData = { citizenid = "citizen" .. player } } end
end
exports = setmetatable({}, { __index = function(_, resource)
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
  local server = folder and function() dofile(folder .. "/server.lua") end or fakeServer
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
assert(out[1]:find("saves are not protected", 1, true) and out[1]:find("before server.lua", 1, true), out[1])
print = original
print("qb_clothing_saves: ok" .. (folder and ", with the real server.lua" or ""))
