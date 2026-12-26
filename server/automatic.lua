-- Corrects the saved clothes each time a clothing list is accepted, and then lets players save again.
-- See "Automatic correction" in docs/correction.md. No natives: the caller gives the functions in `deps`.
local Automatic = {}
Automatic.__index = Automatic
Wardlock.Automatic = Automatic

local TRIES = 3 -- for records that failed, or that something else saved in the meantime
local BETWEEN = 2000 -- milliseconds between two tries
local MAX_PROBLEMS = 10 -- records that are printed

-- deps: db, registry, json, saves (Wardlock.Saves), version() returns 5, 6, or nil and the reason,
-- corrected() is called when saved clothes changed, before saves open, wait(milliseconds) and log(message).
function Automatic.new(deps)
  return setmetatable({ deps = deps }, Automatic)
end

local function block(self, reason)
  self.deps.saves.close(reason)
  self.deps.log(("the saved clothes are not corrected: %s. On illenium-appearance 5.x nothing can be saved until they "
    .. "are. Run `wardlock_list` to try again"):format(reason))
end

local function summary(report)
  local garments, records = report.garments, report.records
  local lines = { ("saved clothes, from list %d to %d: %d records changed of %d. Garments: %d corrected. These keep "
    .. "their number: %d that are not on the server, %d of paused packs, %d not understood"):format(report.from,
    report.to, records.changed + records.already, records.read, garments.converted, garments.missing, garments.paused,
    garments.uncertain) }
  local problems = 0
  for _, problem in ipairs(report.problems) do
    if problem.reason ~= "other ped" then -- animals and other peds have no clothes to correct
      problems = problems + 1
      if problems <= MAX_PROBLEMS then lines[#lines + 1] = ("  %s: %s"):format(problem.record, problem.reason) end
    end
  end
  if problems > MAX_PROBLEMS then lines[#lines + 1] = ("  and %d more"):format(problems - MAX_PROBLEMS) end
  return table.concat(lines, "\n")
end

-- Returns true if everything was corrected, or false and the reason.
local function correct(self, version)
  local deps, report = self.deps, nil
  for try = 1, TRIES do
    local reason
    report, reason = Wardlock.Correction.run(
      { db = deps.db, registry = deps.registry, json = deps.json, configErrors = {} }, { version = version })
    if not report then return false, reason end
    self.changed = self.changed or report.records.changed + report.records.already > 0
    if report.finished or report.stopped then break end
    if try < TRIES then deps.wait(BETWEEN) end
  end
  deps.log(summary(report))
  if report.finished then return true end
  return false, report.stopped or ("%d records could not be changed"):format(
    report.records.failed + report.records.skipped)
end

local function open(self, version)
  local collections = {}
  if version == 5 then -- 6.x saves the collection of each garment, so a paused pack does not mix lists
    for _, pack in ipairs(self.deps.registry:paused()) do
      -- Without differences, the pack is not on the server, and it blocks nobody, like any other removed pack.
      if pack.differences then collections[#collections + 1] = pack.collection end
    end
  end
  if #collections == 0 then return self.deps.saves.open() end
  self.deps.saves.open({ collections = collections,
    players = Wardlock.Correction.pausedPlayers(self.deps.db, self.deps.registry) })
end

local function pass(self)
  local deps = self.deps
  local registry, version, reason = deps.registry, deps.version()
  if not version then return block(self, reason) end

  local current = registry.current
  if Wardlock.Correction.pending(deps.db, version, current) then
    deps.saves.close("the saved clothes are being corrected")
    local done
    done, reason = correct(self, version)
    -- Another list was accepted: it calls run() too.
    if registry.saving or registry.current ~= current then return end
    if not done then return block(self, reason) end
  end
  if self.changed then
    deps.corrected()
    self.changed = false
  end
  -- Only one list can be the right one. If another one is being saved, it opens them when it is corrected.
  if not registry.saving and registry.current == current then open(self, version) end
end

-- Corrects what is left and opens the saves, or leaves them blocked and says why. It waits, so it must run in a
-- thread. If it is already running, it starts again when it ends.
function Automatic:run()
  self.again = true
  if self.busy then return end
  self.busy = true
  while self.again do
    self.again = false
    local ok, reason = pcall(pass, self)
    if not ok then block(self, tostring(reason)) end
  end
  self.busy = false
end
