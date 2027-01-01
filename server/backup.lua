Wardlock = Wardlock or {}

local Backup = {}
Wardlock.Backup = Backup

local SCHEMA = [[
CREATE TABLE IF NOT EXISTS `wardlock_backups` (
  `id` BIGINT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `run` VARCHAR(64) NOT NULL,
  `table_name` VARCHAR(64) NOT NULL,
  `key_column` VARCHAR(64) NOT NULL,
  `record` VARCHAR(191) NOT NULL,
  `column_name` VARCHAR(64) NOT NULL,
  `original` LONGTEXT NULL,
  `changed` LONGTEXT NULL,
  `created_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE KEY `one_copy` (`run`, `table_name`, `record`, `column_name`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin]]

local function isText(value, max)
  return type(value) == "string" and #value >= 1 and #value <= max
end

-- Names cannot be parameters of a query, so only plain ones are accepted.
local function isName(value)
  return isText(value, 64) and value:find("^[%w_]+$") ~= nil
end

local function checkColumns(columns, key)
  if type(columns) ~= "table" or #columns == 0 then return "invalid columns" end
  local used, changes = {}, false
  for _, column in ipairs(columns) do
    if type(column) ~= "table" or not isName(column.name) then return "invalid column" end
    local name = column.name:lower()
    if name == key:lower() then return "invalid column" end
    if used[name] then return "repeated column" end
    used[name] = true
    if column.from ~= nil and type(column.from) ~= "string" then return "invalid value" end
    if column.to ~= column.from then
      if type(column.to) ~= "string" then return "invalid value" end
      changes = true
    end
  end
  if not changes then return "nothing to change" end
end

-- Returns the reason why a change is not valid, or nil.
local function checkChange(run, change)
  if not isText(run, 64) then return "invalid run" end
  if type(change) ~= "table" then return "invalid change" end
  if not isName(change.table) then return "invalid table" end
  if not isName(change.key) then return "invalid key" end
  if math.type(change.record) ~= "integer" and not isText(change.record, 191) then return "invalid record" end
  return checkColumns(change.columns, change.key)
end

-- Compares two texts byte by byte. They can have different charsets (`playerskins` is latin1), so the bytes are the
-- ones of utf8mb4 on both sides: without it, a text with an accent is never equal to itself.
local function sameText(a, b)
  return ("BINARY CONVERT(%s USING utf8mb4) <=> BINARY CONVERT(%s USING utf8mb4)"):format(a, b)
end

-- Copies one column, only if all the columns of the change still have the value that wardlock read.
local function copyQuery(run, change, record, column)
  local conditions = { ("`%s` = ?"):format(change.key) }
  local values = { run, change.table, change.key, record, column.name }
  if column.to ~= nil then values[#values + 1] = column.to end
  values[#values + 1] = record
  for _, other in ipairs(change.columns) do
    if other.from == nil then
      conditions[#conditions + 1] = ("`%s` IS NULL"):format(other.name)
    else
      conditions[#conditions + 1] = sameText("`" .. other.name .. "`", "?")
      values[#values + 1] = other.from
    end
  end
  local query = "INSERT INTO `wardlock_backups` (`run`, `table_name`, `key_column`, `record`, `column_name`, "
    .. "`original`, `changed`) SELECT ?, ?, ?, ?, ?, `%s`, %s FROM `%s` WHERE %s"
  return { query = query:format(column.name, column.to == nil and "NULL" or "?", change.table,
    table.concat(conditions, " AND ")), values = values }
end

-- Joins a record with its copies, b1, b2... Only if its columns have the `compare` side of them.
local function joinCopies(run, tableName, key, record, names, compare)
  local joins, conditions, values = {}, { "t.`" .. key .. "` = ?" }, {}
  for i, name in ipairs(names) do
    local copy = "b" .. i
    joins[i] = ("JOIN `wardlock_backups` @ ON @.`run` = ? AND @.`table_name` = ? AND @.`record` = ? "
      .. "AND @.`column_name` = ?"):gsub("@", copy)
    conditions[i + 1] = sameText(("t.`%s`"):format(name), ("%s.`%s`"):format(copy, compare))
    for _, value in ipairs({ run, tableName, record, name }) do values[#values + 1] = value end
  end
  values[#values + 1] = record
  return table.concat(joins, " "), table.concat(conditions, " AND "), values
end

-- Sets the columns of a record from the `set` side of its copies, only if they still have the `compare` side.
local function updateQuery(run, tableName, key, record, names, set, compare)
  local joins, conditions, values = joinCopies(run, tableName, key, record, names, compare)
  local sets = {}
  for i, name in ipairs(names) do sets[i] = ("t.`%s` = b%d.`%s`"):format(name, i, set) end
  return ("UPDATE `%s` t %s SET %s WHERE %s"):format(tableName, joins, table.concat(sets, ", "), conditions), values
end

local function countCopies(db, run, tableName, record)
  local rows = db.query(
    "SELECT COUNT(*) AS total FROM `wardlock_backups` WHERE `run` = ? AND `table_name` = ? AND `record` = ?",
    { run, tableName, record })
  return tonumber(rows[1].total)
end

-- `db` has three functions: transaction(list of { query, values }) returns true if everything was saved,
-- query(sql, values) returns the rows, and update(sql, values) returns how many rows changed.
function Backup.setup(db)
  db.query(SCHEMA, {})
end

-- Copies the original values of a record and changes it, in one transaction.
-- Returns "changed", or "skipped" if the record no longer has the values that wardlock read: a player may have
-- saved in the meantime, and those clothes are not overwritten. Returns nil and the reason if it fails.
-- A run changes each record only once, with all its columns: a second change needs another run. A column that does not
-- change has the same `from` and `to`. It is copied too, so undoing sees if a player changed it later.
function Backup.apply(db, run, change)
  local reason = checkChange(run, change)
  if reason then return nil, reason end

  local record = tostring(change.record)
  if countCopies(db, run, change.table, record) > 0 then
    return nil, ("%s %s: this run already changed it"):format(change.table, record)
  end

  local queries, names = {}, {}
  for i, column in ipairs(change.columns) do
    queries[i] = copyQuery(run, change, record, column)
    names[i] = column.name
  end
  local query, values = updateQuery(run, change.table, change.key, record, names, "changed", "original")
  queries[#queries + 1] = { query = query, values = values }
  if db.transaction(queries) ~= true then
    return nil, ("%s %s: the transaction failed"):format(change.table, record)
  end

  return countCopies(db, run, change.table, record) == #names and "changed" or "skipped"
end

-- Puts back the original values of a run. A record that no longer has the values that wardlock wrote is
-- not touched, because a player changed it later: it is returned in `skipped`.
function Backup.restore(db, run)
  if not isText(run, 64) then return nil, "invalid run" end
  local rows = db.query("SELECT `table_name`, `key_column`, `record`, `column_name` FROM `wardlock_backups` "
    .. "WHERE `run` = ? ORDER BY `id`", { run })

  local groups, byRecord = {}, {}
  for _, row in ipairs(rows) do
    local id = row.table_name .. "\0" .. row.record
    local group = byRecord[id]
    if not group then
      group = { table = row.table_name, key = row.key_column, record = row.record, names = {} }
      byRecord[id] = group
      groups[#groups + 1] = group
    end
    group.names[#group.names + 1] = row.column_name
  end

  local result = { restored = 0, skipped = {} }
  for _, group in ipairs(groups) do
    local query, values =
      updateQuery(run, group.table, group.key, group.record, group.names, "original", "changed")
    if db.update(query, values) > 0 then
      result.restored = result.restored + 1
    else
      result.skipped[#result.skipped + 1] = { table = group.table, record = group.record }
    end
  end
  return result
end

-- The queries that put back the original values of a record and then delete its copies. If the record changed later,
-- they do nothing, and its copies stay. They go in one transaction.
-- A player can save later the same text that the record had before. So the first query also writes the original value
-- in `changed`, and only the copies where both are equal are deleted: the ones of a record that it put back.
function Backup.undoQueries(run, tableName, key, record, names)
  local joins, conditions, values = joinCopies(run, tableName, key, record, names, "changed")
  local sets, copies, restored = {}, {}, {}
  for i, name in ipairs(names) do
    local copy = "b" .. i
    copies[i] = copy
    sets[i] = ("t.`%s` = %s.`original`, %s.`changed` = %s.`original`"):format(name, copy, copy, copy)
    restored[i] = sameText(copy .. ".`changed`", copy .. ".`original`")
  end
  local deleteJoins, original, deleteValues = joinCopies(run, tableName, key, record, names, "original")
  return {
    { query = ("UPDATE `%s` t %s SET %s WHERE %s"):format(tableName, joins, table.concat(sets, ", "), conditions),
      values = values },
    { query = ("DELETE %s FROM `%s` t %s WHERE %s AND %s"):format(table.concat(copies, ", "), tableName, deleteJoins,
      original, table.concat(restored, " AND ")), values = deleteValues },
  }
end
