-- Runs inside qb-clothing, on the server, and stops it from saving clothes until wardlock allows it.
-- The owner adds it in `server_scripts` of qb-clothing, before its server file. See docs/qb-clothing.md.
-- qb-clothing writes from its events, so this replaces the functions that register them, before it uses them.
local MESSAGE = "Clothes are being updated. Nothing can be saved now. Try again later."
local RELOAD = "Your saved clothes were updated. Type /refreshskin or join again before you save clothes."
local NOTIFY_EVERY = 5000 -- milliseconds between two messages to the same player
local PRINT_EVERY = 60000 -- milliseconds between two messages in the console
local LOAD_TIME = 5000 -- milliseconds that a client has to put on the clothes that it asked for
local LOAD = "qb-clothes:loadPlayerSkin"

local function say(message) print("[wardlock] " .. message) end
-- The folder of wardlock, which the server owner can rename. Read each time, because wardlock can start later.
local function wardlock() return GetConvar("wardlock_resource", "dadi-wardlock") end

-- By player. Each client keeps its clothes in memory and saves all of them, so who loaded them before the correction
-- would write the old numbers again. `stale` is true, or the time when the new ones are in the client.
local loaded, stale = {}, {}
local notified, printed = {}, nil

local function warn(player, message)
  if notified[player] and GetGameTimer() - notified[player] < NOTIFY_EVERY then return end
  notified[player] = GetGameTimer()
  TriggerClientEvent("QBCore:Notify", player, message, "error")
end

local function isStale(player)
  if stale[player] and stale[player] ~= true and GetGameTimer() >= stale[player] then stale[player] = nil end
  return stale[player] ~= nil
end

-- qb-core exports GetPlayer since 9adb33b (2025-01-25). Before, it is only in the core object.
local function citizenOf(player)
  local core = exports["qb-core"]
  local ok, found = pcall(function() return core:GetPlayer(player) end)
  if not ok then found = core:GetCoreObject().Functions.GetPlayer(player) end
  return found.PlayerData.citizenid
end

-- Asks wardlock each time, so nothing is out of date if one of the two resources restarts.
-- Returns if it is allowed, and why not.
local function ask(player, model, skin)
  local known, citizen = pcall(citizenOf, player)
  if not known then return false, "qb-core does not say who the player is: " .. tostring(citizen) end
  local name = wardlock()
  local ok, allowed, reason = pcall(function()
    -- Without clothes that can be read, `skin` is false, and wardlock does not allow them while a pack is paused.
    return exports[name]:canSave({ player = citizen, model = model or "", skin = skin or false })
  end)
  if not ok then return false, name .. " does not answer. Start it with: ensure " .. name end
  return allowed == true, reason
end

local function decode(text)
  local ok, value = pcall(json.decode, text)
  return ok and value or nil
end

-- The events that save, and where their clothes are. Each one returns the model and the clothes.
local SAVES = {
  ["qb-clothing:saveSkin"] = function(model, skin) return model, decode(skin) end,
  ["qb-clothes:saveOutfit"] = function(_, model, skin) return model, skin end,
}

local function protect(clothes, original)
  return function(...)
    local player = source
    local allowed, reason = ask(player, clothes(...))
    if allowed and isStale(player) then
      warn(player, RELOAD)
      return
    end
    if allowed then return original(...) end
    warn(player, MESSAGE)
    if printed and GetGameTimer() - printed < PRINT_EVERY then return end
    printed = GetGameTimer()
    say("qb-clothing did not save: " .. tostring(reason))
  end
end

local function watchLoad(original)
  return function(...)
    loaded[source] = true
    if stale[source] then stale[source] = GetGameTimer() + LOAD_TIME end
    return original(...)
  end
end

local found = {}
local ours = setmetatable({}, { __mode = "k" }) -- handlers that are already wrapped: FiveM calls one from the other
local function wrap(register)
  return function(name, handler, ...)
    if handler and not ours[handler] and (SAVES[name] or name == LOAD) then
      found[name] = true
      handler = name == LOAD and watchLoad(handler) or protect(SAVES[name], handler)
      ours[handler] = true
    end
    return register(name, handler, ...)
  end
end

AddEventHandler("playerDropped", function()
  loaded[source], stale[source], notified[source] = nil, nil, nil
end)

-- wardlock says it on the server when the saved clothes changed, before it allows saves. No client can send it.
-- The clothes are not loaded from here: with a menu open, qb-clothing could go back to its copy of the old ones.
AddEventHandler("wardlock:clothesCorrected", function()
  for player in pairs(loaded) do
    stale[player] = true
    notified[player] = nil
    warn(player, RELOAD)
  end
end)

-- On purpose: only qb-clothing sees these globals, because each resource has its own.
for _, name in ipairs({ "AddEventHandler", "RegisterNetEvent", "RegisterServerEvent" }) do _G[name] = wrap(_G[name]) end

-- Returns the events that were not found.
local function missing()
  local list = {}
  for _, name in ipairs({ "qb-clothing:saveSkin", "qb-clothes:saveOutfit", LOAD }) do
    if not found[name] then list[#list + 1] = name end
  end
  return list
end

-- wardlock asks it before it corrects the clothes. The manifest on the disk can be newer than what is running.
exports("wardlockProtects", function() return #missing() == 0 end)

CreateThread(function()
  Wait(0) -- the other files of qb-clothing have registered their events
  local list = missing()
  if #list == 0 then return say("saves of qb-clothing are blocked until wardlock allows them") end
  say(("saves are not protected: %s was not found. This script must be before the server file of qb-clothing in "
    .. "server_scripts"):format(table.concat(list, ", ")))
end)
