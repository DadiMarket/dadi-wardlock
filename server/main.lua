-- `provide` does not alias exports, so a renamed folder also answers the ones of the default name.
local function export(name, fn)
  exports(name, fn)
  if GetCurrentResourceName() == "dadi-wardlock" then return end
  AddEventHandler("__cfx_export_dadi-wardlock_" .. name, function(set) set(fn) end)
end

export("canSave", Wardlock.Saves.canSave)
-- The scripts that run inside illenium-appearance read it, so the folder of wardlock can have any name.
SetConvarReplicated("wardlock_resource", GetCurrentResourceName())

local errors = Wardlock.checkConfig(Config)
for i = 1, #errors do
  print(("[wardlock] %s"):format(errors[i]))
end
if #errors == 0 then
  print("[wardlock] started")
end
if #errors > 0 then return end

local COMMAND = "wardlock"

local function isAdmin(player)
  local allowed = IsPlayerAceAllowed(player, "command." .. COMMAND)
  return allowed == true or allowed == 1
end

local registry -- nil until the database has been read
local converter -- nil until the database has been read
local ready = false -- true when the list of this start is accepted: before that, old numbers could look right
local ranges -- the ranges that clients use to convert presets, see shared/ranges.lua
local automatic -- corrects the saved clothes, nil until the database has been read
local SPEED = 100000 -- bytes per second to send the ranges
local sent = {} -- the players who already have the current ranges, so a client cannot ask for them again and again
local loaded = {} -- the players whose client is ready: only they can receive the ranges

-- Builds the ranges of every stored list and sends them to the clients that are ready. It runs in a thread.
local function sendRanges()
  CreateThread(function()
    local current, lists = registry.current, {}
    for number = 1, current do
      lists[number] = registry:list(number)
      Wait(0)
    end
    local convert = function(...) return converter:convert(...) end
    local built = Wardlock.Ranges.build(lists, convert, function() Wait(0) end)
    -- A list accepted in the meantime changed the converter: its own build sends the right ranges.
    if registry.current ~= current then return end
    -- Only to the clients that are ready: one that is still loading gets them when it says it is ready.
    ranges, sent = built, {}
    for player in pairs(loaded) do
      sent[player] = true
      TriggerLatentClientEvent("wardlock:client:ranges", tonumber(player), SPEED, ranges)
    end
  end)
end
-- The configuration files of the clothing resource whose numbers are checked. See docs/config-report.md.
-- `table` is the table that each one must have. `optional`: only 6.x has the file.
local CONFIG_FILES = {
  { name = "shared/blacklist.lua", table = "Blacklist" },
  { name = "shared/whitelist.lua", table = "Whitelist", optional = true },
}
local REPORT = "reports/config.txt"

-- Reads the files of the clothing resource, never writes them, and saves the report in the folder of wardlock.
-- Returns the report, and if something has to be fixed.
local function reportConfig()
  local resource, files = Config.ClothingResource, {}
  for _, file in ipairs(CONFIG_FILES) do
    local text = LoadResourceFile(resource, file.name)
    if text or not file.optional then
      local config, err = Wardlock.ConfigReport.load(text, file.name)
      files[#files + 1] = { name = file.name, table = file.table, config = config, error = err }
    end
  end
  local result = Wardlock.ConfigReport.check(files, function(...) return converter:convert(...) end)
  local text, mustFix = Wardlock.ConfigReport.text(result, registry.current)
  local saved = SaveResourceFile(GetCurrentResourceName(), REPORT, text, -1)
  if not saved then print(("[wardlock] the report could not be saved in %s"):format(REPORT)) end
  return ("%s: %s"):format(resource, text), mustFix
end

-- A resource without a `stream` folder is not a problem: FiveM lists it as an empty folder.
local function startedResources()
  local found = {}
  for i = 0, GetNumResources() - 1 do
    local name = GetResourceByFindIndex(i)
    if name and GetResourceState(name) == "started" then found[#found + 1] = name end
  end
  return found
end

local function storeFingerprints()
  local function wait() Wait(0) end
  local known = Wardlock.Scanner.load(function(name)
    return LoadResourceFile(GetCurrentResourceName(), name)
  end, json.decode)
  local scan = Wardlock.Scanner.scan(
    { readdir = io.readdir, open = io.open, now = os.nanotime, wait = wait, known = known }, startedResources())
  if #scan.errors > 0 then
    print(("[wardlock] %d files or folders of the packs could not be read, for example %s: %s"):format(#scan.errors,
      scan.errors[1].path, scan.errors[1].reason))
  end
  if scan.reused < #scan.files then
    local saved, reason = Wardlock.Scanner.save(function(name, text)
      return SaveResourceFile(GetCurrentResourceName(), name, text, -1)
    end, json.encode, scan.files)
    if not saved then print("[wardlock] the next start will read all the files again: " .. reason) end
  end

  local db, number = Wardlock.Database, registry.current
  local garments, incomplete, changed = Wardlock.GarmentFiles.match(registry:list(number), scan.files, wait)
  if #changed > 0 then
    print("[wardlock] these packs have files that the game has not loaded, so their fingerprints are not stored. "
      .. "Restart the server: " .. table.concat(changed, ", "))
  end
  Wardlock.GarmentFiles.setup(db)
  local written = Wardlock.GarmentFiles.store(db, registry, number, garments, wait)
  print(("[wardlock] files of the packs: %d garments recognized, %d new or changed, %d without all their files")
    :format(#garments, written, incomplete))
end

-- Reads the files of the packs and stores the fingerprints of their garments. Nothing waits for it, and an error only
-- goes to the console. If it is already running, it starts again when it ends. It must run in a thread.
local reading, readAgain = false, false
local function readFiles()
  readAgain = true
  if reading then return end
  reading = true
  while readAgain do
    readAgain = false
    local ok, reason = pcall(storeFingerprints)
    if not ok then print("[wardlock] the fingerprints of the garments were not stored: " .. tostring(reason)) end
  end
  reading = false
end

-- After a new list: the presets need its ranges, and the numbers of the configuration can be old.
local function listChanged()
  sendRanges()
  local text, mustFix = reportConfig()
  if mustFix then print("[wardlock] " .. text) end
end

-- 5.7.0 does not say its version, so its files say it: only 6.x has starter outfits.
local function clothingVersion()
  local resource = Config.ClothingResource
  if LoadResourceFile(resource, "server/database/starteroutfits.lua") then return 6 end
  if LoadResourceFile(resource, "server/database/playeroutfits.lua") then return 5 end
  return nil, ("illenium-appearance was not found in `%s`. Write the name of its folder in Config.ClothingResource")
    :format(resource)
end

local requests = Wardlock.ListRequests.new({
  ask = function(player, id) TriggerClientEvent("wardlock:client:readList", player, id) end,
  isAdmin = isAdmin,
  identity = function(player) return GetPlayerIdentifierByType(player, "license") end,
  now = os.time,
  previous = function() return registry:text() end,
  accept = function(list, _, changed)
    -- From here until the correction ends, a save could mix the numbers of two lists.
    if changed then Wardlock.Saves.close("the clothing changed, and the saved clothes are not corrected yet") end
    local number, added, changes = registry:register(list)
    if not number then
      print(("[wardlock] %s. Run `%s list` to try again"):format(added, COMMAND))
      return
    end
    local garments = 0
    for _, ped in pairs(list.peds) do
      for kind in pairs(Wardlock.ClothingList.slots) do
        for _, slot in ipairs(ped[kind]) do garments = garments + slot.total end
      end
    end
    print(("[wardlock] clothing list %d ready: %d garments, %d new, game build %d"):format(
      number, garments, added, list.build))
    local text = Wardlock.Packs.text(changes, registry:paused())
    if text then print("[wardlock] clothing packs:\n" .. text) end
    ready = true
    TriggerEvent("wardlock:presetsReady") -- for illenium/outfits.lua
    if changed then listChanged() else sendRanges() end
    CreateThread(function()
      automatic:run()
      readFiles()
    end)
  end,
  log = function(message) print("[wardlock] " .. message) end,
})

local suggested = {} -- the players who have the suggestions of the commands
local suggest -- sends them, see below

requests.done = true -- nobody is asked until the registry is ready

RegisterNetEvent("wardlock:server:ready", function()
  local player = source
  loaded[tostring(player)] = true
  if ranges and not sent[tostring(player)] then
    sent[tostring(player)] = true
    TriggerLatentClientEvent("wardlock:client:ranges", player, SPEED, ranges)
  end
  suggest(tostring(player), true)
  requests:ready(player)
end)
RegisterNetEvent("wardlock:server:list", function(id, list) requests:received(source, id, list) end)
RegisterNetEvent("wardlock:server:listFailed", function(id) requests:failed(source, id) end)
AddEventHandler("playerDropped", function()
  sent[tostring(source)], loaded[tostring(source)], suggested[tostring(source)] = nil, nil, nil
  requests:dropped(source)
end)

-- Asks the clients that are ready: the first ones of the list, then the other administrators, then the rest.
local function askPlayers(first)
  local players, others = first, {}
  for _, id in ipairs(GetPlayers()) do
    local player = tonumber(id)
    local group = isAdmin(player) and players or others
    if player ~= first[1] then group[#group + 1] = player end
  end
  table.move(others, 1, #others, #players + 1, players)
  return requests:restart(players)
end

CreateThread(function()
  local ok, result = pcall(function()
    Wardlock.Backup.setup(Wardlock.Database)
    Wardlock.Correction.setup(Wardlock.Database)
    return Wardlock.Registry.load(Wardlock.Database, function() Wait(0) end)
  end)
  if not ok then
    print("[wardlock] stopped: the database could not be read: " .. tostring(result))
    return
  end
  registry = result
  Wardlock.registry = registry
  converter = Wardlock.Converter.new(registry:source())
  automatic = Wardlock.Automatic.new({
    db = Wardlock.Database, registry = registry, json = json, saves = Wardlock.Saves, version = clothingVersion,
    corrected = function() TriggerEvent("wardlock:clothesCorrected") end, -- for illenium/saves.lua
    wait = Wait,
    log = function(message) print("[wardlock] " .. message) end,
  })
  askPlayers({})
  while true do
    Wait(5000)
    requests:tick()
  end
end)

local commands = Wardlock.Commands.new({
  registry = function() return registry end,
  automatic = function() return automatic end,
  isReady = function() return ready end,
  saves = Wardlock.Saves, db = Wardlock.Database,
  readList = function(player) return askPlayers({ player }) end,
  reportConfig = function() return (reportConfig()) end,
  listChanged = function() -- a pack was confirmed, so its garments have an ID again
    listChanged()
    CreateThread(readFiles)
  end,
  save = function(name, text)
    local path = "reports/" .. name
    return SaveResourceFile(GetCurrentResourceName(), path, text, -1) and path
  end,
})

-- Restricted: a player needs the permission `command.wardlock`. FiveM checks it before this runs.
RegisterCommand(COMMAND, function(player, args)
  local function reply(text)
    print("[wardlock] " .. text)
    if player > 0 then TriggerClientEvent("wardlock:client:reply", player, text) end
  end
  CreateThread(function()
    local ok, reason = pcall(Wardlock.Commands.run, commands, args, reply, player)
    if not ok then reply("the command failed: " .. tostring(reason)) end
  end)
end, true)

local suggestions = Wardlock.Commands.suggestions(commands)

-- Sends the suggestions to a player who has the permission, and removes them if it was lost. With `again`, also if
-- the player already has them.
function suggest(player, again)
  local allowed = isAdmin(player) or nil
  if allowed == suggested[player] and not (again and allowed) then return end
  suggested[player] = allowed
  TriggerClientEvent("wardlock:client:commands", tonumber(player), allowed and suggestions or {})
end

-- The FiveM chat, and the ones based on it, say it when their page is ready.
RegisterNetEvent("chat:init", function()
  if loaded[tostring(source)] then suggest(tostring(source), true) end
end)
-- A player can get or lose the permission while playing.
CreateThread(function()
  while true do
    Wait(30000)
    for player in pairs(loaded) do suggest(player) end
  end
end)

-- The export for job resources on the server. `options.model` is required here. See docs/presets.md.
export("convertPreset", function(preset, options)
  options = type(options) == "table" and options or {}
  return Wardlock.Preset.convert(preset, options, {
    ready = ready,
    hasList = function(number) return registry:list(number) ~= nil end,
    convert = function(...) return converter:convert(...) end,
  })
end)
