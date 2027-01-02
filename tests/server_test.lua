-- Runs the whole path of the server with the real modules, to see how server/main.lua connects them. Only the
-- functions of FiveM, oxmysql and the files of illenium-appearance are fake.
local Json = dofile("tests/sample_json.lua")
local sample = dofile("tests/sample_list.lua")
local newDatabase = dofile("tests/fake_server_database.lua")

local M, F = "mp_m_freemode_01", "mp_f_freemode_01"
local ADMIN, SECOND, THIRD = 1, 2, 3

local function same(got, want, name)
  assert(got == want, ("%s: got %s, want %s"):format(name or "value", tostring(got), tostring(want)))
end
local function has(text, part, name)
  assert(text and text:find(part, 1, true), ("%s: `%s` is not in:\n%s"):format(name or "text", part, tostring(text)))
end

-- The files that the manifest loads on the server, in its order.
local function manifestFiles()
  local shared, server = {}, {}
  local function record(into)
    return function(entries)
      for _, entry in ipairs(type(entries) == "table" and entries or { entries }) do
        if entry:find("*", 1, true) then
          local pipe, count = assert(io.popen("git ls-files '" .. entry .. "'")), 0
          for path in pipe:lines() do into[#into + 1], count = path, count + 1 end
          assert(pipe:close() and count > 0, "no files for " .. entry)
        elseif entry:sub(1, 1) ~= "@" then
          into[#into + 1] = entry
        end
      end
    end
  end
  local env = { shared_scripts = record(shared), server_scripts = record(server) }
  setmetatable(env, { __index = function() return function() end end })
  assert(loadfile("fxmanifest.lua", "t", env))()
  return table.move(server, 1, #server, #shared + 1, shared)
end
local FILES = manifestFiles()

-- The files of the clothing packs: the content of each one by its path, `resource/stream/...`. A resource that is not
-- in `running` is stopped.
local disk, running = {}, {}
local slow -- a wait when the next file is opened
local function readdir(path)
  local folder, names, seen = path:sub(2) .. "/", {}, {}
  for file in pairs(disk) do
    local name = file:sub(1, #folder) == folder and file:sub(#folder + 1):match("^[^/]+")
    if name and not seen[name] then names[#names + 1], seen[name] = name, true end
  end
  local i = 0
  return { close = function() end, lines = function()
    return function()
      i = i + 1
      return names[i]
    end
  end }
end
local function openFile(path)
  local data, at = disk[path:sub(2)], 0
  if slow then
    local time = slow
    slow = nil
    coroutine.yield(time)
  end
  if not data then return nil, "permission denied" end
  return {
    seek = function(_, whence, offset)
      at = whence == "end" and #data or offset
      return at
    end,
    read = function(_, length)
      at = at + length
      return data:sub(at - length + 1, at)
    end,
    close = function() end,
  }
end

local BLACKLIST = "Config.Blacklist = { male = { components = { jackets = { { drawables = { 52 } } } } } }"

-- Starts the resource in a new environment, as a restart of the server does. Only the database stays.
local function boot(db)
  local server = { out = {}, replies = {}, asked = {}, saved = {}, ranges = {}, timeline = {}, ready = {} }
  local clock, queue, order = 0, {}, 0
  local handlers, exported, command = {}, {}, nil
  local env = setmetatable({}, { __index = _G })

  local function schedule(fn, source, ...)
    order = order + 1
    queue[#queue + 1] = { thread = coroutine.create(fn), at = clock, order = order, source = source,
      args = table.pack(...) }
  end
  -- Runs the threads for some milliseconds of the fake clock.
  function server.advance(time)
    local limit, steps = clock + (time or 10000), 0
    while true do
      local first
      for i, item in ipairs(queue) do
        local best = first and queue[first]
        if not best or item.at < best.at or item.at == best.at and item.order < best.order then first = i end
      end
      if not first or queue[first].at > limit then break end
      local item = table.remove(queue, first)
      clock, env.source = item.at, item.source
      local ok, wait = coroutine.resume(item.thread, table.unpack(item.args, 1, item.args.n))
      assert(ok, debug.traceback(item.thread, tostring(wait)))
      if coroutine.status(item.thread) ~= "dead" then
        order = order + 1
        item.at, item.order, item.args = clock + wait, order, { n = 0 }
        queue[#queue + 1] = item
      end
      steps = steps + 1
      assert(steps < 100000, "the threads do not stop")
    end
    clock = limit
  end
  function server.clock() return clock end

  local function log(what) server.timeline[#server.timeline + 1] = what end
  function server.canSave(save) return exported.canSave(save or {}) end
  db.onWrite = function(name, id)
    assert(not server.canSave(), "clothes were written while players could save")
    log(("write %s %d"):format(name, id))
  end

  env.print = function(text) server.out[#server.out + 1] = text end
  env.os = { time = function() return clock // 1000 end, nanotime = function() return clock * 1000000 end }
  env.io = { readdir = readdir, open = openFile }
  env.GetNumResources = function()
    if db.failScan then error("scan failed", 0) end
    return #running + 1
  end
  env.GetResourceByFindIndex = function(i) return running[i + 1] or "stopped_pack" end
  env.GetResourceState = function(name) return name == "stopped_pack" and "stopped" or "started" end
  env.json = Json
  env.MySQL = {
    query = { await = db.query }, update = { await = db.update }, transaction = { await = db.transaction },
  }
  env.CreateThread = function(fn) schedule(fn) end
  env.Wait = function(time) coroutine.yield(time) end
  env.RegisterNetEvent = function(name, fn) handlers[name] = fn end
  env.AddEventHandler = function(name, fn) handlers[name] = fn end
  env.TriggerEvent = function(name)
    if name == "wardlock:clothesCorrected" then
      assert(not server.canSave(), "saves opened before the other scripts knew that the clothes changed")
      log("corrected")
    end
  end
  env.TriggerClientEvent = function(name, player, value)
    if name == "wardlock:client:readList" then server.asked[#server.asked + 1] = { player = player, token = value } end
    if name == "wardlock:client:reply" then
      server.replies[#server.replies + 1] = { player = player, text = value }
    end
  end
  env.TriggerLatentClientEvent = function(name, player, _, ranges)
    if name == "wardlock:client:ranges" then server.ranges[player] = ranges end
  end
  env.RegisterCommand = function(name, fn, restricted)
    assert(name == "wardlock" and restricted == true, "the command must be restricted")
    command = fn
  end
  env.IsPlayerAceAllowed = function(player, ace) return player == ADMIN and ace == "command.wardlock" end
  env.GetPlayerIdentifierByType = function(player, kind) return kind .. ":" .. player end
  env.GetPlayers = function() return { "1", "2", "3" } end
  env.GetCurrentResourceName = function() return "dadi-wardlock" end
  env.SetConvarReplicated = function() end
  env.exports = function(name, fn) exported[name] = fn end
  env.LoadResourceFile = function(resource, path)
    if resource == "dadi-wardlock" then return db.files and db.files[path] end
    assert(resource == "illenium-appearance", resource)
    if path == "server/database/playeroutfits.lua" then return "" end -- 5.x
    if path == "shared/blacklist.lua" then return BLACKLIST end
  end
  env.SaveResourceFile = function(resource, path, text)
    assert(resource == "dadi-wardlock")
    server.saved[path] = text
    if path == "fingerprints.json" then db.files = { [path] = text } end -- it stays after a restart
    return true
  end

  for _, path in ipairs(FILES) do assert(loadfile(path, "t", env))() end
  -- Only to know the order: the real functions still run.
  local saves = env.Wardlock.Saves
  local open, close = saves.open, saves.close
  saves.open = function(pause) log("open") open(pause) end
  saves.close = function(reason) log("close") close(reason) end
  server.wardlock, server.exports = env.Wardlock, exported

  function server.send(player, name, ...)
    schedule(assert(handlers[name], name), player, ...)
    server.advance(0)
  end
  function server.load(player)
    if not server.ready[player] then
      server.ready[player] = true
      server.send(player, "wardlock:server:ready")
    end
  end
  -- The player answers the last request for the list.
  function server.answer(player, list)
    local request = server.asked[#server.asked]
    assert(request and request.player == player, "the list was not asked to player " .. player)
    server.send(player, "wardlock:server:list", request.token, list)
    server.advance()
  end
  -- Runs `wardlock ...` as the console (0) or a player, and returns what it answered.
  function server.command(player, ...)
    local printed, replied, args = #server.out, #server.replies, { ... }
    schedule(command, nil, player, args)
    server.advance()
    local lines = {}
    if player == 0 then
      for i = printed + 1, #server.out do lines[#lines + 1] = server.out[i] end
      same(#server.replies, replied, "the console gets no client event")
    else
      for i = replied + 1, #server.replies do
        same(server.replies[i].player, player, "who gets the answer")
        lines[#lines + 1] = server.replies[i].text
      end
    end
    return table.concat(lines, "\n")
  end
  function server.console() return table.concat(server.out, "\n") end

  server.advance(0)
  return server
end

-- A valid list where every component slot has these collections: { name, male garments, female garments }.
local function build(...)
  local list, specs = sample(), { ... }
  for model, ped in pairs(list.peds) do
    ped.collections = {}
    for c, spec in ipairs(specs) do ped.collections[c] = spec[1] end
    for i = 1, 12 do
      local slot = { total = 0, textures = {} }
      for c, spec in ipairs(specs) do
        slot.textures[c] = {}
        for g = 1, model == F and spec[3] or spec[2] do slot.textures[c][g] = 1 end
        slot.total = slot.total + #slot.textures[c]
      end
      ped.component[i] = slot
    end
    for i = 1, 13 do
      ped.prop[i] = { total = 0, textures = {} }
      for c = 1, #specs do ped.prop[i].textures[c] = {} end
    end
  end
  return list
end
-- The jacket 52 is the garment 12 of `my_pack`. With `dlc` before it, it is 72, and with `other` too, 77.
local first = build({ "", 40 }, { "my_pack", 20 })
local moved = build({ "", 40 }, { "dlc", 20 }, { "my_pack", 20 })
local later = build({ "", 40 }, { "other", 5 }, { "dlc", 20 }, { "my_pack", 20 })
-- The male `my_pack` grows, so it is paused. `extra` moves the packs after it by 2.
local grown = build({ "", 40 }, { "other", 5 }, { "extra", 2 }, { "dlc", 20 }, { "my_pack", 22, 20 })

local function jackets(number)
  return { { component_id = 11, drawable = number, texture = 0 } }
end
local function skin(number)
  return Json.encode({ model = M, components = jackets(number), props = {}, hair = { style = 0 } })
end
local function outfit(number) return Json.encode(jackets(number)) end

local db = newDatabase()
local clothes = db.tables
clothes.playerskins[1] = { id = 1, citizenid = "ABC", model = M, skin = skin(52) }
clothes.player_outfits[1] = { id = 1, citizenid = "XYZ", model = M, components = outfit(52), props = "[]" }
clothes.player_outfits[2] = { id = 2, citizenid = "BASE", model = M, components = outfit(3), props = "[]" }
clothes.management_outfits[1] = { id = 1, model = M, components = outfit(52), props = "[]" }

-- The jacket of `my_pack` in the three tables, and the one of the base game, which never moves.
local function wearing(number, name)
  same(db.tables.playerskins[1].skin, skin(number), name .. ", playerskins")
  same(db.tables.player_outfits[1].components, outfit(number), name .. ", player_outfits")
  same(db.tables.management_outfits[1].components, outfit(number), name .. ", management_outfits")
  same(db.tables.player_outfits[2].components, outfit(3), name .. ", base game")
end

-- Saves are blocked, then the clothes of each table are written, then the other scripts know, then saves open.
local function corrected(server, from, name)
  local at, count = {}, {}
  for i = from + 1, #server.timeline do
    local what = server.timeline[i]:match("^write [%w_]+") or server.timeline[i]
    at[what], count[what] = at[what] or i, (count[what] or 0) + 1
    if what:find("^write") then
      at.lastWrite = i
      assert(not at.corrected and not at.open, name .. ": a write came too late")
    end
  end
  for _, table in ipairs({ "playerskins", "player_outfits", "management_outfits" }) do
    assert(at["write " .. table], name .. ": nothing was written in " .. table)
    assert(at.close and at.close < at["write " .. table], name .. ": saves were not closed before writing " .. table)
  end
  same(count.corrected, 1, name .. ": clothesCorrected")
  same(count.open, 1, name .. ": saves open once")
  assert(at.lastWrite < at.corrected and at.corrected < at.open, name .. ": wrong order")
  assert(server.canSave(), name .. ": saves stay blocked")
end

local ran = {} -- the commands that ran
local server

local function command(player, name, ...)
  ran[name] = true
  return server.command(player, name, ...)
end
-- A command that changes nothing answers the same to the console and to a player.
local function both(name, ...)
  local before = db.dump()
  local console = command(0, name, ...)
  local reply = command(ADMIN, name, ...)
  same((console:gsub("%[wardlock%] ", "")), reply, name .. ": console and player")
  same(db.dump(), before, name .. " changes nothing")
  return reply
end

-- 1. Start: the tables are created, saves are blocked, the first list is accepted and saves open.
server = boot(db)
for _, name in ipairs({ "lists", "garments", "pauses", "backups", "corrections", "kept_garments" }) do
  assert(db.created["wardlock_" .. name], "table not created: " .. name)
end
local allowed, reason = server.canSave()
same(allowed, false, "saves after a start")
has(reason, "has not been checked")
has(command(0, "packs"), "is not ready yet")
server.load(ADMIN)
server.answer(ADMIN, first)
same(server.wardlock.registry.current, 1, "the first list")
assert(server.canSave(), "saves open after the first list")
has(server.console(), "clothing list 1 ready")
assert(server.ranges[ADMIN] and server.ranges[ADMIN][1], "the player gets the ranges")
wearing(52, "first list")

-- 2. The clothing changed with a restart. Two players who are not administrators have to send the same list.
server = boot(db)
same(server.canSave(), false, "saves after a restart")
server.load(SECOND)
server.answer(SECOND, moved)
has(server.console(), "another client has to send the same one")
same(server.wardlock.registry.current, 1, "one player is not enough")
wearing(52, "not confirmed yet")
local from, started = #server.timeline, server.clock()
db.failClothes = true -- one record fails, so the correction tries again after a wait
server.load(THIRD)
server.answer(THIRD, moved)
same(server.wardlock.registry.current, 2, "the moved list")
corrected(server, from, "restart")
assert(server.clock() - started >= 2000 and not db.failClothes, "one transaction failed")
has(server.console(), "saved clothes, from list 1 to 2")
wearing(72, "moved list")
has(server.saved["reports/config.txt"], "52 -> 72", "the configuration is checked with the new list")
local preset, problems = server.exports.convertPreset({ components = jackets(52) }, { model = M })
same(#problems, 0, "preset problems")
same(preset.components[1].drawable, 72, "a preset of list 1")

-- The clothing changed without a restart.
server.load(ADMIN)
same(#server.asked, 2, "a player who loads later is not asked")
from = #server.timeline
has(command(ADMIN, "list"), "reading the clothing list again")
server.answer(ADMIN, later)
same(server.wardlock.registry.current, 3, "the later list")
corrected(server, from, "wardlock list")
wearing(77, "later list")

-- 3. The commands, with a paused pack. A player saved a garment of `dlc` with the numbers of list 3.
clothes = db.tables
clothes.player_outfits[3] = { id = 3, citizenid = "NEW", model = M, components = outfit(48), props = "[]" }
has(command(0, "list"), "reading the clothing list again")
server.answer(ADMIN, grown)
same(server.wardlock.registry.current, 4, "the grown list")
wearing(77, "a paused pack keeps its numbers")
same(db.tables.player_outfits[3].components, outfit(50), "the other packs are corrected")
same(server.canSave({ player = "XYZ" }), false, "a player with a paused garment")
assert(server.canSave({ player = "NEW" }), "a player without paused garments")

has(both("status"), "clothing list 4. New presets use this number")
has(both("status"), "saves of illenium-appearance 5.x: open, but some packs are paused")
has(both("status"), "paused packs: 1")
has(both("packs"), M .. " my_pack: PAUSED since list 4")
has(both("confirm"), "write: wardlock confirm male|female pack")
local question = both("confirm", "male", "my_pack")
has(question, "This cannot be undone")
has(question, "wardlock confirm male my_pack yes")
same(server.wardlock.registry.current, 4, "confirm without yes")

local beforeConfirm = db.dump()
local snapshot = { db.tables.playerskins[1].skin, db.tables.player_outfits[1].components,
  db.tables.management_outfits[1].components }
from = #server.timeline
server.saved, server.ranges = {}, {}
local answer = command(ADMIN, "confirm", "male", "my_pack", "yes")
has(answer, M .. " my_pack confirmed: clothing list 5, 24 new garments")
has(answer, "saves: open")
assert(db.dump() ~= beforeConfirm)
corrected(server, from, "confirm")
wearing(79, "confirmed pack")
has(server.saved["reports/config.txt"], "52 -> 79", "confirm checks the configuration again")
assert(server.ranges[ADMIN] and server.ranges[ADMIN][5], "confirm sends the new ranges")
assert(server.canSave({ player = "XYZ" }), "no pack is paused now")
has(both("packs"), "no pack is paused")

local status = both("status")
has(status, "paused packs: 0")
has(status, "last correction: illenium-5-4-5, from list 4 to 5, 2026-01-01 10:00, finished, 3 records")
local listing = both("undo")
has(listing, "illenium-5-4-5: from list 4 to 5, 2026-01-01 10:00, 3 records")
has(listing, "To undo one")
has(both("undo", "illenium-5-9-9"), "it was not undone: this correction cannot be undone")
assert(server.canSave(), "a wrong name does not block saves")
has(both("config"), "52 -> 79")
has(both("open"), "the saves are already open")
has(both("migrate"), "saves: open")
local help = both("nonsense")
for _, item in ipairs(server.wardlock.Commands.new({})) do
  has(help, "wardlock " .. item.name .. ": " .. item.help, "help")
end

answer = command(0, "undo", "illenium-5-4-5")
has(answer, "3 records are as they were before. 0 changed later")
same(db.tables.playerskins[1].skin, snapshot[1], "undo, playerskins")
same(db.tables.player_outfits[1].components, snapshot[2], "undo, player_outfits")
same(db.tables.management_outfits[1].components, snapshot[3], "undo, management_outfits")
same(server.canSave(), false, "saves after undo")

local untouched = db.dump()
answer = command(ADMIN, "dryrun")
has(answer, "dry run, nothing was changed")
has(answer, "Each garment is in reports/dry-run.txt")
same(db.dump(), untouched, "dryrun writes nothing to the tables")
has(server.saved["reports/dry-run.txt"], "Dry run: nothing was changed")
has(server.saved["reports/dry-run.txt"],
  "changed: mp_m_freemode_01 component 11, number 77 of list 3 becomes 79, 3 times, for example playerskins 1")
same(server.canSave(), false, "dryrun does not open saves")

local warning = both("open")
has(warning, "WARNING")
has(warning, "wardlock open yes")
same(server.canSave(), false, "open without yes")
has(command(ADMIN, "open", "yes"), "saves opened by hand")
assert(server.canSave(), "open yes")

from = #server.timeline
-- migrate has to close them again before it writes.
answer = command(0, "migrate")
has(answer, "correcting the saved clothes")
has(answer, "saves: open")
corrected(server, from, "migrate")
wearing(79, "migrate")

-- Old copies. The ones of the last correction stay.
local copies = both("backups")
local old = copies:match("(illenium%-5%-%d+%-%d+): [^\n]* Can be deleted")
assert(old, copies)
has(copies, "illenium-5-4-5: from list 4 to 5, 2026-01-01 10:00, 7 copies. Needed: undoing the last correction")
has(both("backups", "illenium-5-4-5", "yes"), "cannot be deleted")
has(both("backups", old), "wardlock backups " .. old .. " yes")
local wornBefore = db.tables.playerskins[1].skin
has(command(ADMIN, "backups", old, "yes"), "copies of " .. old .. " were deleted")
assert(not both("backups"):find(old .. ":", 1, true), "the deleted ones are not shown")
same(db.tables.playerskins[1].skin, wornBefore, "the clothes do not change")
assert(server.canSave(), "the saves stay open")

for _, item in ipairs(server.wardlock.Commands.new({})) do
  assert(ran[item.name], "this command has no test: " .. item.name)
end
assert(ran.nonsense)

-- 4. A client cannot read the list: the next one is asked. A client that does not answer too.
server = boot(db)
server.load(SECOND)
server.load(THIRD)
same(#server.asked, 1, "one player at a time")
server.send(SECOND, "wardlock:server:listFailed", server.asked[1].token)
has(server.console(), "the list of player 2 was not used: the client could not read it")
same(server.asked[#server.asked].player, THIRD, "the next player")
same(server.canSave(), false, "saves without a list")
server.advance(190000)
has(server.console(), "the list of player 3 was not used: it took too long")
same(server.asked[#server.asked].player, SECOND, "after a timeout")
same(server.canSave(), false, "saves without a list")
server.answer(SECOND, grown)
assert(server.canSave(), "saves open when a list arrives")

-- 5. The database cannot be read: it says why, nobody is asked, and saves stay blocked.
db.broken = true
server = boot(db)
server.load(ADMIN)
server.advance(60000)
has(server.console(), "stopped: the database could not be read: database read failed")
same(#server.asked, 0, "nobody is asked")
has(command(0, "status"), "the garment registry is not ready. Saves: blocked")
has(command(ADMIN, "list"), "the garment registry is not ready")
has(command(0, "packs"), "is not ready yet")
same(server.canSave(), false, "saves without a database")

-- 6. The fingerprints of the files of `my_pack`, for its first two male jackets.
db = newDatabase()
db.tables.playerskins[1] = { id = 1, citizenid = "ABC", model = M, skin = skin(52) }
running = { "no_stream", "clothes" }
local function jacket(index, model, texture, resource)
  local path = ("%s/stream/male/%s_my_pack^jbib_"):format(resource or "clothes", M)
  disk[("%s%03d_u.ydd"):format(path, index)] = model
  disk[("%sdiff_%03d_a_uni.ytd"):format(path, index)] = texture
end
jacket(0, "model 0", "texture 0")
jacket(1, "model 1", "texture 1")
jacket(2, "model 2", "texture 2", "stopped_pack")
local function fingerprint(index)
  local registry = server.wardlock.registry
  for _, row in ipairs(db.tables.wardlock_fingerprints) do
    if row.id == registry:idAt(1, M, "component", 11, "my_pack", index) then return row.model .. " " .. row.textures end
  end
end
local function start(list)
  db.fingerprints = 0
  server = boot(db)
  server.load(ADMIN)
  server.answer(ADMIN, list)
  assert(server.canSave(), server.console())
end
start(first)
has(server.console(), "files of the packs: 2 garments recognized, 2 new or changed, 0 without all their files")
local stored = { fingerprint(0), fingerprint(1) }
assert(stored[1] and stored[2] and stored[1] ~= stored[2], "each garment has its own")
same(fingerprint(2), nil, "a stopped pack")

-- Another pack moved the numbers, and the files are the same: nothing is written.
start(moved)
has(server.console(), "2 garments recognized, 0 new or changed")
same(db.fingerprints, 0, "the same files")
same(server.saved["fingerprints.json"], nil, "the cache has not changed")

-- Only the garment that was edited changes. The database fails once, and the clothes do not wait for it.
jacket(1, "model 1", "another texture")
db.failFingerprints = true
start(later)
has(server.console(), "the fingerprints of the garments were not stored: fingerprints failed")
same(db.tables.playerskins[1].skin, skin(77), "corrected without the fingerprints")
same(fingerprint(1), stored[2], "nothing was stored")
db.failFingerprints = false
start(later)
same(db.fingerprints, 1, "only the edited one")
same(fingerprint(0), stored[1], "the other one")
assert(fingerprint(1) ~= stored[2], "the edited one")

-- A paused pack keeps the ones of before, until it is confirmed.
stored[2] = fingerprint(1)
jacket(1, "model 1", "one more texture")
start(grown)
same(fingerprint(1), stored[2], "a paused pack")
has(server.command(0, "confirm", "male", "my_pack", "yes"), "my_pack confirmed")
server.advance()
assert(fingerprint(1) ~= stored[2], "a confirmed pack")

-- New files that the game has not loaded: nothing of the pack is stored until the next start.
stored[2] = fingerprint(1)
jacket(1, "the model of another jacket", "its texture")
jacket(90, "model 90", "texture 90")
has(server.command(0, "list"), "reading the clothing list again")
server.answer(ADMIN, grown)
has(server.console(), "that the game has not loaded, so their fingerprints are not stored. Restart the server: "
  .. M .. " my_pack")
same(fingerprint(1), stored[2], "files that the game has not loaded")
for path in pairs(disk) do if path:find("090", 1, true) then disk[path] = nil end end

-- The scan fails.
db.failScan = true
start(grown)
has(server.console(), "the fingerprints of the garments were not stored: scan failed")
db.failScan = false

-- A file that cannot be read does not stop the others.
disk["clothes/stream/male/" .. M .. "_my_pack^jbib_001_u.ydd"] = false
start(grown)
has(server.console(), "1 files or folders of the packs could not be read, for example @clothes/stream/male/")
has(server.console(), "1 garments recognized, 0 new or changed, 1 without all their files")

-- The clothes and the saves do not wait for a slow disk. A pack that is confirmed meanwhile is read when it ends.
db = newDatabase()
db.tables.playerskins[1] = { id = 1, citizenid = "ABC", model = M, skin = skin(52) }
disk = {}
jacket(1, "model 1", "texture 1")
start(first)
slow, db.files = 60000, nil
start(moved)
same(db.tables.playerskins[1].skin, skin(72), "corrected before the files are read")
local function reads() return select(2, server.console():gsub("files of the packs", "")) end
same(reads(), 0, "still reading")
server.command(0, "list")
server.answer(ADMIN, grown)
has(server.command(0, "confirm", "male", "my_pack", "yes"), "my_pack confirmed")
same(reads(), 0, "only one scan at a time")
server.advance(60000)
same(reads(), 2, "it reads the files again when it ends")

same(#db.unknown, 0, "unknown queries: " .. tostring(db.unknown[1]))
print("server: ok")
