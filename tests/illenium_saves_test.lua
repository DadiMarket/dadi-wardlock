-- luacheck: ignore 1
-- Runs illenium/saves.lua inside a fake illenium-appearance 5.7.0, with a fake database. The fake follows the
-- order of the calls of the real one: which function calls which, and where it waits for the database.
dofile("shared/clothing_list.lua")
local clock, threads, writes, charged, notices, out, dropped
local original = print
print = function(line) out[#out + 1] = line end

-- Threads like the ones of FiveM: Wait leaves the coroutine until its time.
GetGameTimer = function() return clock end
Wait = function(time) coroutine.yield(time) end
local function start(fn, ...)
  local thread = coroutine.create(fn)
  local args = table.pack(...)
  threads[#threads + 1] = { co = thread, at = clock, args = args }
end
local function run(limit)
  limit = limit or clock + 10000
  while true do
    local next
    for i, thread in ipairs(threads) do if not next or thread.at < threads[next].at then next = i end end
    if not next or threads[next].at > limit then clock = limit return end
    local thread = table.remove(threads, next)
    clock = math.max(clock, thread.at)
    local ok, time = coroutine.resume(thread.co, table.unpack(thread.args, 1, thread.args.n))
    assert(ok, time)
    if coroutine.status(thread.co) ~= "dead" then
      thread.at, thread.args = clock + time, { n = 0 }
      threads[#threads + 1] = thread
    end
  end
end

local records, onWrite
local function write(what)
  Wait(5)
  writes[#writes + 1] = what
  if onWrite then onWrite(what) end
  return #writes
end

local exported -- the exports of wardlock, or nil when it is not started
local folder -- the name that wardlock published, or nil if it has not started yet
GetConvar = function(name, default)
  assert(name == "wardlock_resource")
  return folder or default
end
exports = setmetatable({}, { __index = function(_, resource)
  assert(resource == (folder or "dadi-wardlock"), resource)
  return { canSave = function(_, save)
    if not exported then error("No such export canSave in resource dadi-wardlock") end
    return exported(save)
  end }
end })
local corrected -- what wardlock triggers when the saved clothes changed
AddEventHandler = function(name, fn)
  if name == "playerDropped" then dropped = fn else assert(name == "wardlock:clothesCorrected") corrected = fn end
end
local cache, reloads -- the outfits that illenium-appearance has in memory, and the players who load their clothes again
local saved -- the records that the script says were saved
TriggerEvent = function(name, ...)
  if name == "wardlock:recordSaved" then
    saved[#saved + 1] = table.concat({ ... }, " ")
    return
  end
  assert(name == "illenium-appearance:server:resetOutfitCache")
  source = "" -- a local event has no player
  local id = Framework.GetPlayerID(source)
  if id then cache[id] = nil end
end
TriggerClientEvent = function(name, player)
  assert(name == "illenium-appearance:client:reloadSkin")
  reloads[#reloads + 1] = player
end
GetPlayers = function() return { "1", "2" } end
json = { decode = function(value) return value ~= "broken" and value or error("broken") end }
Config = { NotifyOptions = { position = "top" } }

local IDS = { "ABC", "XYZ" }
-- `kind`: "qb" saves in playerskins; "esx", in users.
local function illenium(kind)
  clock, threads, writes, charged, notices, out, onWrite = 0, {}, {}, {}, {}, {}, nil
  records = { [7] = { citizenid = "ABC" }, [8] = { citizenid = "XYZ" } }
  cache, reloads, saved = {}, {}, {}
  lib = { notify = function(player, data) notices[#notices + 1] = { player = player, text = data.description } end }
  Database = {
    Users = { UpdateSkinForUser = function(id) return write("users " .. id) end },
    PlayerSkins = {
      UpdateActiveField = function(id) write("active " .. id) end,
      DeleteByModel = function(id) write("delete model " .. id) end,
      Add = function(id) write("add " .. id) end,
      DeleteByCitizenID = function(id) write("delete " .. id) end,
    },
    PlayerOutfits = {
      GetByID = function(id) Wait(5) return records[id] end,
      GetAllByCitizenID = function(id) return { id } end,
      Add = function(id, name) return write("outfit " .. id .. " " .. name) end,
      Update = function(id) return write("update " .. id) end,
    },
    ManagementOutfits = { Add = function(outfit) return write("job " .. outfit.Name) end },
  }
  Framework = {
    GetPlayerID = function(player) return IDS[player] end,
    HasMoney = function() return true end,
    GetAppearance = function(id, model) return id .. tostring(model) end,
    RemoveMoney = function(player, _, money) charged[#charged + 1] = player .. " " .. money return true end,
    SaveAppearance = function(appearance, id)
      if kind == "esx" then
        Database.Users.UpdateSkinForUser(id, appearance)
        return
      end
      Database.PlayerSkins.UpdateActiveField(id, 0)
      Database.PlayerSkins.DeleteByModel(id, appearance.model)
      Database.PlayerSkins.Add(id, appearance.model, appearance, 1)
    end,
  }
end

local function wardlock()
  dofile("server/saves.lua")
  exported = Wardlock.Saves.canSave
  local ped = { collections = { "", "sick" }, component = {}, prop = {} }
  for i = 1, 12 do ped.component[i] = { total = 3, textures = { { 1, 1 }, { 1 } } } end
  for i = 1, 13 do ped.prop[i] = { total = 3, textures = { { 1, 1 }, { 1 } } } end
  Wardlock.registry = { current = 1, list = function() return { peds = { mp_m_freemode_01 = ped } } end }
end
local function load(kind)
  illenium(kind)
  local before = {}
  for name in pairs(_G) do before[name] = true end
  dofile("illenium/saves.lua")
  for name in pairs(_G) do assert(before[name], "a global was added to illenium-appearance: " .. name) end
end

local function clothes(number)
  return {
    model = "mp_m_freemode_01", hair = { style = 0 }, props = { { prop_id = 0, drawable = -1 } },
    components = { { component_id = 11, drawable = number } },
  }
end

-- What the events of illenium-appearance do.
local function buy(player, appearance)
  start(function() Framework.RemoveMoney(player, "cash", 100) end)
  start(function() Framework.SaveAppearance(appearance, IDS[player]) end)
end
local answers
local function outfits(player, number)
  local look = clothes(number)
  local job = { Name = "police", Model = look.model, Components = look.components, Props = look.props }
  answers = {}
  start(function()
    answers.add = Database.PlayerOutfits.Add(IDS[player], "casual", look.model, look.components, look.props)
  end)
  start(function()
    answers.update = Database.PlayerOutfits.Update(player == 1 and 7 or 8, look.model, look.components, look.props)
  end)
  start(function()
    source = player
    answers.job = Database.ManagementOutfits.Add(job)
  end)
end
local function migrations()
  start(function()
    Database.PlayerSkins.DeleteByCitizenID("OLD")
    Database.PlayerSkins.Add("OLD", "model", "skin", 1)
  end)
  start(function() Database.PlayerSkins.Add("NEW", "model", "skin", 1) end)
  start(function() answers.users = Database.Users.UpdateSkinForUser("license", "skin") end)
end
local function everything(player, number)
  buy(player, clothes(number))
  outfits(player, number)
  migrations()
  run()
end
local function sorted(list)
  local copy = { table.unpack(list) }
  table.sort(copy)
  return table.concat(copy, "; ")
end
local function has(text) return table.concat(out, "\n"):find(text, 1, true) ~= nil end

for _, kind in ipairs({ "qb", "esx" }) do
  -- What illenium-appearance does without the script.
  illenium(kind)
  everything(1, 2)
  local normal, paid = sorted(writes), sorted(charged)
  assert(#writes >= 8 and paid == "1 100")

  -- wardlock is not started, or it has not opened: nothing is written or charged.
  for _, prepare in ipairs({ function() exported = nil end, wardlock }) do
    prepare()
    load(kind)
    everything(1, 0)
    assert(#writes == 0, sorted(writes))
    assert(#charged == 0 and #saved == 0)
    assert(not answers.add and not answers.update and not answers.job and not answers.users)
    assert(has(exported and "has not been checked" or "ensure dadi-wardlock"), table.concat(out, "\n"))
    assert(#notices == 1 and notices[1].player == 1 and notices[1].text:find("Clothes are being updated", 1, true))

    -- Opening does not need a restart of illenium-appearance, and everything is as before.
    if not exported then wardlock() end
    Wardlock.Saves.open()
    everything(1, 2)
    assert(sorted(writes) == normal and sorted(charged) == paid, sorted(writes))
    assert(answers.add and answers.update and answers.job and answers.users)
    assert(#notices == 1)
    -- wardlock knows which records were saved again. The ones of playerskins are new each time.
    assert(sorted(saved) == "player_outfits 7; " .. (kind == "esx" and "users ABC; " or "") .. "users license",
      sorted(saved))

    -- wardlock restarts: blocked again.
    wardlock()
    everything(1, 0)
    assert(sorted(writes) == normal and sorted(charged) == paid)
  end

  -- A paused pack. Player 2 has garments of it.
  local function paused(player, number)
    wardlock()
    Wardlock.Saves.open({ collections = { "sick" }, players = { "XYZ" } })
    load(kind)
    buy(player, clothes(number))
    outfits(player, number)
    run()
  end
  paused(1, 1)
  assert(#writes == (kind == "qb" and 6 or 4) and #charged == 1, sorted(writes))
  paused(1, 2) -- clothes of the pack: also not charged, although the charge comes before the clothes
  assert(#writes == 0 and #charged == 0, sorted(writes) .. sorted(charged))
  paused(2, 1)
  assert(sorted(writes) == "job police" and #charged == 0, sorted(writes)) -- the job outfit is not of the player

  -- Migrations wait for the paused packs.
  paused(1, 2)
  migrations()
  run()
  assert(#writes == 0)

  -- A charge without clothes, like a tattoo, does not wait forever.
  paused(1, 2)
  start(function() Framework.RemoveMoney(1, "cash", 50) end)
  run(clock + 1500)
  assert(#charged == 0)
  run()
  assert(sorted(charged) == "1 50")
end

-- Saves close in the middle of a save: the old record is already deleted, so the new one is still added.
wardlock()
Wardlock.Saves.open()
load("qb")
onWrite = function(what) if what:find("delete", 1, true) then Wardlock.Saves.close("changed") end end
start(function() Framework.SaveAppearance(clothes(0), "ABC") end)
run()
assert(sorted(writes) == "active ABC; add ABC; delete model ABC", sorted(writes))
start(function() Framework.SaveAppearance(clothes(0), "ABC") end)
run()
assert(#writes == 3)
Wardlock.Saves.open()
start(function()
  Database.PlayerSkins.DeleteByCitizenID("OLD")
  Database.PlayerSkins.Add("OLD", "model", "skin", 1)
end)
run()
assert(#writes == 5, sorted(writes))

-- An error of the database arrives to illenium-appearance as before, and the next save works.
Wardlock.Saves.open()
onWrite = function() error("database", 0) end
start(function()
  local ok, reason = pcall(Framework.SaveAppearance, clothes(0), "ABC")
  assert(not ok and reason == "database", reason)
  Wardlock.Saves.close("later")
  Database.PlayerSkins.Add("ABC") -- the same thread is not trusted any more
end)
run()
assert(#writes == 6)
-- What was not saved is not said as saved.
Wardlock.Saves.open()
saved = {}
start(function() assert(not pcall(Database.PlayerOutfits.Update, 7, "model", {}, {})) end)
run()
assert(#saved == 0)
Wardlock.Saves.close("later")

-- One message every 5 seconds for each player, also before the shop opens, and one line per minute in the console.
load("qb")
local lines = #out
for _ = 1, 3 do assert(Framework.HasMoney(1, "cash", 1) == true) end
assert(#notices == 1)
Framework.HasMoney(2, "cash", 1)
assert(#notices == 2)
clock = 5000
Framework.HasMoney(1, "cash", 1)
assert(#notices == 3)
source = 1
dropped()
Framework.HasMoney(1, "cash", 1)
assert(#notices == 4)
for i = 1, 3 do
  assert(Framework.RemoveMoney(1, "cash", 1) == false)
  assert(#out == lines + 1, i)
end
clock = clock + 60000
Framework.RemoveMoney(1, "cash", 1)
assert(#out == lines + 2)

-- Players who loaded their clothes before the correction wear the garments of the old numbers.
wardlock()
load("qb")
assert(Framework.GetAppearance("ABC", "m") == "ABCm" and Database.PlayerOutfits.GetAllByCitizenID("ABC")[1] == "ABC")
cache = { ABC = "old", XYZ = "not read" }
corrected()
Wardlock.Saves.open()
assert(cache.ABC == nil and cache.XYZ, "the outfits in memory are read again")
assert(#reloads == 1 and reloads[1] == 1, "only who had loaded them")
assert(Framework.GetPlayerID(1) == "ABC" and Framework.GetPlayerID(2) == "XYZ")
buy(1, clothes(0))
outfits(1, 0)
run()
assert(#writes == 0 and #charged == 0, sorted(writes))
assert(#reloads > 1 and reloads[2] == 1, "it is tried again, for example if the player was in a vehicle")
buy(2, clothes(0))
outfits(2, 0)
run()
assert(#writes == 6 and sorted(charged) == "2 100", sorted(writes))
Framework.GetAppearance("ABC") -- now the player has the right ones
buy(1, clothes(0))
outfits(1, 0)
run()
assert(#writes == 12 and #charged == 2, sorted(writes))
wardlock()
load("qb")

-- A shop that was open during the correction has a copy of the old clothes, also after they are loaded again.
wardlock()
Wardlock.Saves.open()
load("qb")
Framework.GetAppearance("ABC")
Framework.GetAppearance("XYZ")
Framework.HasMoney(1, "cash", 100)
Framework.HasMoney(2, "cash", 100)
buy(2, clothes(0)) -- opened and bought before the correction: nothing is open
run()
assert(#writes == 3 and #charged == 1)
corrected()
Framework.GetAppearance("ABC") -- the reload that the correction asked for
Framework.GetAppearance("XYZ")
start(function() Framework.RemoveMoney(1, "cash", 100) end)
start(function() Framework.SaveAppearance(clothes(0), "ABC") end)
run()
assert(#writes == 3 and #charged == 1, sorted(writes))
assert(reloads[#reloads] == 1, "the clothes are loaded again, now without the shop")
buy(2, clothes(0))
run()
assert(#writes == 6 and #charged == 2, sorted(writes))
Framework.GetAppearance("ABC")
buy(1, clothes(0))
run()
assert(#writes == 9 and #charged == 3, sorted(writes))
-- The ped menu does not charge: its save is refused too.
Framework.HasMoney(1, "cash", 100)
corrected()
Framework.GetAppearance("ABC")
start(function() Framework.SaveAppearance(clothes(0), "ABC") end)
run()
assert(#writes == 9, sorted(writes))
Framework.GetAppearance("ABC")
-- Who closed the shop without buying, and joined again, has nothing old.
Framework.HasMoney(1, "cash", 100)
Framework.GetAppearance("ABC")
corrected()
Framework.GetAppearance("ABC")
buy(1, clothes(0))
run()
assert(#writes == 12, sorted(writes))
wardlock()
load("qb")

-- Malformed clothes do not raise an error, and are not saved.
for _, bad in ipairs({ "text", 5, {}, { model = 5, components = 5, props = {} } }) do
  start(function() Framework.SaveAppearance(bad, "ABC") end)
end
start(function() Database.PlayerOutfits.Add("ABC", "x", "mp_m_freemode_01", "broken", "broken") end)
start(function() Database.PlayerOutfits.Update(99, "mp_m_freemode_01", "broken", "broken") end)
run()
assert(#writes == 0)

-- On 6.x it changes nothing.
illenium("qb")
Database.StarterOutfits = {}
local save, money = Framework.SaveAppearance, Framework.RemoveMoney
dofile("illenium/saves.lua")
assert(Framework.SaveAppearance == save and Framework.RemoveMoney == money and #out == 0)

-- A function that is missing is reported, and the others are still protected.
illenium("qb")
Database.ManagementOutfits = nil
Framework.HasMoney = nil
dofile("illenium/saves.lua")
assert(has("'Add' was not found") and has("'HasMoney' was not found"))
assert(Framework.RemoveMoney(1, "cash", 1) == false)

-- The folder of wardlock can have another name. wardlock publishes it, also after illenium-appearance loaded.
wardlock()
load("qb")
folder, exported = "my-wardlock", nil
everything(1, 0)
assert(#writes == 0 and has("ensure my-wardlock"), table.concat(out, "\n"))
wardlock()
Wardlock.Saves.open()
everything(1, 2)
assert(#writes >= 8, sorted(writes))
folder = nil

-- Outside illenium-appearance, or before its files.
Database, Framework, out = nil, nil, {}
dofile("illenium/saves.lua")
assert(has("must be the last one"))

print = original
