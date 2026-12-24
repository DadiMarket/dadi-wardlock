-- Gives each garment a permanent ID and keeps the clothing lists. See docs/registry.md.
Wardlock = Wardlock or {}

local Registry = {}
Registry.__index = Registry
Wardlock.Registry = Registry

local List = Wardlock.ClothingList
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

-- One page of garments, after an ID and its list. It follows the primary key.
local PAGE = "SELECT `id`, `first_list`, `ped`, `kind`, `slot`, `collection`, `local_index` FROM `wardlock_garments` "
  .. "WHERE `id` >= ? AND (`id` > ? OR `first_list` > ?) ORDER BY `id`, `first_list` LIMIT " .. ROWS

local function place(ped, kind, slot, collection, index)
  return ("%s\n%s\n%d\n%s\n%d"):format(ped, kind, slot, collection, index)
end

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
  self.lastId = math.max(self.lastId, row.id)
end

-- Creates the tables if they do not exist, and reads what they have. `db` is the one of server/backup.lua.
-- `pause` waits for the next server frame, so the work does not stop the server. Without it, nothing waits.
-- `current` is the number of the last list, or 0. It raises an error if the database fails.
function Registry.load(db, pause)
  db.query(LISTS, {})
  db.query(GARMENTS, {})
  local self = setmetatable({ db = db, pause = pause or function() end, counted = 0, current = 0, texts = {},
    lists = {}, byPlace = {}, byId = {}, lastId = 0 }, Registry)
  for _, row in ipairs(db.query("SELECT `number`, `build`, `content` FROM `wardlock_lists` ORDER BY `number`", {})) do
    self.texts[row.number] = { build = row.build, content = row.content }
    self.current = row.number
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

-- Returns the ID of the garment that had this position in a list, or nil.
function Registry:idAt(number, ped, kind, slot, collection, index)
  local id
  for _, row in ipairs(self.byPlace[place(ped, kind, slot, collection, index)] or {}) do
    if row.first_list <= number then id = row.id end
  end
  return id
end

-- Returns the last known collection and index of a garment, or nil. It can be in a pack that is not loaded now.
function Registry:positionOf(id)
  local row = self.byId[id]
  if row then return row.collection, row.local_index end
end

-- Returns the registry as the `source` of the converter. `current` always has the number of the last list.
function Registry:source()
  return setmetatable({
    list = function(number) return self:list(number) end,
    idAt = function(...) return self:idAt(...) end,
    positionOf = function(id) return self:positionOf(id) end,
  }, { __index = function(_, key) return key == "current" and self.current or nil end })
end

local function newGarments(self, list, number)
  local rows, id = {}, self.lastId
  for _, model in ipairs(List.models) do
    local ped = list.peds[model]
    for _, kind in ipairs(List.kinds) do
      for s, slot in ipairs(ped[kind]) do
        for c, textures in ipairs(slot.textures) do
          for index = 0, #textures - 1 do
            count(self)
            local rowsHere = self.byPlace[place(model, kind, s - 1, ped.collections[c], index)]
            local last = rowsHere and rowsHere[#rowsHere]
            -- The last garment of this position can have moved to another one.
            if not last or self.byId[last.id] ~= last then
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

local function save(self, list)
  local text = List.encode(list)
  if text == self:text() then return self.current, 0 end

  local number = self.current + 1
  local rows = newGarments(self, list, number)
  local queries = { {
    query = "INSERT INTO `wardlock_lists` (`number`, `build`, `content`) VALUES (?, ?, ?)",
    values = { number, list.build, text },
  } }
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
  self.current, self.texts[number] = number, { build = list.build, content = text }
  return number, #rows
end

-- Stores a checked list and gives an ID to the garments that are new, all or nothing. The others keep theirs.
-- Returns the number of the list and how many garments are new, or nil and the reason.
-- The same text as the last list changes nothing. Only one list is saved at a time.
function Registry:register(list)
  if self.saving then return nil, "another list is being saved" end
  self.saving = true
  -- pcall: after an error, the next list has to be accepted.
  local ok, number, added = pcall(save, self, list)
  self.saving = false
  if not ok then error(number, 0) end
  return number, added
end
