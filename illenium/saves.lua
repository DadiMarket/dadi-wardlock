-- Runs inside illenium-appearance 5.x, on the server, and stops it from saving clothes until wardlock allows it.
-- The owner adds it at the end of `server_scripts` of illenium-appearance. See docs/illenium-appearance.md.
-- It shares the environment of illenium-appearance, so everything here is local.
local WARDLOCK = "dadi-wardlock"
local MESSAGE = "Clothes are being updated. Nothing can be saved or bought now. Try again later."
local NOTIFY_EVERY = 5000 -- milliseconds between two messages to the same player
local PRINT_EVERY = 60000 -- milliseconds between two messages in the console
local SAVE_WAIT = 2000 -- milliseconds that a charge waits for its save, while a pack is paused

local function say(message) print("[wardlock] " .. message) end

if type(Database) ~= "table" or type(Framework) ~= "table" then
  say("saves are not protected: this script must be the last one in server_scripts of illenium-appearance")
  return
end
if Database.StarterOutfits then return end -- 6.x saves the collection of each garment, and does not need this

local notified, printed = {}, nil
AddEventHandler("playerDropped", function() notified[source] = nil end)

local function warn(player)
  if not player or notified[player] and GetGameTimer() - notified[player] < NOTIFY_EVERY then return end
  notified[player] = GetGameTimer()
  local position = Config.NotifyOptions.position
  lib.notify(player, { title = "Clothing", description = MESSAGE, type = "error", position = position })
end

local function playerOf(id)
  for _, player in ipairs(GetPlayers()) do
    local ok, other = pcall(Framework.GetPlayerID, tonumber(player))
    if ok and other == id then return tonumber(player) end
  end
end

-- Asks wardlock each time, so nothing is out of date if one of the two resources restarts.
-- Returns if it is allowed, and a text: why not, or that some packs are paused.
local function ask(save)
  local ok, allowed, note = pcall(function() return exports[WARDLOCK]:canSave(save) end)
  if not ok then return false, WARDLOCK .. " does not answer. Start it with: ensure " .. WARDLOCK end
  return allowed == true, note
end

local function refuse(player, reason)
  warn(player)
  if printed and GetGameTimer() - printed < PRINT_EVERY then return end
  printed = GetGameTimer()
  say("illenium-appearance did not save or charge: " .. tostring(reason))
end

-- Replaces a function of illenium-appearance. `make` receives the original one.
local function wrap(owner, name, make)
  if type(owner) == "table" and type(owner[name]) == "function" then
    owner[name] = make(owner[name])
  else
    say(("'%s' was not found in illenium-appearance, so it is not protected"):format(name))
  end
end

local function decode(text)
  local ok, value = pcall(json.decode, text)
  return ok and value or nil
end

local trusted = setmetatable({}, { __mode = "k" }) -- coroutines in the middle of a save that was allowed
local charges = {} -- by the ID of the player: a charge that waits for its save

wrap(Framework, "SaveAppearance", function(original)
  return function(appearance, id, ...)
    local save = { player = id }
    if type(appearance) == "table" then
      local hair = appearance.hair
      save.model, save.components, save.props = appearance.model or "", appearance.components, appearance.props
      save.hair = type(hair) == "table" and hair.style or nil
    end
    local allowed, reason = ask(save)
    if id and charges[id] then charges[id].saved = allowed end
    if not allowed then return refuse(playerOf(id), reason) end

    -- It deletes the old record before adding the new one. If saves close in the middle, it still has to end.
    local thread = coroutine.running()
    trusted[thread] = true
    local result = table.pack(pcall(original, appearance, id, ...))
    trusted[thread] = nil
    if not result[1] then error(result[2], 0) end
    return table.unpack(result, 2, result.n)
  end
end)

wrap(Framework, "RemoveMoney", function(original)
  return function(player, ...)
    local id = Framework.GetPlayerID(player)
    local allowed, note = ask({ player = id })
    if allowed and note and id then
      -- The shop charges first and sends the clothes in the next event. They can include a paused pack.
      local charge, limit = {}, GetGameTimer() + SAVE_WAIT
      charges[id] = charge
      while charge.saved == nil and GetGameTimer() < limit do Wait(50) end
      if charges[id] == charge then charges[id] = nil end
      if charge.saved == false then return false end
    end
    if not allowed then
      refuse(player, note)
      return false
    end
    return original(player, ...)
  end
end)

-- It is called before the shop opens. It only warns: with a `false`, the shop says that there is not enough money.
wrap(Framework, "HasMoney", function(original)
  return function(player, ...)
    if not ask({ player = Framework.GetPlayerID(player) }) then warn(player) end
    return original(player, ...)
  end
end)

wrap(Database.PlayerOutfits, "Add", function(original)
  return function(id, name, model, components, props, ...)
    local allowed, reason =
      ask({ player = id, model = model or "", components = decode(components), props = decode(props) })
    if not allowed then return refuse(playerOf(id), reason) end
    return original(id, name, model, components, props, ...)
  end
end)

wrap(Database.PlayerOutfits, "Update", function(original)
  return function(outfit, model, components, props, ...)
    local allowed, reason = ask({ model = model or "", components = decode(components), props = decode(props) })
    local owner
    if not allowed or reason then -- the owner is only needed for the message and for paused packs
      local record = Database.PlayerOutfits.GetByID(outfit)
      owner = record and record.citizenid
    end
    if allowed and owner then allowed, reason = ask({ player = owner }) end
    if not allowed then return refuse(playerOf(owner), reason) end
    return original(outfit, model, components, props, ...)
  end
end)

wrap(Database.ManagementOutfits, "Add", function(original)
  return function(outfit, ...)
    local player = tonumber(source)
    local allowed, reason = ask({ model = outfit.Model or "", components = outfit.Components, props = outfit.Props })
    if not allowed then return refuse(player, reason) end
    return original(outfit, ...)
  end
end)

-- The migrations of illenium-appearance change the clothes of everyone, so they also wait for the paused packs.
local function migration(original)
  return function(...)
    local thread = coroutine.running()
    if not trusted[thread] then
      local allowed, note = ask({})
      if not allowed or note then return refuse(nil, "a migration has to wait: " .. tostring(note)) end
    end
    return original(...)
  end
end

wrap(Database.Users, "UpdateSkinForUser", migration)
wrap(Database.PlayerSkins, "Add", migration)
wrap(Database.PlayerSkins, "DeleteByCitizenID", function(original)
  return migration(function(...)
    -- The next step adds the new record. If saves close between both, it still has to be added.
    trusted[coroutine.running()] = true
    return original(...)
  end)
end)

say("saves of illenium-appearance are blocked until wardlock allows them")
