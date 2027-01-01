-- luacheck: ignore 1
-- The automatic correction, with a fake Correction: when it runs, and when players can save.
Wardlock = {}
dofile("server/automatic.lua")
dofile("server/saves.lua")
local Saves = Wardlock.Saves

local function same(got, want, name)
  assert(got == want, ("%s: got %s, want %s"):format(name or "", tostring(got), tostring(want)))
end

local world, automatic
local function result(changes)
  local report = {
    from = 1, to = world.registry.current, finished = true, problems = {},
    records = { read = 9, changed = 0, unchanged = 9, already = 0, skipped = 0, failed = 0 },
    garments = { converted = 0, right = 9, missing = 0, paused = 0, uncertain = 0 },
  }
  for key, value in pairs(changes or {}) do
    if type(value) == "table" and key ~= "problems" then
      for name, number in pairs(value) do report[key][name] = number end
    else
      report[key] = value
    end
  end
  return report
end
Wardlock.Correction = {
  pending = function(_, version, current)
    if world.broken then error("no connection") end
    same(version, world.version)
    return world.corrected ~= current and {} or nil
  end,
  run = function(deps, options)
    assert(deps.db and deps.json and #deps.configErrors == 0)
    same(options.version, world.version)
    if options.dryRun then return world.dryRun() end
    assert(not world.locked, "a correction waits for the dry run")
    world.runs = world.runs + 1
    if world.version == 5 then assert(not Saves.canSave({}), "saves are blocked during the correction") end
    local report, reason = world.answers[math.min(world.runs, #world.answers)]()
    if report and report.finished then world.corrected = report.to end
    return report, reason
  end,
  pausedPlayers = function() return { "XYZ" } end,
  system = function(version) return { numbers = version == 6 and 5 or version } end,
}
local function start(answers, version)
  world = { version = version or 5, runs = 0, out = {}, events = 0, waited = 0, answers = answers, paused = {},
    registry = { current = 2, list = function() return { peds = {} } end,
      paused = function() return world.paused end } }
  Wardlock.registry = world.registry
  Saves.close("the start")
  automatic = Wardlock.Automatic.new({
    db = {}, json = {}, registry = world.registry, saves = Saves,
    version = function() return world.version, "no clothing resource" end,
    corrected = function()
      world.events = world.events + 1
      assert(not Saves.canSave({}), "it is said before saves open")
    end,
    wait = function(time) world.waited = world.waited + time end,
    log = function(text) world.out[#world.out + 1] = text end,
  })
end
local function has(text) return table.concat(world.out, "\n"):find(text, 1, true) ~= nil end

-- Nothing is left to correct, as in a restart without changes: saves open, and nobody is told.
start({})
world.corrected = 2
automatic:run()
same(Saves.canSave({}), true)
same(world.runs + world.events + #world.out, 0)

-- It corrects, says it, and opens.
start({ function() return result({ records = { changed = 4 },
  garments = { converted = 5, missing = 3, paused = 2, uncertain = 1 },
  problems = { { record = "users a", reason = "it cannot be read" }, { record = "users b", reason = "other ped" } } })
end })
automatic:run()
same(Saves.canSave({}), true)
same(world.runs, 1)
same(world.events, 1)
same(world.out[1], "saved clothes, from list 1 to 2: 4 records changed of 9. Garments: 5 corrected. These keep their "
  .. "number: 3 that are not on the server, 2 of paused packs, 1 not understood\n  users a: it cannot be read")
automatic:run() -- the same list again
same(world.runs, 1)
same(world.events, 1)

-- They were open, and a pack is confirmed: they close during the correction, which checks it.
world.registry.current = 3
automatic:run()
same(world.runs, 2)
same(Saves.canSave({}), true)

-- If nothing changed, nobody has to load the clothes again.
start({ result })
automatic:run()
same(world.events, 0)
same(Saves.canSave({}), true)
-- What was changed before the server stopped counts.
start({ function() return result({ records = { already = 1 } }) end })
automatic:run()
same(world.events, 1)

-- A record that fails is tried again. After three times, saves stay blocked and the console says why.
local function failed() return result({ finished = false, records = { failed = 1, changed = 1 } }) end
start({ failed, result })
automatic:run()
same(world.runs, 2)
same(world.waited, 2000)
same(world.events, 1, "the first try changed records")
same(Saves.canSave({}), true)
start({ failed })
automatic:run()
same(world.runs, 3)
same(world.waited, 4000)
same(world.events, 0)
same(select(2, Saves.canSave({})), "1 records could not be changed")
assert(has("Run `wardlock list` to try again"))
world.answers = { result }
automatic:run()
same(Saves.canSave({}), true)
same(world.events, 1, "what the failed one changed is said when it ends")

-- It cannot start, the database fails, or the clothing resource is not found.
start({ function() return nil, "another correction is running" end })
automatic:run()
same(world.runs, 1)
same(select(2, Saves.canSave({})), "another correction is running")
start({ result })
world.broken = true
automatic:run()
same(Saves.canSave({}), false)
assert(has("no connection"))
world.broken = nil
automatic:run()
same(Saves.canSave({}), true, "an error does not stop the next one")
start({ result })
world.version = nil
automatic:run()
same(select(2, Saves.canSave({})), "no clothing resource")
same(world.runs, 0)

-- Another list is accepted during the correction: it starts again, and saves only open after the last one.
start({ function()
  world.registry.current = 3
  automatic:run()
  return result({ finished = false, stopped = "the clothing changed again", records = { changed = 2 } })
end, result })
automatic:run()
same(world.runs, 2)
same(world.corrected, 3)
same(world.events, 1)
same(world.waited, 0)
same(Saves.canSave({}), true)
assert(not has("not corrected"), "it is not an error")
-- Another list is being saved when it ends: it does not open them.
start({ function() world.registry.saving = true return result() end })
automatic:run()
same(Saves.canSave({}), false)
start({})
world.corrected, world.registry.saving = 2, true
automatic:run()
same(Saves.canSave({}), false)

-- Paused packs: only their collections and players stay blocked on 5.x, and nobody on 6.x.
start({ result })
world.paused = { { ped = "mp_m_freemode_01", collection = "sick", differences = {} } }
automatic:run()
same(select(2, Saves.canSave({})), "some packs are paused")
same(Saves.canSave({ player = "XYZ" }), false)
same(Saves.canSave({ player = "ABC" }), true)
start({ result }, 6)
world.paused = { { ped = "mp_m_freemode_01", collection = "sick", differences = {} } }
automatic:run()
same(Saves.canSave({ player = "XYZ" }), true)
-- A paused pack that is not on the server blocks nobody.
start({ result })
world.paused = { { ped = "mp_m_freemode_01", collection = "sick" } }
automatic:run()
same(Saves.canSave({ player = "XYZ" }), true)

-- Many problems do not fill the console.
start({ function()
  local problems = {}
  for i = 1, 12 do problems[i] = { record = "users " .. i, reason = "other format" } end
  return result({ problems = problems })
end })
automatic:run()
same(select(2, world.out[1]:gsub("\n", "")), 11)
assert(has("  and 2 more"))

-- Undoing leaves the saves blocked, and it does not correct them again by itself.
start({ result })
local answer, during = { restored = 1 }, nil
Wardlock.Undo = { list = function()
  assert(automatic.busy)
  if world.broken then error("no connection", 0) end
  if world.listing then world.listing() end
  return { { run = "illenium-5-1-3" }, { run = "illenium-5-1-2" } }
end, run = function(_, run)
  same(run, "illenium-5-1-2")
  assert(not Saves.canSave({}), "saves are blocked while it is undone")
  same(select(2, automatic:undo(run)), Wardlock.Automatic.BUSY)
  same(select(2, automatic:dryRun()), Wardlock.Automatic.BUSY)
  if during then during() end
  return answer, not answer and "no connection" or nil
end }
automatic:run()
same(Saves.canSave({}), true)
local before = world.runs
same(automatic:undo("illenium-5-1-2"), answer)
same(select(2, Saves.canSave({})), "the last correction was undone")
same(world.runs, before)
answer = nil
same(select(2, automatic:undo("illenium-5-1-2")), "no connection")
same(select(2, Saves.canSave({})), "a correction could not be undone: no connection")
-- Another list is accepted in the meantime: its clothes are corrected when it ends.
during = function() world.registry.current = 3 automatic:run() end
automatic:undo("illenium-5-1-2")
same(world.runs, before + 1)
same(Saves.canSave({}), true)
world.registry.saving = true
same(select(2, automatic:undo("illenium-5-1-2")), Wardlock.Automatic.BUSY)

-- With a wrong name nothing is undone, so saves stay as they were: open, or blocked for the same reason.
start({ result })
automatic:run()
for _, reason in ipairs({ false, "a reason" }) do
  if reason then Saves.close(reason) end
  local allowed, note = Saves.canSave({})
  same(select(2, automatic:undo("yes")), "this correction cannot be undone")
  world.broken = true
  same(select(2, automatic:undo("illenium-5-1-2")), "no connection")
  world.broken = nil
  same(Saves.canSave({}), allowed)
  same(select(2, Saves.canSave({})), note)
  same(automatic.busy, false)
end
-- A list accepted while the name is checked is still corrected.
before = world.runs
world.listing = function() world.registry.current = 3 Saves.close("a new list") automatic:run() end
automatic:undo("yes")
same(world.runs, before + 1)
same(Saves.canSave({}), true)

-- The same with a right name: it is corrected after the undo.
answer, during = { restored = 1 }, nil
world.listing = function() world.registry.current = 4 automatic:run() end
same(automatic:undo("illenium-5-1-2"), answer)
same(world.runs, before + 2)
same(Saves.canSave({}), true)

-- A correction asked for during a dry run runs when it ends, and opens the saves.
start({ result })
world.dryRun = function()
  world.locked = true
  automatic:run()
  same(world.runs, 0)
  world.locked = false
  return "the report"
end
same(automatic:dryRun(), "the report")
same(world.runs, 1)
same(Saves.canSave({}), true)
-- Without one, a dry run changes nothing, also if it fails.
start({ result })
world.dryRun = function() return "the report" end
same(automatic:dryRun(), "the report")
world.dryRun = function() error("no connection", 0) end
same(select(2, automatic:dryRun()), "no connection")
same(automatic.busy, false)
world.version = nil
same(select(2, automatic:dryRun()), "no clothing resource")
same(world.runs, 0)
same(select(2, Saves.canSave({})), "the start")

print("automatic: ok")
