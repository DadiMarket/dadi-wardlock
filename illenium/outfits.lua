-- Runs inside illenium-appearance, on the client and on the server, and gives `Config.Outfits` the current numbers.
-- The owner adds it to `shared_scripts` of illenium-appearance, after shared/config.lua. See docs/presets.md.
-- It shares the environment of illenium-appearance, so everything here is local.
local MESSAGE = "Job outfits are being updated. Try again later."
local MODELS = { Male = "mp_m_freemode_01", Female = "mp_f_freemode_01" }
local WAIT = 10000 -- milliseconds that whoever reads the outfits waits for the current numbers
local NOTIFY_EVERY = 5000 -- milliseconds between two messages to the player
local MAX_LINES = 20 -- presets with problems that are printed

local function say(message) print("[wardlock] " .. message) end
-- The folder of wardlock, which the server owner can rename. Read each time, because wardlock can start later.
local function wardlock() return GetConvar("wardlock_resource", "dadi-wardlock") end

if type(Config) ~= "table" or type(Config.Outfits) ~= "table" then
  say("job outfits are not converted: this script must be after shared/config.lua in illenium-appearance")
  return
end
if Config.BossManagedOutfits then return end -- the outfits are in the database, and `Config.Outfits` is not used

local onServer = IsDuplicityVersion()
local original = Config.Outfits -- never modified: each new list converts it again
local waiting = true -- until the numbers are converted for the first time
local notified

local function describe(where, problems)
  local texts = {}
  for i, problem in ipairs(problems) do
    if problem.key then
      texts[i] = ("%s %s (%s)"):format(problem.key, tostring(problem.number), problem.status)
    elseif problem.status == "unknown list" then
      texts[i] = ("clothing list %s does not exist"):format(tostring(problem.list))
    else
      texts[i] = problem.status
    end
  end
  return ("job outfit %s keeps its numbers: %s"):format(where, table.concat(texts, ", "))
end

-- Returns a copy of the outfits with the current numbers, and the presets with problems.
-- Returns nil if wardlock is not ready.
local function convertAll()
  local result, lines = {}, {}
  for job, genders in pairs(original) do
    result[job] = genders
    if type(genders) == "table" then
      result[job] = {}
      for gender, presets in pairs(genders) do
        local model = MODELS[gender]
        result[job][gender] = presets
        if model and type(presets) == "table" then
          result[job][gender] = {}
          for i, preset in pairs(presets) do
            local ok, converted, problems = pcall(function()
              return exports[wardlock()]:convertPreset(preset, { model = model })
            end)
            if not ok or problems[1] and problems[1].status == "not ready" then return nil end
            result[job][gender][i] = converted
            if #problems > 0 then
              local name = type(preset) == "table" and preset.name or i
              lines[#lines + 1] = describe(("%s / %s / %s"):format(job, gender, tostring(name)), problems)
            end
          end
        end
      end
    end
  end
  return result, lines
end

local function update()
  local converted, lines = convertAll()
  if not converted then return end
  Config.Outfits, waiting = converted, false
  if not onServer then return end -- the administrator reads the console of the server
  table.sort(lines)
  for i = 1, math.min(#lines, MAX_LINES) do say(lines[i]) end
  if #lines > MAX_LINES then say(("and %d more job outfits with problems"):format(#lines - MAX_LINES)) end
end

-- Until the numbers are converted, an old one could show another garment. Whoever reads a job waits, and gets
-- nothing if it takes too long.
Config.Outfits = setmetatable({}, {
  __index = function(_, job)
    local limit = GetGameTimer() + WAIT
    while waiting and coroutine.isyieldable() and GetGameTimer() < limit do Wait(100) end
    if not waiting then return Config.Outfits[job] end
    if not onServer and (not notified or GetGameTimer() - notified >= NOTIFY_EVERY) then
      notified = GetGameTimer()
      local position = Config.NotifyOptions and Config.NotifyOptions.position
      lib.notify({ title = "Clothing", description = MESSAGE, type = "error", position = position })
    end
  end,
})

-- wardlock says it each time a clothing list is accepted. It is not a network event, so no client can send it.
AddEventHandler("wardlock:presetsReady", update)
update() -- wardlock may be ready already, if only illenium-appearance was restarted
