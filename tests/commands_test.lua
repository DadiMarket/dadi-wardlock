-- luacheck: ignore 1
-- What each command answers, and the client side: the answers and the suggestions of the chat.
Wardlock = {}
for _, file in ipairs({ "shared/clothing_list.lua", "server/clothing_list.lua", "server/packs.lua",
  "server/automatic.lua", "server/saves.lua", "server/commands.lua" }) do dofile(file) end
local Saves = Wardlock.Saves
local M = "mp_m_freemode_01"
local function same(got, want, name)
  assert(got == want, ("%s: got %s, want %s"):format(name or "", tostring(got), tostring(want)))
end

local world, commands, list
local function start(changes)
  world = { ready = true, paused = {}, saved = {}, out = {}, runs = 0, changed = 0, undo = {}, copies = {} }
  for key, value in pairs(changes or {}) do world[key] = value end
  local registry = { current = 3, paused = function() return world.paused end,
    confirm = function(_, ped, collection)
      assert(not Saves.canSave({}), "saves are closed before the list changes")
      world.confirmed = ped .. " " .. collection
      if world.fails then error("no connection", 0) end
      return 4, 2
    end }
  world.automatic = { run = function() world.runs = world.runs + 1 Saves.open() end,
    undo = function(_, run) world.undone = run return world.result, "no connection" end,
    dryRun = function() return Wardlock.dryRun() end }
  Saves.open()
  commands, list = {}, Wardlock.Commands.new({
    registry = function() return not world.starting and registry or nil end,
    automatic = function() return not world.starting and world.automatic or nil end,
    isReady = function() return world.ready end, saves = Saves, db = {},
    readList = function(player) world.asked = player return world.players or 0 end,
    reportConfig = function() return "the report" end,
    listChanged = function() world.changed = world.changed + 1 end,
    save = function(name, text) world.saved[name] = text return "reports/" .. name end,
  })
  for _, command in ipairs(list) do
    assert(command.name:find("^%l+$"), "simple names work in every chat")
    assert(command.help ~= "" and type(command.params) == "table")
    for _, param in ipairs(command.params) do assert(param.name and param.help) end
    commands[command.name] = command
  end
end
local function run(name, ...)
  world.out = {}
  Wardlock.Commands.run(list, { name, ... }, function(text) world.out[#world.out + 1] = text end, 7)
  return table.concat(world.out, "\n")
end
local function has(text, part) assert(text:find(part, 1, true), text) end
Wardlock.Undo = { list = function() return world.undo end, copies = function() return world.copies end,
  deleteCopies = function(_, name) world.deleted = name return world.total, "no connection" end }
Wardlock.dryRun = function()
  if world.nothing then return nil, "there is nothing to correct" end
  return { from = 1, to = 3, dryRun = true, problems = {},
    records = { read = 2, changed = 1, already = 0 },
    garments = { converted = 1, missing = 1, paused = 0, uncertain = 0 },
    list = { { status = "changed", ped = M, kind = "component", slot = 11, number = 5, list = 1, to = 9, count = 2,
      example = "users 1" }, { status = "missing", ped = M, kind = "prop", slot = 0, number = 7, list = 1, count = 1,
      example = "users 2" } } }
end

-- Before the database is read, and before the list of this start.
start({ starting = true, ready = false })
has(run("list"), "not ready")
has(run("status"), "not ready")
for _, name in ipairs({ "packs", "confirm", "dryrun", "migrate", "undo", "config" }) do
  has(run(name), "needs a player")
end
has(run("open", "yes"), "already open")
start()
has(run("list"), "it will start when a player has loaded")
same(world.asked, 7)
world.players = 1
assert(not run("list"):find("it will start", 1, true))

-- Without a known subcommand, it shows all of them.
for _, text in ipairs({ run(), run("other"), run("") }) do
  same(select(2, text:gsub("[^\n]+", "")), 10)
  has(text, "wardlock status: Show the clothing list")
end
same(run("PACKS"), "no pack is paused")
-- The first suggestion names all of them, because a chat only shows some.
local suggestions = Wardlock.Commands.suggestions(list)
same(#suggestions, 11)
same(suggestions[1].name, "wardlock")
same(suggestions[1].params[1].help, "status, packs, confirm, undo, migrate, dryrun, list, config, backups, open")
same(suggestions[2].name, "wardlock status")
same(suggestions[4].params, commands.confirm.params)

-- The status.
has(run("status"), "clothing list 3. New presets use this number")
has(run("status"), "saves of illenium-appearance 5.x and qb-clothing: open\npaused packs: 0\nlast correction: none")
Saves.close("a reason")
world.undo = { { run = "illenium-5-1-3", from = 1, to = 3, date = "2026-01-02 03:04", records = 9, finished = true } }
has(run("status"), "blocked: a reason")
has(run("status"), "last correction: illenium-5-1-3, from list 1 to 3, 2026-01-02 03:04, finished, 9 records")

-- Paused packs. Nothing is confirmed without `yes`.
start()
same(run("packs"), "no pack is paused")
local change = { kind = "component", slot = 11, before = 3, after = 4 }
world.paused = { { ped = M, collection = "My_pack", first = 3, known = 1, differences = { change } },
  { ped = M, collection = "", first = 3, known = 1, differences = { change } },
  { ped = M, collection = "gone", first = 3, known = 1 } }
has(run("packs"), "To confirm it: wardlock confirm male My_pack")
has(run("packs"), "To confirm it: wardlock confirm male base_game")
has(run("confirm"), "write: wardlock confirm")
has(run("confirm", "x", "my_pack"), "write: wardlock confirm")
has(run("confirm", "female", "my_pack", "yes"), "not paused")
has(run("confirm", "male", "gone", "yes"), "not on the server")
local text = run("confirm", "MALE", "my_pack")
has(text, "3 garments before, 4 now")
has(text, "wardlock confirm male My_pack yes")
assert(not text:find("base_game", 1, true), "only the pack that was asked")
world.automatic.busy = true
has(run("confirm", "male", "my_pack", "yes"), "being corrected")
same(world.confirmed, nil)
world.automatic.busy = false
has(run("confirm", "male", "my_pack", "yes"), "clothing list 4, 2 new garments")
same(world.confirmed, M .. " My_pack")
same(world.changed, 1, "the presets get the new list")
same(world.runs, 1, "the clothes are corrected")
run("confirm", "male", "base_game", "yes")
same(world.confirmed, M .. " ")
-- If it fails, the correction runs too, because it opens the saves.
world.fails = true
has(run("confirm", "male", "my_pack", "yes"), "was not confirmed: no connection")
same(world.changed, 2)
same(world.runs, 3)
same(Saves.canSave({}), true)

-- A dry run.
start()
has(run("dryrun"), "nothing was changed")
has(world.saved["dry-run.txt"], "changed: " .. M .. " component 11, number 5 of list 1 becomes 9, 2 times, for example "
  .. "users 1")
has(world.saved["dry-run.txt"], "missing: " .. M .. " prop 0, number 7 of list 1, 1 times")
world.nothing = true
same(run("dryrun"), "there is nothing to correct")

has(run("migrate"), "saves: open")
same(world.runs, 1)
world.automatic.busy = true
has(run("migrate"), "being corrected")
same(world.runs, 1)
same(run("config"), "the report")

-- Undoing needs the name.
start()
same(run("undo"), "there is nothing to undo")
world.undo = { { run = "illenium-5-1-3", from = 1, to = 3, date = "", records = 9, finished = false } }
has(run("undo"), "illenium-5-1-3: from list 1 to 3, , 9 records, not finished")
same(world.undone, nil)
has(run("undo", "illenium-5-1-3"), "it was not undone: no connection\nsaves: open")
same(world.undone, "illenium-5-1-3")
world.result = { runs = 1, restored = 8, kept = 1 }
has(run("undo", "illenium-5-1-3"), "8 records are as they were before. 1 changed later")

-- Deleting copies needs the name and `yes`. It does not need the clothing list of this start.
start({ ready = false })
same(run("backups"), "there are no backup copies")
world.copies = { { run = "illenium-5-2-3", from = 2, to = 3, date = "2026-02-03 04:05", finished = true, copies = 7,
  reason = "a reason" }, { run = "illenium-5-1-2", from = 1, to = 2, date = "2026-01-02 03:04", finished = false,
  copies = 9 } }
has(run("backups"), "illenium-5-2-3: from list 2 to 3, 2026-02-03 04:05, 7 copies. Needed: a reason")
has(run("backups"), "illenium-5-1-2: from list 1 to 2, 2026-01-02 03:04, not finished, 9 copies. Can be deleted")
has(run("backups", "other", "yes"), "no copies with this name")
has(run("backups", "illenium-5-2-3", "yes"), "cannot be deleted: a reason")
has(run("backups", "illenium-5-1-2"), "wardlock backups illenium-5-1-2 yes")
has(run("backups", "illenium-5-1-2", "no"), "cannot be recovered")
same(world.deleted, nil)
has(run("backups", "illenium-5-1-2", "yes"), "were not deleted: no connection")
world.total = 9
same(run("backups", "illenium-5-1-2", "yes"), "9 copies of illenium-5-1-2 were deleted")
same(world.deleted, "illenium-5-1-2")
start({ starting = true, ready = false })
has(run("backups"), "not ready")

-- Opening by hand, also when wardlock could not start.
start({ starting = true, ready = false })
Saves.close("a reason")
has(run("open"), "WARNING")
same(Saves.canSave({}), false)
has(run("open", "yes"), "opened by hand")
same(Saves.canSave({}), true)

-- The client.
local handlers, events, printed, timers = {}, {}, {}, {}
RegisterNetEvent = function(name, fn) handlers[name] = fn end
AddEventHandler = RegisterNetEvent
TriggerEvent = function(name, ...) events[#events + 1] = { name, ... } end
SetTimeout = function(_, fn) timers[#timers + 1] = fn end
GetCurrentResourceName = function() return "dadi-wardlock" end
local original = print
print = function(line) printed[#printed + 1] = line end
dofile("client/commands.lua")
handlers["wardlock:client:reply"]("a <b>pack</b>")
same(printed[1], "[wardlock] a <b>pack</b>")
same(events[1][1], "chat:addMessage")
same(events[1][2].args[2], "a bpack/b", "no HTML in the chat")
handlers["wardlock:client:reply"](("line\n"):rep(20))
same(select(2, events[2][2].args[2]:gsub("\n", "")), 9)
has(events[2][2].args[2], "11 more lines in the console (F8)")
events = {}
handlers.onClientResourceStart("other")
same(#timers, 0, "a player without permission has no suggestions")
local param = { { name = "a", help = "b" } }
handlers["wardlock:client:commands"]({ { name = "x", help = "help", params = param }, { name = "y", help = "h",
  params = {} } })
same(#events, 2)
same(events[1][1] .. events[1][2] .. events[1][3], "chat:addSuggestion/xhelp")
same(events[1][4], param)
handlers.onClientResourceStart("chat")
handlers.onClientResourceStart("other")
same(#timers, 1, "many resources that start together are one time")
timers[1]()
same(#events, 4)
handlers["wardlock:client:commands"]({ { name = "y", help = "h", params = {} } })
same(events[5][1] .. events[5][2], "chat:removeSuggestion/x")
same(#events, 6)
handlers.onResourceStop("other")
same(#events, 6)
handlers.onResourceStop("dadi-wardlock")
same(events[7][1] .. events[7][2], "chat:removeSuggestion/y")
print = original
print("commands: ok")
