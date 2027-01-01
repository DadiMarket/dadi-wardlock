-- A fake FiveM for tests/illenium/real.lua: the natives, the framework objects and the database driver. Each world is
-- one environment table, where the real files of illenium-appearance and our scripts run, like in one resource.
local Json = require("tests.sample_json")

local Game = { MOVED = 500 } -- what the converter of the fake wardlock adds to each number

-- Globals that the real code may read before anything defines them, so nil is what FiveM gives it too.
local MAY_BE_NIL = { source = true }
local STANDARD = {
  "_VERSION", "assert", "error", "getmetatable", "ipairs", "load", "next", "pairs", "pcall", "rawequal", "rawget",
  "rawlen", "rawset", "select", "setmetatable", "tonumber", "tostring", "type", "xpcall",
}
local LIBRARIES = { "coroutine", "math", "os", "string", "table", "utf8" }
-- FiveM Lua has compound operators. Only this one is in the supported versions.
local EXTENDED = { { "([%w_%.]+)[ \t]*%+=", "%1 = %1 +" } }

local function copy(value, seen)
  if type(value) ~= "table" then return value end
  seen = seen or {}
  if seen[value] then return seen[value] end
  local result = {}
  seen[value] = result
  for key, item in pairs(value) do result[key] = copy(item, seen) end
  return result
end
Game.copy = copy

local function read(path)
  local file = assert(io.open(path, "r"), "cannot read " .. path)
  local text = file:read("a")
  file:close()
  return text
end

function Game.load(path, env)
  local text = read(path)
  local chunk, problem = load(text, "@" .. path, "t", env)
  if not chunk then
    for _, rule in ipairs(EXTENDED) do text = text:gsub(rule[1], rule[2]) end
    chunk = assert(load(text, "@" .. path, "t", env), problem)
  end
  return chunk
end

-- The lists of files of the fxmanifest.lua of the real resource.
function Game.manifest(folder)
  local lists = {}
  local env = setmetatable({}, { __index = function(_, name)
    return function(value)
      lists[name] = value
      return function() end
    end
  end })
  Game.load(folder .. "/fxmanifest.lua", env)()
  assert(lists.shared_scripts and lists.server_scripts, "fxmanifest.lua has no shared_scripts or server_scripts")
  return lists
end

-- wardlock is another resource, with its own environment. `state` is "stopped", "closed", "open" or "paused".
local function wardlock()
  local env = setmetatable({}, { __index = _G })
  Game.load("shared/clothing_list.lua", env)()
  Game.load("shared/preset.lua", env)()
  Game.load("server/saves.lua", env)()
  local self = { state = "closed" }
  local ped = { collections = { "", "sick" }, component = {}, prop = {} }
  -- In each slot: numbers 0 and 1 are of the base game, and number 2 is of the pack "sick".
  for i = 1, 12 do ped.component[i] = { total = 3, textures = { { 1, 1 }, { 1 } } } end
  for i = 1, 8 do ped.prop[i] = { total = 3, textures = { { 1, 1 }, { 1 } } } end
  env.Wardlock.registry = { current = 1, list = function() return { peds = { mp_m_freemode_01 = ped } } end }

  function self.set(state)
    self.state = state
    if state == "open" then env.Wardlock.Saves.open() end
    if state == "paused" then env.Wardlock.Saves.open({ collections = { "sick" }, players = {} }) end
    if state == "closed" then env.Wardlock.Saves.close("closed by the test") end
  end

  local function running(export)
    if self.state == "stopped" then error("No such export " .. export .. " in resource dadi-wardlock", 0) end
  end
  self.exports = {
    canSave = function(_, save)
      running("canSave")
      return env.Wardlock.Saves.canSave(copy(save))
    end,
    convertPreset = function(_, preset, options)
      running("convertPreset")
      local converted, problems = env.Wardlock.Preset.convert(copy(preset), copy(options), {
        ready = self.state ~= "closed",
        hasList = function(list) return list == 1 end,
        convert = function(_, _, _, _, number)
          if number == -1 then return { number = -1, status = "none" } end
          return { number = number + Game.MOVED, status = "ok" }
        end,
      })
      return copy(converted), copy(problems)
    end,
  }
  return self
end

-- `framework`: "qb", "esx" or "qbx". `side`: "server" or "client".
function Game.world(framework, side)
  local world = { writes = {}, charges = {}, notices = {}, sent = {}, printed = {}, tables = {}, clock = 0 }
  local env, threads, events, netEvents, callbacks, commands = {}, {}, {}, {}, {}, {}
  world.env, world.commands = env, commands
  world.wardlock = wardlock()

  for _, name in ipairs(STANDARD) do env[name] = _G[name] end
  for _, name in ipairs(LIBRARIES) do
    env[name] = {}
    for key, value in pairs(_G[name]) do env[name][key] = value end
  end
  env._G = env
  env.print = function(...)
    local parts = table.pack(...)
    for i = 1, parts.n do parts[i] = tostring(parts[i]) end
    world.printed[#world.printed + 1] = table.concat(parts, " ")
  end

  -- Threads, like the ones of FiveM. `source` is set when an event starts, and other threads can change it later.
  local function resume(thread)
    local args = thread.args
    thread.args = { n = 0 }
    local result = table.pack(coroutine.resume(thread.co, table.unpack(args, 1, args.n)))
    if not result[1] then error(debug.traceback(thread.co, tostring(result[2])), 0) end
    if coroutine.status(thread.co) ~= "dead" then
      thread.at = world.clock + (result[2] or 0)
      threads[#threads + 1] = thread
    end
  end
  local function thread(fn, ...)
    return { co = coroutine.create(fn), at = world.clock, args = table.pack(...) }
  end
  local function start(player, fn, ...)
    threads[#threads + 1] = thread(function(...)
      env.source = player
      fn(...)
    end, ...)
  end
  function world.run()
    local limit = world.clock + 60000
    while #threads > 0 do
      local first = 1
      for i = 2, #threads do
        if threads[i].at < threads[first].at then first = i end
      end
      local item = table.remove(threads, first)
      world.clock = math.max(world.clock, item.at)
      assert(world.clock < limit, "a thread never ends")
      resume(item)
    end
  end
  env.Wait = function(time) coroutine.yield(time or 0) end
  env.CreateThread = function(fn) start("", fn) end
  env.GetGameTimer = function() return world.clock end
  env.promise = { new = function()
    local promise = {}
    function promise.resolve(self, value) self.done, self.value = true, value end
    return promise
  end }
  env.Citizen = { Wait = env.Wait, CreateThread = env.CreateThread, Await = function(promise)
    while not promise.done do env.Wait(10) end
    return promise.value
  end }

  -- Events and callbacks
  env.AddEventHandler = function(name, fn)
    events[name] = events[name] or {}
    table.insert(events[name], fn)
  end
  env.RegisterNetEvent = function(name, fn)
    netEvents[name] = true
    if fn then env.AddEventHandler(name, fn) end
  end
  env.RegisterServerEvent = env.RegisterNetEvent
  env.TriggerEvent = function(name, ...)
    local previous = env.source
    for _, fn in ipairs(events[name] or {}) do
      env.source = ""
      resume(thread(fn, ...))
    end
    env.source = previous
  end
  env.TriggerClientEvent = function(name, player, ...)
    world.sent[#world.sent + 1] = { name = name, player = player, args = table.pack(...) }
  end
  -- What a client sends. The values cross the network, so they are copies.
  function world.send(player, name, ...)
    assert(netEvents[name], "illenium-appearance has no net event " .. name)
    local args = copy(table.pack(...))
    for _, fn in ipairs(events[name]) do start(player, fn, table.unpack(args, 1, args.n)) end
  end
  -- Starts a callback of a client. The answer is in the returned table after `world.run()`.
  function world.ask(player, name, ...)
    local fn = assert(callbacks[name], "illenium-appearance has no callback " .. name)
    local args, answer = copy(table.pack(...)), {}
    start(player, function()
      local result = table.pack(fn(player, table.unpack(args, 1, args.n)))
      for i = 1, result.n do answer[i] = copy(result[i]) end
    end)
    return answer
  end
  function world.command(player, name, args)
    local fn = assert(commands[name], "illenium-appearance has no command " .. name)
    start(player, fn, player, args or {})
  end

  env.lib = {
    notify = function(first, second)
      local player, data = first, second
      if not second then player, data = nil, first end
      world.notices[#world.notices + 1] = { player = player, text = data.description }
    end,
    callback = { register = function(name, fn) callbacks[name] = fn end },
    addCommand = function(name, _, fn)
      for _, one in ipairs(type(name) == "table" and name or { name }) do commands[one] = fn end
    end,
    versionCheck = function() end,
  }

  -- Database. A write is a line with its SQL and values. A read looks in `world.tables`.
  local nextId = 100
  local function record(sql, values)
    local parts, last = {}, 0
    for key in pairs(values or {}) do last = math.max(last, key) end
    for i = 1, last do parts[i] = Json.encode(values[i]) end
    world.writes[#world.writes + 1] = sql .. " <- " .. table.concat(parts, " | ")
  end
  local function rows(sql, values)
    local columns, result = {}, {}
    local name = assert(sql:match("FROM ([%w_]+)"), "a query that the test does not know: " .. sql)
    local where = sql:match("WHERE (.*)") or ""
    for column in where:gmatch("([%w_]+) = %?") do columns[#columns + 1] = column end
    for _, row in ipairs(world.tables[name] or {}) do
      local matches = true
      for i, column in ipairs(columns) do
        if row[column] ~= nil and row[column] ~= values[i] then matches = false end
      end
      if matches then result[#result + 1] = copy(row) end
    end
    return result
  end
  local function method(fn)
    return { await = function(sql, values)
      env.Wait(5)
      return fn(sql, values or {})
    end }
  end
  local function write(sql, values)
    record(sql, values)
    nextId = nextId + 1
    return sql:match("^INSERT") and nextId or 1
  end
  env.MySQL = {
    insert = method(write),
    update = method(write),
    query = method(function(sql, values)
      if sql:match("^SELECT") then return rows(sql, values) end
      write(sql, values)
      return {}
    end),
    single = method(function(sql, values) return rows(sql, values)[1] end),
    scalar = method(function(sql, values)
      local row = rows(sql, values)[1]
      return row and row[sql:match("^SELECT ([%w_]+)")]
    end),
    transaction = method(function(queries)
      for _, query in ipairs(queries) do write(query.query, query.values) end
      return true
    end),
    ready = function() end, -- 6.x checks the schema of the tables here, which the test does not do
  }

  -- Framework objects
  local function charge(player, account, money)
    world.charges[#world.charges + 1] = ("%d %s %d"):format(player, account, money)
    return true
  end
  local function job() return { name = "police", grade = { level = 3 }, isboss = true } end
  local function qbPlayer(player)
    return {
      PlayerData = { citizenid = "CID" .. player, money = { cash = 1000 }, job = job(), gang = job() },
      Functions = { RemoveMoney = function(account, money) return charge(player, account, money) end },
    }
  end
  local function xPlayer(player)
    return {
      identifier = "CID" .. player,
      job = {},
      getAccount = function(account) return { name = account, money = 1000 } end,
      removeAccountMoney = function(account, money) charge(player, account, money) end,
      getJob = function() return { name = "police", grade = 3, grade_name = "boss" } end,
    }
  end
  local resources = {
    ["qb-core"] = { GetCoreObject = function() return { Functions = { GetPlayer = qbPlayer } } end },
    es_extended = { getSharedObject = function()
      return { GetPlayerFromId = xPlayer, RegisterServerCallback = function() end }
    end },
    qbx_core = {
      GetPlayer = function(_, player) return { PlayerData = qbPlayer(player).PlayerData } end,
      GetMoney = function() return 1000 end,
      RemoveMoney = function(_, player, account, money) return charge(player, account, money) end,
    },
    ["dadi-wardlock"] = world.wardlock.exports,
  }
  env.exports = setmetatable({}, {
    __call = function() end, -- illenium-appearance gives its own exports
    __index = function(_, name) return assert(resources[name], "no exports for the resource " .. name) end,
  })
  -- Qbox also answers to the name qb-core.
  local started = ({ qb = { "qb-core" }, esx = { "es_extended" }, qbx = { "qbx_core", "qb-core" } })[framework]
  local state = {}
  for _, name in ipairs(started) do state[name] = "started" end

  env.GetResourceState = function(name) return state[name] or "missing" end
  env.GetCurrentResourceName = function() return "illenium-appearance" end
  env.GetResourcePath = function(name) return "resources/" .. name end
  env.GetNumResources = function() return 0 end
  env.GetConvar = function(_, default) return default end
  env.GetPlayers = function() return { "1", "2" } end
  env.IsDuplicityVersion = function() return side ~= "client" end
  env.IsPlayerAceAllowed = function() return false end
  env.GetPlayerPed = function() return 0 end
  env.RegisterConsoleListener = function() end
  env.GlobalState = {}
  env.vector2 = function(x, y) return { x = x, y = y } end
  env.vector3 = function(x, y, z) return { x = x, y = y, z = z } end
  env.vector4 = function(x, y, z, w) return { x = x, y = y, z = z, w = w } end
  env.json = {
    encode = Json.encode,
    decode = function(text) return Json.decode(text) end,
  }

  setmetatable(env, { __index = function(_, name)
    if MAY_BE_NIL[name] then return nil end
    error("unknown global: " .. tostring(name), 2)
  end })
  return world
end

return Game
