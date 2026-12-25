-- Gives each garment a permanent ID and keeps the clothing lists. See docs/registry.md.
Wardlock = Wardlock or {}

local Registry = {}
Registry.__index = Registry
Wardlock.Registry = Registry

local List, Packs = Wardlock.ClothingList, Wardlock.Packs
local ROWS = 500 -- garments in one query. oxmysql warns when it reads 1000 rows or more
local STEP = 1000 -- garments in one server frame

local LISTS = [[
CREATE TABLE IF NOT EXISTS `wardlock_lists` (
  `number` INT UNSIGNED NOT NULL PRIMARY KEY,
  `build` INT UNSIGNED NOT NULL,
  `content` LONGTEXT NOT NULL,
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin]]

-- A row says where a garment is since a list. If it moves, it gets another row, and the old lists keep theirs.
local GARMENTS = [[
CREATE TABLE IF NOT EXISTS `wardlock_garments` (
  `id` INT UNSIGNED NOT NULL,
  `first_list` INT UNSIGNED NOT NULL,
  `ped` VARCHAR(32) NOT NULL,
  `kind` VARCHAR(9) NOT NULL,
  `slot` TINYINT UNSIGNED NOT NULL,
  `collection` VARCHAR(64) NOT NULL,
  `local_index` INT UNSIGNED NOT NULL,
  PRIMARY KEY (`id`, `first_list`),
  UNIQUE KEY `one_garment` (`ped`, `kind`, `slot`, `collection`, `local_index`, `first_list`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin]]

-- The packs that changed inside. Their garments have no ID from `first_list` to `last_list`, or until today if it is
-- NULL. `known_list` is the last one where they had it. A pause that was confirmed whole ends before it starts.
local PAUSES = [[
CREATE TABLE IF NOT EXISTS `wardlock_pauses` (
  `ped` VARCHAR(32) NOT NULL,
  `collection` VARCHAR(64) NOT NULL,
  `first_list` INT UNSIGNED NOT NULL,
  `last_list` INT UNSIGNED NULL DEFAULT NULL,
  `known_list` INT UNSIGNED NOT NULL,
  PRIMARY KEY (`ped`, `collection`, `first_list`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin]]

-- One page of garments, after an ID and its list. It follows the primary key.
local PAGE = "SELECT `id`, `first_list`, `ped`, `kind`, `slot`, `collection`, `local_index` FROM `wardlock_garments` "
  .. "WHERE `id` >= ? AND (`id` > ? OR `first_list` > ?) ORDER BY `id`, `first_list` LIMIT " .. ROWS

local function place(ped, kind, slot, collection, index)
  return ("%s\n%s\n%d\n%s\n%d"):format(ped, kind, slot, collection, index)
end

local function packKey(ped, collection) return ped .. "\n" .. collection end

-- Waits for the next frame each STEP garments.
local function count(self)
  self.counted = self.counted + 1
  if self.counted % STEP == 0 then self.pause() end
end

-- The rows of an ID have to be added in the order of their lists.
local function remember(self, row)
  local key = place(row.ped, row.kind, row.slot, row.collection, row.local_index)
  local rows = self.byPlace[key] or {}
  self.byPlace[key] = rows
  local at = #rows + 1
  while at > 1 and rows[at - 1].first_list > row.first_list do at = at - 1 end
  table.insert(rows, at, row)
  self.byId[row.id] = row
  self.packs[packKey(row.ped, row.collection)] = true
  self.lastId = math.max(self.lastId, row.id)
end

-- Creates the tables if they do not exist, and reads what they have. `db` is the one of server/backup.lua.
-- `pause` waits for the next server frame, so the work does not stop the server. Without it, nothing waits.
-- `current` is the number of the last list, or 0. It raises an error if the database fails.
function Registry.load(db, pause)
  db.query(LISTS, {})
  db.query(GARMENTS, {})
  db.query(PAUSES, {})
  local self = setmetatable({ db = db, pause = pause or function() end, counted = 0, current = 0, texts = {},
    lists = {}, byPlace = {}, byId = {}, lastId = 0, packs = {}, pauses = {} }, Registry)
  for _, row in ipairs(db.query("SELECT `number`, `build`, `content` FROM `wardlock_lists` ORDER BY `number`", {})) do
    self.texts[row.number] = { build = row.build, content = row.content }
    self.current = row.number
  end
  for _, row in ipairs(db.query("SELECT `ped`, `collection`, `first_list`, `last_list`, `known_list` "
    .. "FROM `wardlock_pauses` ORDER BY `first_list`, `ped`, `collection`", {})) do
    self.pauses[#self.pauses + 1] = { ped = row.ped, collection = row.collection, first = row.first_list,
      last = row.last_list, known = row.known_list }
  end
  local id, list = 0, 0
  repeat
    local rows = db.query(PAGE, { id, id, list })
    for _, row in ipairs(rows) do remember(self, row) end
    if #rows > 0 then id, list = rows[#rows].id, rows[#rows].first_list end
    self.pause()
  until #rows < ROWS
  return self
end

-- The text of the last list, or nil.
function Registry:text()
  local last = self.texts[self.current]
  return last and last.content
end

-- Returns a stored list, or nil. The table is shared, so it must not be changed.
function Registry:list(number)
  local stored = self.texts[number]
  if stored and not self.lists[number] then self.lists[number] = List.decode(stored.content, stored.build) end
  return self.lists[number]
end

-- Says if a pack was paused in a list: nobody knows which garments its positions had.
function Registry:isPaused(number, ped, collection)
  for _, pause in ipairs(self.pauses) do
    if pause.ped == ped and pause.collection == collection and pause.first <= number
      and (not pause.last or number <= pause.last) then
      return true
    end
  end
  return false
end

-- Returns the ID of the garment that had this position in a list, or nil.
function Registry:idAt(number, ped, kind, slot, collection, index)
  if self:isPaused(number, ped, collection) then return nil end
  local id
  for _, row in ipairs(self.byPlace[place(ped, kind, slot, collection, index)] or {}) do
    if row.first_list <= number then id = row.id end
  end
  return id
end

-- Returns the last known collection and index of a garment, or nil. It can be in a pack that is not loaded now.
-- A garment that was removed from its pack has none once another one takes its position.
function Registry:positionOf(id)
  local row = self.byId[id]
  if not row then return nil end
  local rows = self.byPlace[place(row.ped, row.kind, row.slot, row.collection, row.local_index)]
  if rows[#rows] == row then return row.collection, row.local_index end
end

-- Returns the registry as the `source` of the converter. `current` always has the number of the last list.
function Registry:source()
  return setmetatable({
    list = function(number) return self:list(number) end,
    idAt = function(...) return self:idAt(...) end,
    positionOf = function(id) return self:positionOf(id) end,
    isPaused = function(...) return self:isPaused(...) end,
  }, { __index = function(_, key) return key == "current" and self.current or nil end })
end

-- `skip(ped, collection)` says which packs get no IDs. With `known`, a list that has the packs, a position that was not
-- in it gets a new ID, although an older list had another garment there: that one was removed.
local function newGarments(self, list, number, skip, known)
  local rows, id = {}, self.lastId
  for _, model in ipairs(List.models) do
    local ped = list.peds[model]
    for _, kind in ipairs(List.kinds) do
      for s, slot in ipairs(ped[kind]) do
        for c, textures in ipairs(slot.textures) do
          local skipped = skip(model, ped.collections[c])
          local before = known and not skipped
            and #known.peds[model][kind][s].textures[Packs.find(known, model, ped.collections[c])]
          for index = 0, skipped and -1 or #textures - 1 do
            count(self)
            local rowsHere = self.byPlace[place(model, kind, s - 1, ped.collections[c], index)]
            local last = rowsHere and rowsHere[#rowsHere]
            -- The last garment of this position can have moved to another one.
            if not last or self.byId[last.id] ~= last or before and index >= before then
              id = id + 1
              rows[#rows + 1] = { id = id, first_list = number, ped = model, kind = kind, slot = s - 1,
                collection = ped.collections[c], local_index = index }
            end
          end
        end
      end
    end
  end
  return rows
end

-- The values are written in the query, because as parameters they would be about 100,000 in one call to oxmysql.
-- The collection comes from a client, so it goes in hexadecimal. The rest are numbers and names of wardlock.
local function insertGarments(self, rows, first, last)
  local values = {}
  for i = first, last do
    local row = rows[i]
    local collection = row.collection:gsub(".", function(char) return ("%02X"):format(char:byte()) end)
    values[#values + 1] = ("(%d, %d, '%s', '%s', %d, X'%s', %d)"):format(
      row.id, row.first_list, row.ped, row.kind, row.slot, collection, row.local_index)
    count(self)
  end
  return {
    query = "INSERT INTO `wardlock_garments` (`id`, `first_list`, `ped`, `kind`, `slot`, `collection`, "
      .. "`local_index`) VALUES " .. table.concat(values, ", "),
    values = {},
  }
end

-- Returns the last list that has a pack, or nil. If the pack is not paused now, its garments had an ID there.
local function lastKnown(self, ped, collection)
  if not self.packs[packKey(ped, collection)] then return nil end
  for number = self.current, 1, -1 do
    if Packs.find(self:list(number), ped, collection) then return number end
    self.pause()
  end
end

local function openPause(self, ped, collection)
  for _, pause in ipairs(self.pauses) do
    if not pause.last and pause.ped == ped and pause.collection == collection then return pause end
  end
end

-- Compares each pack with the last list where it was known. Returns the packs that change in this list:
-- { removed, added, resumed, paused }. `resumed` has the pauses that end, and `paused` the ones that start.
local function compare(self, list, number)
  local changes = { removed = {}, added = {}, resumed = {}, paused = {} }
  local last = self:list(self.current)
  for _, ped in ipairs(List.models) do
    for _, collection in ipairs(list.peds[ped].collections) do
      local open = openPause(self, ped, collection)
      local known = open and open.known or lastKnown(self, ped, collection)
      local same = known and #Packs.differences(self:list(known), list, ped, collection) == 0
      if not known and not (last and Packs.find(last, ped, collection)) then
        changes.added[#changes.added + 1] = { ped = ped, collection = collection }
      elseif same and open then
        changes.resumed[#changes.resumed + 1] = open
      elseif known and not same and not open then
        changes.paused[#changes.paused + 1] = { ped = ped, collection = collection, first = number, known = known }
      end
    end
    for _, collection in ipairs(last and last.peds[ped].collections or {}) do
      if not Packs.find(list, ped, collection) then
        changes.removed[#changes.removed + 1] = { ped = ped, collection = collection }
      end
    end
  end
  return changes
end

-- Saves a list and what changes with it in one transaction, and then in memory. `pauses` are the ones that start, and
-- `ends` the ones that end: { pause, last }.
local function store(self, content, build, rows, pauses, ends)
  local number = self.current + 1
  local queries = { {
    query = "INSERT INTO `wardlock_lists` (`number`, `build`, `content`) VALUES (?, ?, ?)",
    values = { number, build, content },
  } }
  for _, pause in ipairs(pauses) do
    queries[#queries + 1] = {
      query = "INSERT INTO `wardlock_pauses` (`ped`, `collection`, `first_list`, `known_list`) VALUES (?, ?, ?, ?)",
      values = { pause.ped, pause.collection, pause.first, pause.known },
    }
  end
  for _, ending in ipairs(ends) do
    queries[#queries + 1] = {
      query = "UPDATE `wardlock_pauses` SET `last_list` = ? WHERE `ped` = ? AND `collection` = ? AND `first_list` = ?",
      values = { ending.last, ending.pause.ped, ending.pause.collection, ending.pause.first },
    }
  end
  for first = 1, #rows, ROWS do
    queries[#queries + 1] = insertGarments(self, rows, first, math.min(first + ROWS - 1, #rows))
  end
  -- If something else saved a list in this database, the number is repeated and the database rejects this one.
  local ok, saved = pcall(self.db.transaction, queries)
  if not ok or saved ~= true then return nil, "the clothing list could not be saved in the database" end

  -- The new list is the current one only when all its garments are in memory.
  for _, row in ipairs(rows) do
    remember(self, row)
    count(self)
  end
  for _, pause in ipairs(pauses) do self.pauses[#self.pauses + 1] = pause end
  for _, ending in ipairs(ends) do ending.pause.last = ending.last end
  self.current, self.texts[number] = number, { build = build, content = content }
  return number, #rows
end

local function save(self, list)
  local text = List.encode(list)
  if text == self:text() then return self.current, 0, { removed = {}, added = {}, resumed = {}, paused = {} } end

  local number = self.current + 1
  local changes = compare(self, list, number)
  local skip, ends = {}, {}
  for _, pause in ipairs(self.pauses) do
    if not pause.last then skip[packKey(pause.ped, pause.collection)] = true end
  end
  for _, pause in ipairs(changes.paused) do skip[packKey(pause.ped, pause.collection)] = true end
  for i, pause in ipairs(changes.resumed) do ends[i] = { pause = pause, last = number - 1 } end
  local rows = newGarments(self, list, number, function(ped, collection) return skip[packKey(ped, collection)] end)
  local saved, added = store(self, text, list.build, rows, changes.paused, ends)
  return saved, added, changes
end

local function confirm(self, ped, collection)
  local pause = openPause(self, ped, collection)
  if not pause then return nil, "this pack is not paused" end
  local list = self:list(self.current)
  if not Packs.find(list, ped, collection) then return nil, "this pack is not on the server now" end
  -- The pack can have been like this for several lists: their garments are the same ones.
  local first = self.current
  for number = self.current - 1, pause.first, -1 do
    local before = self:list(number)
    if Packs.find(before, ped, collection) then
      if #Packs.differences(before, list, ped, collection) > 0 then break end
      first = number
    end
    self.pause()
  end
  local rows = newGarments(self, list, first, function(model, name) return model ~= ped or name ~= collection end,
    self:list(pause.known))
  local last = self.texts[self.current]
  return store(self, last.content, last.build, rows, {}, { { pause = pause, last = first - 1 } })
end

-- Only one change at a time. pcall: after an error, the next one has to be accepted.
local function alone(self, change, ...)
  if self.saving then return nil, "another list is being saved" end
  self.saving = true
  local result = table.pack(pcall(change, self, ...))
  self.saving = false
  if not result[1] then error(result[2], 0) end
  return table.unpack(result, 2, result.n)
end

-- Stores a checked list and gives an ID to the garments that are new, all or nothing. The others keep theirs, and the
-- packs that changed inside are paused. Returns the number of the list, how many garments are new and the changes for
-- Packs.text, or nil and the reason. The same text as the last list changes nothing.
function Registry:register(list)
  return alone(self, save, list)
end

-- An administrator says that every garment of a paused pack that was there before is still in its position. The others
-- get new IDs. It stores the same list again with a new number, so the saved clothes are corrected again.
-- Returns the number of the list and how many garments are new, or nil and the reason.
function Registry:confirm(ped, collection)
  return alone(self, confirm, ped, collection)
end

-- Returns the packs that are paused now: { ped, collection, first, known, differences }. `first` is the list where it
-- was paused, and `known` the one it is compared with. `differences` is nil if the pack is not on the server.
function Registry:paused()
  local result = {}
  for _, pause in ipairs(self.pauses) do
    if not pause.last then
      local list = self:list(self.current)
      result[#result + 1] = { ped = pause.ped, collection = pause.collection, first = pause.first, known = pause.known,
        differences = Packs.find(list, pause.ped, pause.collection)
          and Packs.differences(self:list(pause.known), list, pause.ped, pause.collection) or nil }
    end
  end
  return result
end
