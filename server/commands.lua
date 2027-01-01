-- What each administrator command does. See docs/commands.md. No natives: the caller gives the functions in `deps`,
-- registers `wardlock` as restricted, and says who can see the suggestions.
local Commands = {}
Wardlock.Commands = Commands

local Packs = Wardlock.Packs
local MAX_LINES = 5000 -- of the report of a dry run
local NOT_READY = "the clothing list of this start is not ready yet. It needs a player who has loaded"

local function savesText(saves)
  local allowed, note = saves.canSave({})
  if not allowed then return "blocked: " .. note end
  return note and "open, but " .. note or "open"
end

local function dryRunText(report)
  local lines = { "Dry run: nothing was changed. " .. Wardlock.Automatic.summary(report), "" }
  for i, garment in ipairs(report.list) do
    if i > MAX_LINES then
      lines[#lines + 1] = ("and %d more"):format(#report.list - MAX_LINES)
      break
    end
    lines[#lines + 1] = ("%s: %s %s %s, number %s of list %d%s, %d times, for example %s"):format(garment.status,
      garment.ped, garment.kind, tostring(garment.slot), tostring(garment.number), garment.list,
      garment.to and (" becomes %d"):format(garment.to) or "", garment.count, garment.example)
  end
  return table.concat(lines, "\n")
end

-- deps: registry() and automatic(), nil until the database is read, isReady(), saves, db,
-- readList(player) returns how many players can be asked, reportConfig(), listChanged() after a new list, and
-- save(name, text) writes a report and returns its path or nil.
-- Returns the subcommands: { name, help, params, run(args, reply, player) }. `run` waits, so it needs a thread.
function Commands.new(deps)
  local list = {}
  local function add(name, help, params, run)
    list[#list + 1] = { name = name, help = help, params = params, run = run }
  end
  -- Most commands need the list of this start: with an older one, right numbers could look wrong.
  local function whenReady(run)
    return function(args, reply, player)
      if not deps.isReady() then return reply(NOT_READY) end
      return run(args, reply, player)
    end
  end

  -- A chat shows about 5 suggestions at a time, so the most useful ones go first.
  add("status", "Show the clothing list, the saves and the last correction", {}, function(_, reply)
    local registry = deps.registry()
    if not registry then return reply("the garment registry is not ready. Saves: " .. savesText(deps.saves)) end
    local lines = { registry.current == 0 and "there is no clothing list yet"
      or ("clothing list %d%s. New presets use this number"):format(registry.current,
        deps.isReady() and "" or ", from before this start") }
    lines[2] = "saves of illenium-appearance 5.x and qb-clothing: " .. savesText(deps.saves)
    local paused = #registry:paused()
    lines[3] = ("paused packs: %d%s"):format(paused, paused > 0 and ". See wardlock packs" or "")
    local last = Wardlock.Undo.list(deps.db)[1]
    lines[4] = last and ("last correction: %s, from list %d to %d, %s, %s, %d records"):format(last.run, last.from,
      last.to, last.date, last.finished and "finished" or "NOT finished", last.records)
      or "last correction: none that can be undone"
    reply(table.concat(lines, "\n"))
  end)

  add("packs", "Show the paused packs and what changed in them", {}, whenReady(function(_, reply)
    reply(Packs.text({ resumed = {}, removed = {}, added = {} }, deps.registry():paused()) or "no pack is paused")
  end))

  add("confirm", "Confirm that the garments of a paused pack did not move", {
    { name = "ped", help = "male or female" },
    { name = "pack", help = "Its name, as wardlock packs shows it" },
    { name = "yes", help = "Write yes to confirm. Without it, it only shows what changed" },
  }, whenReady(function(args, reply)
    local ped, name = Packs.PEDS[(args[1] or ""):lower()], (args[2] or ""):lower()
    if not ped or name == "" then return reply("write: wardlock confirm male|female pack") end
    if name == Packs.BASE_GAME then name = "" end
    local pack
    for _, other in ipairs(deps.registry():paused()) do
      if other.ped == ped and other.collection:lower() == name then pack = other end
    end
    if not pack then return reply("this pack is not paused. See wardlock packs") end
    if not pack.differences then return reply("this pack is not on the server now") end
    if args[3] ~= "yes" then
      return reply(("%s\nThis cannot be undone. If you are sure: %s yes"):format(
        Packs.text({ resumed = {}, removed = {}, added = {} }, { pack }),
        Packs.confirmCommand(pack.ped, pack.collection)))
    end
    if deps.automatic().busy then return reply(Wardlock.Automatic.BUSY) end
    deps.saves.close("a pack was confirmed, and the saved clothes are not corrected yet")
    local ok, number, added = pcall(function() return deps.registry():confirm(pack.ped, pack.collection) end)
    if ok and number then
      reply(("%s confirmed: clothing list %d, %d new garments. Correcting the saved clothes"):format(
        Packs.name(pack.ped, pack.collection), number, added))
      deps.listChanged()
    else
      reply("the pack was not confirmed: " .. tostring(ok and added or number))
    end
    deps.automatic():run() -- also opens the saves again if it was not confirmed
    reply("saves: " .. savesText(deps.saves))
  end))

  add("undo", "Undo the last correction of the saved clothes", {
    { name = "correction", help = "Its name. Without it, it only shows the ones that can be undone" },
  }, whenReady(function(args, reply)
    if not args[1] then
      local lines = {}
      for i, correction in ipairs(Wardlock.Undo.list(deps.db)) do
        lines[i] = ("%s: from list %d to %d, %s, %d records%s"):format(correction.run, correction.from, correction.to,
          correction.date, correction.records, correction.finished and "" or ", not finished")
      end
      if #lines == 0 then return reply("there is nothing to undo") end
      lines[#lines + 1] = "To undo one, and the ones above it: wardlock undo and its name. Then nobody can save "
        .. "clothes on illenium-appearance 5.x and qb-clothing until they are corrected again: with wardlock "
        .. "migrate, list or confirm, or in the next start."
      return reply(table.concat(lines, "\n"))
    end
    reply("undoing the correction. It can take some minutes")
    local result, reason = deps.automatic():undo(args[1])
    if not result then
      return reply(("it was not undone: %s\nsaves: %s"):format(tostring(reason), savesText(deps.saves)))
    end
    reply(("%d records are as they were before. %d changed later, and were not touched.\n"
      .. "On illenium-appearance 5.x and qb-clothing nobody can save clothes until they are corrected again.\n"
      .. "wardlock migrate, list and confirm correct them right away, and so does the next start. To avoid it, first "
      .. "put back the clothing packs of before, and restart the server"):format(
      result.restored, result.kept))
  end))

  add("migrate", "Correct the saved clothes now, if something is left", {}, whenReady(function(_, reply)
    if deps.automatic().busy then return reply(Wardlock.Automatic.BUSY) end
    reply("correcting the saved clothes. The details are in the server console")
    deps.automatic():run()
    reply("saves: " .. savesText(deps.saves))
  end))

  add("dryrun", "Show what a correction would change, without changing it", {}, whenReady(function(_, reply)
    local report, reason = deps.automatic():dryRun()
    if not report then return reply(tostring(reason)) end
    local path = deps.save("dry-run.txt", dryRunText(report))
    reply(("dry run, nothing was changed. %s\n%s"):format(Wardlock.Automatic.summary(report),
      path and "Each garment is in " .. path or "the report could not be saved"))
  end))

  add("list", "Read the clothing of the server again", {}, function(_, reply, player)
    if not deps.registry() then return reply("the garment registry is not ready") end
    reply("reading the clothing list again. The result is in the server console")
    if deps.readList(player) == 0 then reply("it will start when a player has loaded") end
  end)

  add("config", "Check the garment numbers of the blacklist and the whitelist again", {}, whenReady(function(_, reply)
    reply(deps.reportConfig())
  end))

  add("backups", "Show the backup copies, and delete the ones of an old correction", {
    { name = "correction", help = "Its name. Without it, it only shows the ones that have copies" },
    { name = "yes", help = "Write yes to delete them. Without it, it only explains what is lost" },
  }, function(args, reply)
    if not deps.registry() then return reply("the garment registry is not ready") end
    local corrections, lines = Wardlock.Undo.copies(deps.db), {}
    if #corrections == 0 then return reply("there are no backup copies") end
    for i, correction in ipairs(corrections) do
      if correction.run == args[1] then
        if correction.reason then
          return reply(("the copies of %s cannot be deleted: %s"):format(correction.run, correction.reason))
        end
        if args[2] ~= "yes" then
          return reply(("this deletes the %d copies of %s, with the clothes of before. They cannot be recovered. "
            .. "If you are sure: wardlock backups %s yes"):format(correction.copies, correction.run, correction.run))
        end
        local deleted, reason = Wardlock.Undo.deleteCopies(deps.db, correction.run)
        if not deleted then return reply("the copies were not deleted: " .. tostring(reason)) end
        return reply(("%d copies of %s were deleted"):format(deleted, correction.run))
      end
      lines[i] = ("%s: from list %d to %d, %s%s, %d copies. %s"):format(correction.run, correction.from, correction.to,
        correction.date, correction.finished and "" or ", not finished", correction.copies,
        correction.reason and "Needed: " .. correction.reason or "Can be deleted")
    end
    if args[1] then return reply("there are no copies with this name. See wardlock backups") end
    lines[#lines + 1] = "To delete the ones of a correction: wardlock backups and its name"
    reply(table.concat(lines, "\n"))
  end)

  add("open", "Let players save clothes although they are not corrected", {
    { name = "yes", help = "Write yes to open. Without it, it only explains the risk" },
  }, function(args, reply)
    local automatic = deps.automatic()
    if automatic and automatic.busy then return reply(Wardlock.Automatic.BUSY) end
    local _, note = deps.saves.canSave({})
    if not note then return reply("the saves are already open") end
    if args[1] ~= "yes" then
      return reply(("saves: %s\nWARNING: if you open them, clothes saved now can become other garments later, and "
        .. "wardlock cannot fix them. If you are sure: wardlock open yes"):format(savesText(deps.saves)))
    end
    deps.saves.open()
    reply("saves opened by hand, until the next clothing list or restart. Clothes saved now can become other garments")
  end)

  return list
end

-- Runs `wardlock <subcommand> ...`. Without a known subcommand, it shows all of them.
function Commands.run(list, args, reply, player)
  local name = (args[1] or ""):lower()
  for _, command in ipairs(list) do
    if command.name == name then return command.run({ table.unpack(args, 2) }, reply, player) end
  end
  local lines = {}
  for i, command in ipairs(list) do lines[i] = ("wardlock %s: %s"):format(command.name, command.help) end
  reply(table.concat(lines, "\n"))
end

-- The suggestions for a chat: { name, help, params }. The first one names every subcommand, because not all fit.
function Commands.suggestions(list)
  local names, result = {}, {}
  for i, command in ipairs(list) do
    names[i] = command.name
    result[i + 1] = { name = "wardlock " .. command.name, help = command.help, params = command.params }
  end
  result[1] = { name = "wardlock", help = "Commands of dadi-wardlock",
    params = { { name = "command", help = table.concat(names, ", ") } } }
  return result
end
