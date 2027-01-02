-- The tables that the whole server uses, in memory, for tests/server_test.lua. It applies each query to them, and
-- raises an error for a query that it does not know.
local Json = dofile("tests/sample_json.lua")

-- The columns that information_schema shows for the tables of illenium-appearance 5.x.
local CLOTHES = {
  playerskins = { "id", "citizenid", "model", "skin" },
  player_outfits = { "id", "citizenid", "model", "components", "props" },
  management_outfits = { "id", "model", "components", "props" },
}

local function deepCopy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, item in pairs(value) do result[key] = deepCopy(item) end
  return result
end

local function marks(sql) return select(2, sql:gsub("?", "")) end

local function isFinished(row) return row.finished and 1 or 0 end

return function()
  local tables = {
    wardlock_lists = {}, wardlock_garments = {}, wardlock_pauses = {}, wardlock_corrections = {},
    wardlock_backups = {}, wardlock_kept_garments = {}, wardlock_fingerprints = {},
    playerskins = {}, player_outfits = {}, management_outfits = {},
  }
  -- onWrite(table, record) is called when a saved clothes record changes. `failClothes` makes the next transaction
  -- that changes clothes fail. `unknown` keeps the queries that were not understood: some callers catch errors.
  local db = { tables = tables, created = {}, unknown = {}, lastCopy = 0 }

  local function unknown(sql)
    db.unknown[#db.unknown + 1] = sql
    error("unknown query: " .. sql, 0)
  end

  -- All the tables as text, to see if anything changed.
  function db.dump() return Json.encode(tables) end

  local function findCopy(run, tableName, record, column)
    for i, copy in ipairs(tables.wardlock_backups) do
      if copy.run == run and copy.table_name == tableName and copy.record == tostring(record)
        and (column == nil or copy.column_name == column) then
        return copy, i
      end
    end
  end

  local function addCopy(copy)
    if findCopy(copy.run, copy.table_name, copy.record, copy.column_name) then return false end
    db.lastCopy = db.lastCopy + 1
    copy.id = db.lastCopy
    tables.wardlock_backups[#tables.wardlock_backups + 1] = copy
    return true
  end

  local function findRecord(tableName, key, record)
    for _, row in ipairs(tables[tableName]) do
      if tostring(row[key]) == tostring(record) then return row end
    end
  end

  -- The UPDATE and the DELETE of server/backup.lua, which join a record with its copies.
  local function joined(sql, values)
    local action = sql:match("^(%u+) ")
    local tableName = sql:match("^UPDATE `([%w_]+)` t JOIN") or sql:match("^DELETE [b%d, ]+ FROM `([%w_]+)` t JOIN")
    local key = sql:match(" WHERE t%.`([%w_]+)` = %?")
    if not (CLOTHES[tableName] and key and marks(sql) == #values) then unknown(sql) end
    local record, copies = values[#values], {}
    for i = 1, (#values - 1) // 4 do
      local v = 4 * i - 3
      copies[i] = findCopy(values[v], values[v + 1], values[v + 2], values[v + 3])
      if not copies[i] then return 0 end
    end
    local row = findRecord(tableName, key, record)
    if not row then return 0 end
    local conditions = 0
    local pattern = "BINARY CONVERT%(t%.`([%w_]+)` USING utf8mb4%) <=> "
      .. "BINARY CONVERT%(b(%d+)%.`(%a+)` USING utf8mb4%)"
    for column, i, side in sql:gmatch(pattern) do
      conditions = conditions + 1
      if row[column] ~= copies[tonumber(i)][side] then return 0 end
    end
    if conditions ~= #copies then unknown(sql) end
    for i in sql:gmatch("CONVERT%(b(%d+)%.`changed` USING utf8mb4%) <=> BINARY CONVERT%(b%1%.`original`") do
      local copy = copies[tonumber(i)]
      if copy.changed ~= copy.original then return 0 end
    end

    if action == "DELETE" then
      for _, copy in ipairs(copies) do
        local _, at = findCopy(copy.run, copy.table_name, copy.record, copy.column_name)
        table.remove(tables.wardlock_backups, at)
      end
      return #copies
    end
    local sets = 0
    for column, i, side in sql:match(" SET (.-) WHERE "):gmatch("t%.`([%w_]+)` = b(%d+)%.`(%a+)`") do
      row[column], sets = copies[tonumber(i)][side], sets + 1
    end
    if sets ~= #copies then unknown(sql) end
    for i in sql:gmatch("b(%d+)%.`changed` = b%1%.`original`") do
      copies[tonumber(i)].changed = copies[tonumber(i)].original
    end
    db.written[#db.written + 1] = { tableName, row.id }
    return 1
  end

  -- INSERT INTO `wardlock_backups` ... SELECT: copies one column of a record that still has the values that were read.
  local function copyColumn(sql, values)
    local column, changed, tableName, where = sql:match(
      "SELECT %?, %?, %?, %?, %?, `([%w_]+)`, (.-) FROM `([%w_]+)` WHERE (.+)$")
    if not (CLOTHES[tableName] and (changed == "?" or changed == "NULL")
      and marks(sql) == #values) then unknown(sql) end
    local at, row = changed == "NULL" and 6 or 7, nil
    for condition in (where .. " AND "):gmatch("(.-) AND ") do
      local key = condition:match("^`([%w_]+)` = %?$")
      local text = condition:match("^BINARY CONVERT%(`([%w_]+)` USING utf8mb4%) "
        .. "<=> BINARY CONVERT%(%? USING utf8mb4%)$")
      local empty = condition:match("^`([%w_]+)` IS NULL$")
      if key then
        row = findRecord(tableName, key, values[at])
        if not row then return 0 end
        at = at + 1
      elseif text then
        if row[text] ~= values[at] then return 0 end
        at = at + 1
      elseif empty then
        if row[empty] ~= nil then return 0 end
      else
        unknown(sql)
      end
    end
    local changedValue = changed == "?" and values[6] or nil
    local added = addCopy({ run = values[1], table_name = values[2], key_column = values[3], record = values[4],
      column_name = values[5], original = row[column], changed = changedValue })
    assert(added, "duplicate entry in wardlock_backups")
    return 1
  end

  local statements = {}
  local function statement(prefix, apply) statements[#statements + 1] = { prefix = prefix, apply = apply } end

  statement("INSERT INTO `wardlock_lists` (`number`, `build`, `content`) VALUES (?, ?, ?)", function(_, values)
    for _, row in ipairs(tables.wardlock_lists) do assert(row.number ~= values[1], "duplicate list") end
    tables.wardlock_lists[#tables.wardlock_lists + 1] = { number = values[1], build = values[2], content = values[3] }
    return 1
  end)
  statement("INSERT INTO `wardlock_pauses` (`ped`, `collection`, `first_list`, `known_list`)", function(_, values)
    tables.wardlock_pauses[#tables.wardlock_pauses + 1] =
      { ped = values[1], collection = values[2], first_list = values[3], known_list = values[4] }
    return 1
  end)
  statement("UPDATE `wardlock_pauses` SET `last_list` = ? WHERE", function(_, values)
    local changed = 0
    for _, row in ipairs(tables.wardlock_pauses) do
      if row.ped == values[2] and row.collection == values[3] and row.first_list == values[4] then
        row.last_list, changed = values[1], changed + 1
      end
    end
    return changed
  end)
  statement("INSERT INTO `wardlock_garments` (", function(sql)
    local added = 0
    for id, first, ped, kind, slot, hex, index in
      sql:gmatch("%((%d+), (%d+), '([%w_]+)', '(%l+)', (%d+), X'(%x*)', (%d+)%)") do
      added = added + 1
      tables.wardlock_garments[#tables.wardlock_garments + 1] = { id = math.tointeger(id),
        first_list = math.tointeger(first), ped = ped, kind = kind, slot = math.tointeger(slot),
        local_index = math.tointeger(index),
        collection = hex:gsub("%x%x", function(byte) return string.char(tonumber(byte, 16)) end) }
    end
    if added == 0 then unknown(sql) end
    return added
  end)
  statement("INSERT IGNORE INTO `wardlock_corrections` (`run`, `version`, `from_list`, `to_list`)", function(_, values)
    for _, row in ipairs(tables.wardlock_corrections) do
      if row.run == values[1] then return 0 end
    end
    tables.wardlock_corrections[#tables.wardlock_corrections + 1] =
      { run = values[1], version = values[2], from_list = values[3], to_list = values[4], finished = false }
    return 1
  end)
  local function setFinished(finished)
    return function(_, values)
      for _, row in ipairs(tables.wardlock_corrections) do
        if row.run == values[1] then
          row.finished = finished
          return 1
        end
      end
      return 0
    end
  end
  statement("UPDATE `wardlock_corrections` SET `finished_at` = CURRENT_TIMESTAMP WHERE `run` = ?", setFinished(true))
  statement("UPDATE `wardlock_corrections` SET `finished_at` = NULL WHERE `run` = ?", setFinished(false))
  statement("INSERT IGNORE INTO `wardlock_kept_garments`", function(sql, values)
    assert(#values % 8 == 0 and marks(sql) == #values)
    local added = 0
    for i = 1, #values, 8 do
      local row = { run = values[i], table_name = values[i + 1], record = values[i + 2], ped = values[i + 3],
        kind = values[i + 4], slot = values[i + 5], number = values[i + 6], list = values[i + 7] }
      local repeated = false
      for _, other in ipairs(tables.wardlock_kept_garments) do
        local equal = true
        for key, value in pairs(row) do equal = equal and (key == "list" or other[key] == value) end
        repeated = repeated or equal
      end
      if not repeated then
        tables.wardlock_kept_garments[#tables.wardlock_kept_garments + 1], added = row, added + 1
      end
    end
    return added
  end)
  statement("DELETE FROM `wardlock_kept_garments` WHERE `run` = ? AND `table_name` = ? AND `record` = ? AND NOT EXISTS",
    function(_, values)
      if findCopy(values[4], values[5], values[6]) then return 0 end
      local removed = 0
      for i = #tables.wardlock_kept_garments, 1, -1 do
        local row = tables.wardlock_kept_garments[i]
        if row.run == values[1] and row.table_name == values[2] and row.record == values[3] then
          table.remove(tables.wardlock_kept_garments, i)
          removed = removed + 1
        end
      end
      return removed
    end)
  statement("INSERT INTO `wardlock_backups` (`run`, `table_name`, `key_column`, `record`, `column_name`, "
    .. "`original`, `changed`) SELECT", copyColumn)
  -- The copies without values that server/undo.lua adds for the records that have none.
  statement("INSERT INTO `wardlock_backups` (`run`, `table_name`, `key_column`, `record`, `column_name`) SELECT",
    function(sql, values)
      local key, tableName = sql:match("SELECT %?, %?, %?, t%.`([%w_]+)`, %? FROM `([%w_]+)` t WHERE NOT EXISTS")
      if not (CLOTHES[tableName] and marks(sql) == #values) then unknown(sql) end
      local added = 0
      for _, row in ipairs(tables[tableName]) do
        if not findCopy(values[5], values[6], row[key]) then
          addCopy({ run = values[1], table_name = values[2], key_column = values[3], record = tostring(row[key]),
            column_name = values[4] })
          added = added + 1
        end
      end
      return added
    end)

  statement("DELETE FROM `wardlock_backups` WHERE `run` = ?", function(_, values)
    local removed = 0
    for i = #tables.wardlock_backups, 1, -1 do
      if tables.wardlock_backups[i].run == values[1] then
        table.remove(tables.wardlock_backups, i)
        removed = removed + 1
      end
    end
    return removed
  end)

  statement("REPLACE INTO `wardlock_fingerprints` (`id`, `model`, `textures`) VALUES ", function(sql, values)
    assert(db.created.wardlock_fingerprints and #values == 0)
    if db.failFingerprints then error("fingerprints failed", 0) end
    local rows, written = tables.wardlock_fingerprints, 0
    for id, model, textures in sql:gmatch("%((%d+), '([%w:-]+)', '([%w:-]+)'%)") do
      local at, number = #rows + 1, math.tointeger(id)
      for i, row in ipairs(rows) do if row.id == number then at = i end end
      rows[at], written = { id = number, model = model, textures = textures }, written + 1
    end
    if written == 0 then unknown(sql) end
    db.fingerprints = (db.fingerprints or 0) + written
    return written
  end)

  local function apply(sql, values)
    if sql:find("^UPDATE `[%w_]+` t JOIN") or sql:find("^DELETE b") then return joined(sql, values) end
    for _, item in ipairs(statements) do
      if sql:sub(1, #item.prefix) == item.prefix then return item.apply(sql, values) end
    end
    unknown(sql)
  end

  local function selectCorrections(sql, values)
    local all = tables.wardlock_corrections
    if sql == "SELECT `run`, `version`, `to_list`, `finished_at` IS NOT NULL AS `finished` "
      .. "FROM `wardlock_corrections` ORDER BY `id`" then
      local rows = {}
      for i, row in ipairs(all) do
        rows[i] = { run = row.run, version = row.version, to_list = row.to_list, finished = isFinished(row) }
      end
      return rows
    end
    if sql == "SELECT `run` FROM `wardlock_corrections` WHERE `version` = ? AND `finished_at` IS NOT NULL "
      .. "ORDER BY `id` DESC LIMIT 1" then
      for i = #all, 1, -1 do
        if all[i].version == values[1] and all[i].finished then return { { run = all[i].run } } end
      end
      return {}
    end
    if sql:find("DATE_FORMAT", 1, true) and sql:find("ORDER BY `id` DESC$") then
      local rows = {}
      for i = #all, 1, -1 do
        local row = all[i]
        rows[#rows + 1] = { run = row.run, version = row.version, from_list = row.from_list, to_list = row.to_list,
          finished = isFinished(row), date = "2026-01-01 10:00" }
      end
      return rows
    end
    unknown(sql)
  end

  local function selectBackups(sql, values)
    if sql == "SELECT COUNT(*) AS total FROM `wardlock_backups` WHERE `run` = ? AND `table_name` = ? "
      .. "AND `record` = ?" then
      local total = 0
      for _, copy in ipairs(tables.wardlock_backups) do
        if copy.run == values[1] and copy.table_name == values[2] and copy.record == values[3] then
          total = total + 1
        end
      end
      return { { total = total } }
    end
    if sql == "SELECT `run`, COUNT(*) AS `total` FROM `wardlock_backups` GROUP BY `run`" then
      local rows, byRun = {}, {}
      for _, copy in ipairs(tables.wardlock_backups) do
        if not byRun[copy.run] then
          byRun[copy.run] = { run = copy.run, total = 0 }
          rows[#rows + 1] = byRun[copy.run]
        end
        byRun[copy.run].total = byRun[copy.run].total + 1
      end
      return rows
    end
    local countQuery = "^SELECT COUNT%(DISTINCT `table_name`, `record`%) AS `total`, "
      .. "COUNT%(DISTINCT CASE WHEN `changed` IS NOT NULL THEN `table_name` END, `record`%) AS `changed` "
      .. "FROM `wardlock_backups` WHERE `run` = %?$"
    if sql:match(countQuery) then
      local total, changed, seenTotal, seenChanged = 0, 0, {}, {}
      for _, copy in ipairs(tables.wardlock_backups) do
        if copy.run == values[1] then
          local id = copy.table_name .. "\n" .. copy.record
          if not seenTotal[id] then seenTotal[id], total = true, total + 1 end
          if copy.changed ~= nil and not seenChanged[id] then
            seenChanged[id], changed = true, changed + 1
          end
        end
      end
      return { { total = total, changed = changed } }
    end
    local having = "HAVING MIN(`id`) > ? AND MAX(`changed` IS NOT NULL) = 1"
    if sql:find("GROUP_CONCAT", 1, true) and sql:find(having, 1, true) then
      local groups, byRecord, rows = {}, {}, {}
      for _, copy in ipairs(tables.wardlock_backups) do
        if copy.run == values[1] then
          local id = copy.table_name .. "\n" .. copy.record
          if not byRecord[id] then
            byRecord[id] = { table_name = copy.table_name, key_column = copy.key_column, record = copy.record,
              names = copy.column_name, position = copy.id, changed = copy.changed ~= nil }
            groups[#groups + 1] = byRecord[id]
          else
            local group = byRecord[id]
            group.names = group.names .. "," .. copy.column_name
            group.position = math.min(group.position, copy.id)
            group.changed = group.changed or copy.changed ~= nil
          end
        end
      end
      local limit = tonumber(sql:match("LIMIT (%d+)$"))
      for _, group in ipairs(groups) do
        if group.changed and group.position > values[2] and #rows < limit then
          group.changed = nil
          rows[#rows + 1] = deepCopy(group)
        end
      end
      return rows
    end
    unknown(sql)
  end

  -- The records of a page: the table, the records and the run are the values.
  local function selectByRecord(name, sql, values)
    local asked, rows = {}, {}
    if marks(sql) ~= #values then unknown(sql) end
    for i = 2, #values - 1 do asked[values[i]] = true end
    for _, row in ipairs(tables[name]) do
      if row.table_name == values[1] and row.run == values[#values] and asked[row.record] then
        rows[#rows + 1] = deepCopy(row)
      end
    end
    return rows
  end

  local function selectKept(sql, values)
    if sql:find("WHERE `table_name` = ? AND `record` IN", 1, true) then
      return selectByRecord("wardlock_kept_garments", sql, values)
    end
    local limit = tonumber(sql:match("LIMIT (%d+) OFFSET %?$"))
    if not limit then unknown(sql) end
    local found, rows = {}, {}
    for _, row in ipairs(tables.wardlock_kept_garments) do
      if row.run == values[1] then found[#found + 1] = row end
    end
    local function order(row)
      return ("%s\n%s\n%s\n%s\n%03d\n%06d"):format(row.table_name, row.record, row.ped, row.kind, row.slot, row.number)
    end
    table.sort(found, function(a, b) return order(a) < order(b) end)
    for i = values[2] + 1, math.min(values[2] + limit, #found) do rows[#rows + 1] = deepCopy(found[i]) end
    return rows
  end

  local function selectClothes(sql, values)
    local column, name, key = sql:match("^SELECT DISTINCT `([%w_]+)` AS `owner` FROM `([%w_]+)` WHERE `([%w_]+)` IN")
    local rows = {}
    if CLOTHES[name] then
      local asked, seen = {}, {}
      for _, record in ipairs(values) do asked[record] = true end
      for _, row in ipairs(tables[name]) do
        if asked[tostring(row[key])] and not seen[row[column]] then
          seen[row[column]], rows[#rows + 1] = true, { owner = row[column] }
        end
      end
      return rows
    end
    local names, limit
    names, name, key, limit = sql:match("^SELECT (.-) FROM `([%w_]+)` .-ORDER BY `([%w_]+)` LIMIT (%d+)$")
    if not CLOTHES[name] or (values[1] ~= nil) ~= (sql:find("WHERE `" .. key .. "` > ?", 1, true) ~= nil) then
      unknown(sql)
    end
    for _, row in ipairs(tables[name]) do -- the tests keep them in the order of their key
      if (values[1] == nil or row[key] > values[1]) and #rows < tonumber(limit) then
        local answer = {}
        for field in names:gmatch("`([%w_]+)`") do answer[field] = row[field] end
        rows[#rows + 1] = answer
      end
    end
    return rows
  end

  local function selectRegistry(sql, values)
    if sql == "SELECT `number`, `build`, `content` FROM `wardlock_lists` ORDER BY `number`" then
      return deepCopy(tables.wardlock_lists)
    end
    if sql:find("FROM `wardlock_pauses` ORDER BY `first_list`, `ped`, `collection`$") then
      local rows = deepCopy(tables.wardlock_pauses)
      table.sort(rows, function(a, b)
        return ("%06d %s %s"):format(a.first_list, a.ped, a.collection)
          < ("%06d %s %s"):format(b.first_list, b.ped, b.collection)
      end)
      return rows
    end
    local limit = tonumber(sql:match("FROM `wardlock_garments` WHERE .- ORDER BY `id`, `first_list` LIMIT (%d+)$"))
    if not limit then unknown(sql) end
    local found, rows = {}, {}
    for _, row in ipairs(tables.wardlock_garments) do
      if row.id >= values[1] and (row.id > values[2] or row.first_list > values[3]) then found[#found + 1] = row end
    end
    table.sort(found, function(a, b)
      if a.id ~= b.id then return a.id < b.id end
      return a.first_list < b.first_list
    end)
    for i = 1, math.min(limit, #found) do rows[i] = deepCopy(found[i]) end
    return rows
  end

  local function selectFingerprints(sql, values)
    local limit = tonumber(sql:match(
      "^SELECT `id`, `model`, `textures` FROM `wardlock_fingerprints` WHERE `id` > %? ORDER BY `id` LIMIT (%d+)$"))
    if not limit then unknown(sql) end
    local found, rows = deepCopy(tables.wardlock_fingerprints), {}
    table.sort(found, function(a, b) return a.id < b.id end)
    for _, row in ipairs(found) do
      if row.id > values[1] and #rows < limit then rows[#rows + 1] = row end
    end
    return rows
  end

  local function selectColumns(values)
    local rows = {}
    for _, name in ipairs(values) do
      for _, field in ipairs(CLOTHES[name] or {}) do
        rows[#rows + 1] = { name = name, field = field, kind = field == "id" and "int" or "longtext" }
      end
    end
    return rows
  end

  function db.query(sql, values)
    if db.broken then error("database read failed", 0) end
    local created = sql:match("^%s*CREATE TABLE IF NOT EXISTS `([%w_]+)`")
    if created then
      db.created[created] = true
      return {}
    end
    if sql:find("FROM `information_schema`.`COLUMNS`", 1, true) then return selectColumns(values) end
    local name = sql:match("FROM `([%w_]+)`")
    if name and name:find("^wardlock_") then
      assert(db.created[name], "the table was not created: " .. name)
      if name == "wardlock_corrections" then return selectCorrections(sql, values) end
      if name == "wardlock_kept_garments" then return selectKept(sql, values) end
      if name == "wardlock_fingerprints" then return selectFingerprints(sql, values) end
      if name == "wardlock_backups" then
        if sql:find("^SELECT DISTINCT `record`") then return selectByRecord(name, sql, values) end
        return selectBackups(sql, values)
      end
      return selectRegistry(sql, values)
    end
    return selectClothes(sql, values)
  end

  -- Runs `change` on the tables. If it raises an error, nothing changes.
  local function atomic(change)
    local before, copies = deepCopy(tables), db.lastCopy
    db.written = {}
    local ok, result = pcall(change)
    if not ok then
      for name in pairs(tables) do tables[name] = before[name] end
      db.lastCopy, db.written = copies, {}
      return false, result
    end
    for _, write in ipairs(db.written) do
      if db.onWrite then db.onWrite(write[1], write[2]) end
    end
    return true, result
  end

  function db.update(sql, values)
    local ok, result = atomic(function() return apply(sql, values) end)
    if not ok then error(result, 0) end
    return result
  end

  function db.transaction(queries)
    if db.failClothes and queries[1].query:find("`wardlock_backups`", 1, true) then
      db.failClothes = false
      return false
    end
    local unknownBefore = #db.unknown
    local ok, reason = atomic(function()
      for _, item in ipairs(queries) do apply(item.query, item.values) end
    end)
    if #db.unknown > unknownBefore then error(reason, 0) end
    return ok
  end

  return db
end
