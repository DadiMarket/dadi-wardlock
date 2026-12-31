-- Runs illenium/saves.lua and illenium/outfits.lua inside the real code of illenium-appearance.
-- Usage: lua5.4 tests/illenium/real.lua <folder of illenium-appearance> <version>. See scripts/test-illenium.sh.
local Game = require("tests.illenium.game")
local Json = require("tests.sample_json")

local folder, version = arg[1], arg[2]
assert(folder and version, "usage: real.lua <folder> <version>")
local major = assert(math.tointeger(tonumber(version:match("^(%d+)%."))), "bad version: " .. version)
assert(major == 5 or major == 6, "no scenarios for version " .. version)

local MODEL = "mp_m_freemode_01"
local EVENT = "illenium-appearance:server:"
local BLOCKED = "Clothes are being updated"
local RELOAD = "illenium-appearance:client:reloadSkin"
local BLOCKING = { { "saves closed", "closed" }, { "wardlock not started", "stopped" } }

local lists = Game.manifest(folder)

local function equal(actual, expected, what)
  local a, b = Json.encode(actual), Json.encode(expected)
  if a ~= b then error(("%s: expected %s, got %s"):format(what, b, a), 2) end
end

local function functions(env)
  local result = {}
  local function add(prefix, owner)
    for name, value in pairs(owner) do
      if type(value) == "function" then result[prefix .. name] = value end
      if type(value) == "table" and prefix == "Database." then add(prefix .. name .. ".", value) end
    end
  end
  add("Framework.", rawget(env, "Framework") or {})
  add("Database.", rawget(env, "Database") or {})
  return result
end

-- Runs one of our scripts, and checks that it adds no global. Returns the functions of illenium-appearance before it.
local function ours(world, path)
  local env, before = world.env, {}
  for name in pairs(env) do before[name] = true end
  local original = functions(env)
  Game.load(path, env)()
  for name in pairs(env) do assert(before[name], path .. " added a global: " .. tostring(name)) end
  for _, line in ipairs(world.printed) do
    assert(not line:find("was not found in illenium-appearance", 1, true), line)
  end
  return original
end

-- Loads the resource. `options`: `ours` adds our scripts, `state` of wardlock, `config` changes the real Config
-- before our scripts see it, and `side` "client" loads the shared scripts and the reader of job outfits.
local function load(framework, options)
  local world = Game.world(framework, options.side)
  local env = world.env
  world.wardlock.set(options.state or "open")
  local function real(file)
    if file:sub(1, 1) == "@" then return end
    Game.load(folder .. "/" .. file, env)()
    if file == "shared/config.lua" and options.config then options.config(env.Config) end
  end
  for _, file in ipairs(lists.shared_scripts) do real(file) end
  world.outfits = env.Config.Outfits
  if options.ours then ours(world, "illenium/outfits.lua") end
  if options.side == "client" then
    real("client/common.lua")
  else
    for _, file in ipairs(lists.server_scripts) do real(file) end
    if options.ours then
      local original = ours(world, "illenium/saves.lua")
      if major == 6 then
        assert(original["Framework.SaveAppearance"] and original["Database.PlayerOutfits.Add"], "nothing to compare")
        local after = functions(env)
        for name, value in pairs(original) do assert(after[name] == value, "saves.lua replaced " .. name) end
        for name in pairs(after) do assert(original[name], "saves.lua added " .. name) end
      end
    end
  end
  return world
end

local function look(number)
  local components, props = {}, {}
  for slot = 0, 11 do components[#components + 1] = { component_id = slot, drawable = 0, texture = 0 } end
  components[12].drawable = number
  for i, slot in ipairs({ 0, 1, 2, 6, 7 }) do props[i] = { prop_id = slot, drawable = -1, texture = -1 } end
  return {
    model = MODEL, components = components, props = props, tattoos = {},
    hair = { style = 0, color = 0, highlight = 0, texture = 0 },
  }
end

-- The records that the fake database has.
local function seed(world, number)
  local clothes = look(number)
  local skin = Json.encode(clothes)
  world.tables.playerskins = { { citizenid = "CID1", model = MODEL, skin = skin, active = 1 } }
  world.tables.users = { { identifier = "CID1", skin = skin } }
  world.tables.player_outfits = { {
    id = 7, citizenid = "CID1", outfitname = "old", model = MODEL,
    components = Json.encode(clothes.components), props = Json.encode(clothes.props),
  } }
end

local function sorted(list)
  local result = { table.unpack(list) }
  table.sort(result)
  return result
end

local function ownNotices(world)
  local result = {}
  for _, notice in ipairs(world.notices) do
    if notice.text:find(BLOCKED, 1, true) then result[#result + 1] = notice.player end
  end
  return result
end

local function reloads(world)
  local result = {}
  for _, event in ipairs(world.sent) do
    if event.name == RELOAD then result[#result + 1] = event.player end
  end
  return result
end

local function written(world, pattern)
  for _, line in ipairs(world.writes) do
    if line:find(pattern) then return true end
  end
  return false
end

-- What a client does to save and buy clothes with the garment `number`.
local function outfitEvents(world, number)
  local clothes = look(number)
  world.send(1, EVENT .. "saveOutfit", "casual", MODEL, clothes.components, clothes.props)
  world.send(1, EVENT .. "updateOutfit", 7, MODEL, clothes.components, clothes.props)
  world.send(1, EVENT .. "saveManagementOutfit", {
    JobName = "police", Type = "Job", MinRank = 0, Name = "patrol", Gender = "male", Model = MODEL,
    Components = clothes.components, Props = clothes.props,
  })
  world.run()
end

-- What the events of a client have to write when nothing blocks them.
local function assertWrote(world, skin)
  local patterns = { skin, "INSERT INTO player_outfits", "UPDATE player_outfits", "INTO management_outfits" }
  for _, pattern in ipairs(patterns) do
    assert(written(world, pattern), "the real resource did not write: " .. pattern)
  end
end

-- saves.lua sends this event, and only the client of illenium-appearance can receive it. The client is not loaded here,
-- so its files are searched.
local function assertClientEvent(name)
  local pattern = "\n[ \t]*RegisterNetEvent%([ \t]*[\"']" .. name:gsub("%p", "%%%0") .. "[\"']"
  for _, path in ipairs(assert(lists.client_scripts, "fxmanifest.lua has no client_scripts")) do
    if path:sub(1, 1) ~= "@" then
      local file = assert(io.open(folder .. "/" .. path, "r"))
      local text = file:read("a")
      file:close()
      if ("\n" .. text):find(pattern) then return end
    end
  end
  error("the client of illenium-appearance does not register the event " .. name, 0)
end

local scenarios = 0
local function scenario(framework, name, fn)
  local ok, problem = xpcall(fn, debug.traceback)
  if not ok then error(("%s %s %s: %s"):format(version, framework, name, problem), 0) end
  scenarios = scenarios + 1
end

-- 5.x: saves.lua blocks what wardlock does not allow.

local function play(world, number)
  seed(world, 0)
  world.send(1, EVENT .. "chargeCustomer", "clothing")
  world.send(1, EVENT .. "saveAppearance", look(number))
  world.run()
  outfitEvents(world, number)
  local answers = {
    money = world.ask(1, EVENT .. "hasMoney", "clothing"),
    tattoo = world.ask(1, EVENT .. "payForTattoo", { label = "Test", cost = 50 }),
  }
  world.run()
  return answers
end

-- The migrations that illenium-appearance has: from qb-clothing on QBCore, and from the old skins on ESX.
local function migrate(world, framework)
  if framework == "qb" then
    world.send(1, EVENT .. "migrate-qb-clothing-skin", "CID9", look(0))
  else
    world.tables.users = { { identifier = "CID9", sex = "m", skin = Json.encode({ hair_1 = 1 }) } }
    world.command(1, "migrateskins")
  end
  world.run()
end

local function saves5(framework)
  local skin = framework == "qb" and "INSERT INTO playerskins" or "UPDATE users SET skin"
  local normal = load(framework, {})
  local normalAnswers = play(normal, 0)
  local bought = { writes = sorted(normal.writes), charges = sorted(normal.charges) }
  scenario(framework, "without our script", function()
    assertWrote(normal, skin)
    local account = framework == "qb" and "cash" or "money"
    equal(bought.charges, { "1 " .. account .. " 100", "1 " .. account .. " 50" }, "charges of the real resource")
    equal(normalAnswers.tattoo, { true }, "payForTattoo")
  end)
  migrate(normal, framework)
  local all = { writes = sorted(normal.writes), charges = sorted(normal.charges), notices = normal.notices }
  scenario(framework, "migration without our script", function()
    assert(#all.writes > #bought.writes, "the migration wrote nothing")
  end)

  for _, case in ipairs(BLOCKING) do
    local name, state = case[1], case[2]
    scenario(framework, name, function()
      local world = load(framework, { ours = true, state = state })
      local answers = play(world, 0)
      migrate(world, framework)
      equal(world.writes, {}, "database writes")
      equal(world.charges, {}, "money taken")
      equal(ownNotices(world), { 1 }, "players told why")
      equal(answers.tattoo, { false }, "payForTattoo")
      equal(answers.money, { true, 100 }, "hasMoney")
    end)
  end

  scenario(framework, "saves open", function()
    local world = load(framework, { ours = true, state = "open" })
    local answers = play(world, 0)
    migrate(world, framework)
    equal(sorted(world.writes), all.writes, "database writes")
    equal(sorted(world.charges), all.charges, "money taken")
    equal(world.notices, all.notices, "notices")
    equal(answers, normalAnswers, "answers of the callbacks")
  end)

  scenario(framework, "paused pack, other garments", function()
    local world = load(framework, { ours = true, state = "paused" })
    play(world, 0)
    equal(sorted(world.writes), bought.writes, "database writes")
    equal(sorted(world.charges), bought.charges, "money taken")
    migrate(world, framework)
    equal(sorted(world.writes), bought.writes, "writes after a migration, which has to wait")
  end)

  scenario(framework, "paused pack, its garment", function()
    local world = load(framework, { ours = true, state = "paused" })
    play(world, 2)
    equal(world.writes, {}, "database writes")
    -- A tattoo has no clothes, so it is charged. The purchase of clothes is not.
    equal(world.charges, { bought.charges[2] }, "money taken")
    equal(ownNotices(world), { 1 }, "players told why")
  end)

  scenario(framework, "after the correction", function()
    assertClientEvent(RELOAD)
    local world = load(framework, { ours = true, state = "open" })
    seed(world, 0)
    local function outfitNumber()
      local answer = world.ask(1, EVENT .. "getOutfits")
      world.run()
      return answer[1][1].components[12].drawable
    end
    local function loadClothes()
      local answer = world.ask(1, EVENT .. "getAppearance", MODEL)
      world.run()
      assert(answer[1] and answer[1].model == MODEL, "the clothes did not load")
    end
    local function buy()
      world.send(1, EVENT .. "chargeCustomer", "clothing")
      world.send(1, EVENT .. "saveAppearance", look(1))
      world.run()
    end
    loadClothes()
    equal(outfitNumber(), 0, "outfit before the correction")
    seed(world, 1)
    equal(outfitNumber(), 0, "illenium-appearance keeps the outfits in memory")
    world.env.TriggerEvent("wardlock:clothesCorrected")
    world.run()
    equal(reloads(world), { 1 }, "players who load their clothes again")
    equal(outfitNumber(), 1, "outfit after the correction")
    buy()
    equal(world.writes, {}, "writes before the clothes load again")
    equal(world.charges, {}, "money taken before the clothes load again")
    loadClothes()
    buy()
    assert(written(world, skin), "nothing was saved after the clothes loaded again")
    equal(#world.charges, 1, "charges after the clothes loaded again")
  end)
end

-- 6.x: saves.lua changes nothing. `load` compares the functions.

local function play6(world)
  seed(world, 0)
  local clothes = look(1)
  world.send(1, EVENT .. "saveAppearance", clothes)
  world.run()
  outfitEvents(world, 1)
  local zone, tattoos = next(world.env.Config.Tattoos)
  local answers = {
    money = world.ask(1, EVENT .. "hasMoney", "clothing"),
    tattoo = world.ask(1, EVENT .. "payForTattoo", { zone = zone, name = tattoos[1].name }),
    appearance = world.ask(1, EVENT .. "getAppearance", MODEL),
  }
  world.run()
  return answers
end

local function saves6(framework)
  local function config(Config) Config.BossManagedOutfits = true end -- or a job outfit is never saved
  local normal = load(framework, { config = config })
  local normalAnswers = play6(normal)
  local skin = framework == "esx" and "UPDATE users SET skin" or "INSERT INTO playerskins"
  scenario(framework, "without our script", function()
    assertWrote(normal, skin)
    assert(#normal.charges == 1, "the tattoo was not charged")
  end)
  for _, case in ipairs(BLOCKING) do
    local name, state = case[1], case[2]
    scenario(framework, name, function()
      local world = load(framework, { ours = true, state = state, config = config })
      local answers = play6(world)
      equal(sorted(world.writes), sorted(normal.writes), "database writes")
      equal(world.charges, normal.charges, "money taken")
      equal(world.notices, normal.notices, "notices")
      equal(answers, normalAnswers, "answers of the callbacks")
    end)
  end
end

-- outfits.lua: the numbers of the job outfits of Config.Outfits.

local function hasNumbers(outfits)
  for _, genders in pairs(outfits) do
    for _, preset in ipairs(genders.Male or {}) do
      for _, garment in pairs(preset.outfitData) do
        if garment.item > 0 then return true end
      end
    end
  end
  return false
end

local function outfitsConfig(boss)
  return function(Config)
    Config.BossManagedOutfits = boss
    if not hasNumbers(Config.Outfits) then
      Config.Outfits.police = { Male = { { name = "Test", grades = { 3 }, outfitData = { torso2 = { item = 1 } } } } }
    end
  end
end

-- Reads the job outfits of a police officer as illenium-appearance does: on the client in 5.x, on the server in 6.x.
local function reader(framework, options)
  options.side = major == 5 and "client" or "server"
  local world = load(framework, options)
  local env, result = world.env, nil
  local function numbers(outfits)
    local found = {}
    for i, preset in ipairs(outfits) do
      found[i] = {}
      for name, garment in pairs(preset.outfitData) do found[i][name] = garment.item end
    end
    return found
  end
  local function read()
    if major == 5 then
      env.client = { job = { name = "police" } }
      env.Framework.GetGender = function() return "Male" end
      env.Framework.GetJobGrade = function() return 3 end
      env.CreateThread(function() result = numbers(env.GetPlayerJobOutfits(true)) end)
      world.run()
    else
      local answer = world.ask(1, EVENT .. "getGroupOutfits", "police", "job", "Male")
      world.run()
      result = numbers(answer[1])
    end
    return result
  end
  return world, read
end

local function outfits(framework)
  local _, readNormal = reader(framework, { config = outfitsConfig(false) })
  local original = readNormal()
  local expected = Game.copy(original)
  local moved = 0
  for _, preset in ipairs(expected) do
    for name, number in pairs(preset) do
      if number ~= -1 then
        preset[name], moved = number + Game.MOVED, moved + 1
      end
    end
  end

  scenario(framework, "job outfits converted", function()
    assert(moved > 0, "no number to convert")
    local _, read = reader(framework, { ours = true, state = "open", config = outfitsConfig(false) })
    equal(read(), expected, "numbers that illenium-appearance reads")
  end)

  scenario(framework, "job outfits read before wardlock is ready", function()
    local world, read = reader(framework, { ours = true, state = "closed", config = outfitsConfig(false) })
    world.env.CreateThread(function()
      world.env.Wait(3000)
      world.wardlock.set("open")
      world.env.TriggerEvent("wardlock:presetsReady")
    end)
    equal(read(), expected, "numbers that illenium-appearance reads")
    assert(world.clock >= 3000, "the read did not wait")
  end)

  scenario(framework, "job outfits of the bosses", function()
    local world, read = reader(framework, { ours = true, state = "open", config = outfitsConfig(true) })
    world.env.TriggerEvent("wardlock:presetsReady")
    assert(world.env.Config.Outfits == world.outfits, "Config.Outfits was replaced")
    world.env.Config.BossManagedOutfits = false -- only to read `Config.Outfits` with the real reader
    equal(read(), original, "numbers of Config.Outfits")
  end)
end

for _, framework in ipairs(major == 5 and { "qb", "esx" } or { "qb", "esx", "qbx" }) do
  if major == 5 then saves5(framework) else saves6(framework) end
  outfits(framework)
end
print(("illenium-appearance %s: %d scenarios passed"):format(version, scenarios))
