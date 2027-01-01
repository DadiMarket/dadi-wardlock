-- Moves the saved clothes from the list they were saved with to the current one. See docs/correction.md.
Wardlock = Wardlock or {}

local Correction = {}
Wardlock.Correction = Correction

local PAGE = 100 -- records that are read at a time
local KEPT_PAGE = 500 -- oxmysql warns when it reads 1000 rows or more

local SCHEMA = [[
CREATE TABLE IF NOT EXISTS `wardlock_corrections` (
  `id` INT UNSIGNED NOT NULL AUTO_INCREMENT PRIMARY KEY,
  `run` VARCHAR(64) NOT NULL UNIQUE,
  `version` TINYINT UNSIGNED NOT NULL,
  `from_list` INT UNSIGNED NOT NULL,
  `to_list` INT UNSIGNED NOT NULL,
  `started_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
  `finished_at` TIMESTAMP NULL DEFAULT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin]]

-- The garments that a run on 5.x could not convert: their number is still of `list`, and not of the list of the run.
local KEPT = [[
CREATE TABLE IF NOT EXISTS `wardlock_kept_garments` (
  `run` VARCHAR(64) NOT NULL,
  `table_name` VARCHAR(64) NOT NULL,
  `record` VARCHAR(191) NOT NULL,
  `ped` VARCHAR(32) NOT NULL,
  `kind` VARCHAR(16) NOT NULL,
  `slot` INT NOT NULL,
  `number` BIGINT NOT NULL,
  `list` INT UNSIGNED NOT NULL,
  PRIMARY KEY (`run`, `table_name`, `record`, `ped`, `kind`, `slot`, `number`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin]]

-- How each status of the adapter and of the converter counts in the report. Any other one is uncertain.
local GROUPS = { changed = "converted", kept = "right", none = "right", missing = "missing", paused = "paused" }

-- Returns the clothing system of a version, or nil. See Illenium.system.
local function systemOf(version)
  if version == 5 or version == 6 then return Wardlock.Illenium.system(version) end
  if version == Wardlock.QbClothing.VERSION then return Wardlock.QbClothing.system() end
end
Correction.system = systemOf

function Correction.setup(db)
  db.query(SCHEMA, {})
  db.query(KEPT, {})
end

-- Returns what is left to correct, or nil: { run, version, from, to, base, interrupted }. `base` is the run that left
-- the clothes in the list `from`, or nil. `interrupted` has the later ones that did not
-- finish, also this one if it continues: { run, to }.
-- Each clothing system has its own state. In illenium-appearance, only the runs on 5.x change the numbers: 6.x saves
-- the collection, and what does not have it is from before.
function Correction.pending(db, version, current)
  local system = systemOf(version)
  local from, done, base, interrupted = 1, nil, nil, {}
  for _, row in ipairs(db.query("SELECT `run`, `version`, `to_list`, `finished_at` IS NOT NULL AS `finished` "
    .. "FROM `wardlock_corrections` ORDER BY `id`", {})) do
    local finished = row.finished == 1 or row.finished == true
    if finished and row.version == version then done = row.to_list end
    if finished and row.version == system.numbers then
      from, base, interrupted = row.to_list, row.run, {}
    elseif row.version == system.numbers then
      interrupted[#interrupted + 1] = { run = row.run, to = row.to_list }
    end
  end
  if done == current then return nil end
  local run = ("%s-%d-%d"):format(system.name, from, current)
  return { run = run, version = version, from = from, to = current, base = base, interrupted = interrupted }
end

-- Returns the tables that exist with the columns that they have, or nil and the reason.
function Correction.tables(db, version)
  local system = systemOf(version)
  local wanted, marks, names = system.tables(), {}, {}
  for i, info in ipairs(wanted) do marks[i], names[i] = "?", info.name end
  local types, sizes = {}, {}
  for _, row in ipairs(db.query("SELECT `TABLE_NAME` AS `name`, `COLUMN_NAME` AS `field`, `DATA_TYPE` AS `kind`, "
    .. "`CHARACTER_MAXIMUM_LENGTH` AS `size` FROM `information_schema`.`COLUMNS` "
    .. "WHERE `TABLE_SCHEMA` = DATABASE() AND `TABLE_NAME` IN (" .. table.concat(marks, ", ") .. ")", names)) do
    types[row.name], sizes[row.name] = types[row.name] or {}, sizes[row.name] or {}
    types[row.name][row.field], sizes[row.name][row.field] = row.kind, tonumber(row.size)
  end

  local narrow = {}
  for i, column in ipairs(system.narrowColumns(types)) do narrow[i] = column.table .. "." .. column.column end
  if #narrow > 0 then return nil, "these columns must be `text` first: " .. table.concat(narrow, ", ") end

  local found = {}
  for _, info in ipairs(wanted) do
    local has = types[info.name]
    if has and has[info.key] and (not info.model or has[info.model]) then
      local columns = {}
      for _, column in ipairs(info.columns) do
        if has[column.name] then
          columns[#columns + 1] = { name = column.name, part = column.part, size = sizes[info.name][column.name] }
        end
      end
      info.columns = columns
      if #columns > 0 then found[#found + 1] = info end
    end
  end
  return found
end

local function readPage(db, info, last)
  local names = { "`" .. info.key .. "`" }
  if info.model then names[2] = "`" .. info.model .. "`" end
  for _, column in ipairs(info.columns) do names[#names + 1] = "`" .. column.name .. "`" end
  return db.query(("SELECT %s FROM `%s` %s ORDER BY `%s` LIMIT %d"):format(table.concat(names, ", "), info.name,
    last ~= nil and "WHERE `" .. info.key .. "` > ?" or "", info.key, PAGE), { last })
end

local function garmentKey(ped, kind, slot, number)
  return ("%s %s %s %s"):format(ped, kind, tostring(slot), tostring(number))
end

-- Finds what the runs did with the records of a page. Returns the ones that this run already changed, and for each
-- record the list of its numbers, and the garments that belong to another list.
local function readOrigins(work, info, rows)
  local db, pending = work.db, work.pending
  local runs, lists = { pending.run }, {}
  for _, other in ipairs(pending.interrupted) do
    runs[#runs + 1], lists[other.run] = other.run, other.to
  end
  local values, records, origins, already = { info.name }, {}, {}, {}
  for i, row in ipairs(rows) do
    local record = tostring(row[info.key])
    records[i], values[i + 1] = "?", record
    origins[record] = { run = pending.base, list = pending.from, kept = {} }
  end
  local where = " WHERE `table_name` = ? AND `record` IN (" .. table.concat(records, ", ") .. ") AND `run` = ?"
  local function read(sql, run)
    values[#rows + 2] = run
    return db.query(sql .. where, values)
  end

  -- What an interrupted run changed is in its list. The runs are in order, so the last one stays.
  for _, run in ipairs(runs) do
    for _, row in ipairs(read("SELECT DISTINCT `record` FROM `wardlock_backups`", run)) do
      if run == pending.run then
        already[row.record] = true
      else
        origins[row.record].run, origins[row.record].list = run, lists[run]
      end
    end
  end
  local used = {}
  for _, origin in pairs(origins) do if origin.run then used[origin.run] = true end end
  for run in pairs(used) do
    for _, row in ipairs(read("SELECT `record`, `ped`, `kind`, `slot`, `number`, `list` "
      .. "FROM `wardlock_kept_garments`", run)) do
      local origin = origins[row.record]
      if origin.run == run then
        origin.kept[garmentKey(row.ped, row.kind, row.slot, row.number)] = row.list
      end
    end
  end
  return already, origins
end

local function listOf(origin, ped, garment)
  return origin.kept[garmentKey(ped, garment.kind, garment.slot, garment.number)] or origin.list
end

-- Writes which list the garments that were not converted belong to. It goes before the change of the record: if it
-- stops between the two, the next call writes the same rows again.
local function keep(work, info, record, garments)
  local marks, values = {}, {}
  for i, garment in ipairs(garments) do
    marks[i] = "(?, ?, ?, ?, ?, ?, ?, ?)"
    for _, value in ipairs({ work.report.run, info.name, record, garment.ped, garment.kind, garment.slot,
      garment.number, garment.list }) do values[#values + 1] = value end
  end
  if #marks > 0 then
    work.db.update("INSERT IGNORE INTO `wardlock_kept_garments` (`run`, `table_name`, `record`, `ped`, `kind`, "
      .. "`slot`, `number`, `list`) VALUES " .. table.concat(marks, ", "), values)
  end
end

-- Adds the garments of a column to the report. Equal ones are one line with how many times they appear.
local function count(work, record, result, kept)
  local report, lines = work.report, work.lines
  for _, garment in ipairs(result.garments) do
    local group = GROUPS[garment.status] or "uncertain"
    report.garments[group] = report.garments[group] + 1
    if group ~= "right" then
      local list = listOf(work.origin, result.ped, garment)
      if group ~= "converted" and garment.slot and garment.number then
        kept[#kept + 1] = { ped = result.ped, kind = garment.kind, slot = garment.slot, number = garment.number,
          list = list }
      end
      local id = ("%s %d %s"):format(garment.status, list,
        garmentKey(result.ped, garment.kind, garment.slot, garment.number))
      if not lines[id] then
        lines[id] = { group = group, status = garment.status, ped = result.ped, kind = garment.kind,
          slot = garment.slot, number = garment.number, list = list, to = garment.to, count = 0, example = record }
        report.list[#report.list + 1] = lines[id]
      end
      lines[id].count = lines[id].count + 1
    end
  end
  local last = report.problems[#report.problems]
  local repeated = last and last.record == record and last.reason == result.problem -- by another column
  if result.problem and result.problem ~= "empty" and not repeated then
    report.problems[#report.problems + 1] = { record = record, reason = result.problem }
  end
end

-- Converts one record. Returns its columns and the garments that keep their number, or nil and the reason if a column
-- does not fit. If one changes, it returns them all, because the copies must have the whole record. If not, none.
local function convertRecord(work, info, row, record)
  local columns, kept, changed = {}, {}, false
  for _, column in ipairs(info.columns) do
    local text = row[column.name]
    local result
    if text ~= nil and type(text) ~= "string" then
      result = { garments = {}, problem = "it cannot be read" }
    else
      result = work.system.convert(column.part, text, info.model and row[info.model], work.convert, work.json)
    end
    count(work, record, result, kept)
    local to = result.text or text
    if to ~= text then
      changed = true
      if column.size and #to > column.size then
        return nil, ("`%s` is too small for the new text"):format(column.name)
      end
    end
    columns[#columns + 1] = { name = column.name, from = text, to = to }
  end
  return changed and columns or {}, kept
end

local function correctTable(work, info)
  local db, report = work.db, work.report
  local records, last = report.records, nil
  repeat
    local rows = readPage(db, info, last)
    local already, origins = {}, {}
    if #rows > 0 then already, origins = readOrigins(work, info, rows) end
    for _, row in ipairs(rows) do
      last = row[info.key]
      -- The converter always gives the numbers of the current list.
      if work.registry.current ~= report.to then return "the clothing changed again during the correction" end
      records.read = records.read + 1
      local record = info.name .. " " .. tostring(last)
      if already[tostring(last)] then
        records.already = records.already + 1
      else
        work.origin = origins[tostring(last)]
        local changes, reason = convertRecord(work, info, row, record)
        if changes then
          -- On 6.x the number does not change, so it stays in the list of the last run on 5.x.
          if work.keeps and not report.dryRun then keep(work, info, tostring(last), reason) end
          reason = nil
        end
        local result = changes and #changes == 0 and "unchanged" or nil
        if changes and not result then
          if report.dryRun then
            result = "changed"
          else
            result, reason = Wardlock.Backup.apply(db, report.run,
              { table = info.name, key = info.key, record = last, columns = changes })
          end
        end
        result = result or "failed"
        records[result] = records[result] + 1
        if result == "skipped" then reason = "it was saved during the correction, and it was not changed" end
        if reason then report.problems[#report.problems + 1] = { record = record, reason = reason } end
      end
    end
  until #rows < PAGE
end

local function run(deps, options)
  local db, registry, version = deps.db, deps.registry, options.version
  local system = systemOf(version)
  local keeps = system.numbers == version -- its clothes only have numbers, and the ones that stay are of an older list
  local to = registry.current
  if to == 0 then return nil, "there is no clothing list yet" end
  local pending = Correction.pending(db, version, to)
  if not pending then return nil, "there is nothing to correct" end
  if not registry:list(pending.from) then return nil, ("list %d does not exist"):format(pending.from) end
  local tables, narrow = Correction.tables(db, version)
  if not tables then return nil, narrow end

  local report = {
    run = pending.run, from = pending.from, to = to, dryRun = options.dryRun == true, finished = false,
    records = { read = 0, changed = 0, unchanged = 0, already = 0, skipped = 0, failed = 0 },
    garments = { converted = 0, right = 0, missing = 0, paused = 0, uncertain = 0 },
    list = {}, problems = {},
  }
  if not report.dryRun then
    db.update("INSERT IGNORE INTO `wardlock_corrections` (`run`, `version`, `from_list`, `to_list`) "
      .. "VALUES (?, ?, ?, ?)", { report.run, version, report.from, to })
  end

  local converter = Wardlock.Converter.new(registry:source())
  local work = {
    db = db, registry = registry, system = system, keeps = keeps, json = deps.json, report = report, lines = {},
    pending = pending,
  }
  function work.convert(ped, kind, slot, number)
    local list = listOf(work.origin, ped, { kind = kind, slot = slot, number = number })
    return converter:convert(list, ped, kind, slot, number)
  end
  for _, info in ipairs(tables) do
    report.stopped = correctTable(work, info)
    if report.stopped then break end
  end

  -- With only numbers, a skipped record can still have the numbers of the old list, so it has to be tried again.
  local left = report.records.failed + (keeps and report.records.skipped or 0)
  if not report.dryRun and not report.stopped and left == 0 then
    report.finished = db.update("UPDATE `wardlock_corrections` SET `finished_at` = CURRENT_TIMESTAMP WHERE `run` = ?",
      { report.run }) > 0
  end
  return report
end

-- Returns the IDs that the clothing system uses for the players who have saved garments of the packs that are paused
-- now and on the server. The last finished run wrote them in `wardlock_kept_garments`.
function Correction.pausedPlayers(db, registry, version)
  local last
  for _, row in ipairs(db.query("SELECT `run` FROM `wardlock_corrections` WHERE `version` = ? "
    .. "AND `finished_at` IS NOT NULL ORDER BY `id` DESC LIMIT 1", { version })) do last = row.run end
  local converter = Wardlock.Converter.new(registry:source())
  local records, seen, offset, paused = {}, {}, 0, {}
  for _, pack in ipairs(registry:paused()) do
    if pack.differences then paused[pack.ped .. "\n" .. pack.collection] = true end
  end
  while last do
    local rows = db.query("SELECT `table_name`, `record`, `ped`, `kind`, `slot`, `number`, `list` "
      .. "FROM `wardlock_kept_garments` WHERE `run` = ? "
      .. "ORDER BY `table_name`, `record`, `ped`, `kind`, `slot`, `number` LIMIT " .. KEPT_PAGE .. " OFFSET ?",
      { last, offset })
    for _, row in ipairs(rows) do
      local garment = converter:convert(row.list, row.ped, row.kind, row.slot, row.number)
      local id = row.table_name .. "\n" .. row.record
      if not seen[id] and garment.collection and paused[row.ped .. "\n" .. garment.collection] then
        local list = records[row.table_name] or {}
        records[row.table_name], seen[id], list[#list + 1] = list, true, row.record
      end
    end
    offset = offset + #rows
    if #rows < KEPT_PAGE then break end
  end

  local players, known = {}, {}
  for _, info in ipairs(systemOf(version).tables()) do
    local list = info.owner and records[info.name] or {}
    for first = 1, #list, PAGE do
      local values = table.move(list, first, math.min(first + PAGE - 1, #list), 1, {})
      for _, row in ipairs(db.query(("SELECT DISTINCT `%s` AS `owner` FROM `%s` WHERE `%s` IN (%s)"):format(
        info.owner, info.name, info.key, ("?, "):rep(#values - 1) .. "?"), values)) do
        if row.owner ~= nil and not known[row.owner] then
          known[row.owner], players[#players + 1] = true, row.owner
        end
      end
    end
  end
  return players
end

-- A player saved a record again, so all its numbers are of the current list: the next correction must not read any of
-- them with an older one. Only the rows of the last finished run on 5.x are read, and undoing it needs the older ones.
-- Returns how many garments it forgets.
function Correction.saved(db, name, record)
  return db.update("DELETE FROM `wardlock_kept_garments` WHERE `table_name` = ? AND `record` = ? AND `run` = ("
    .. "SELECT `run` FROM `wardlock_corrections` WHERE `version` = 5 AND `finished_at` IS NOT NULL "
    .. "ORDER BY `id` DESC LIMIT 1)", { name, tostring(record) })
end

local running = false

-- Calls a function while no correction runs. Returns its two results, or nil and the reason.
function Correction.alone(work)
  if running then return nil, "another correction is running" end
  running = true
  local ok, result, reason = pcall(work)
  running = false
  if not ok then return nil, tostring(result) end
  return result, reason
end

-- Corrects all the records, or only says what it would do with `dryRun`. It waits, so it must run in a thread.
-- deps: db, registry, json, and configErrors, the list of Wardlock.checkConfig. options: version, dryRun. `version` is
-- 5 or 6 for illenium-appearance, and QbClothing.VERSION for qb-clothing.
-- Returns the report, or nil and the reason. If it does not finish, the next call continues it.
function Correction.run(deps, options)
  if #deps.configErrors > 0 then return nil, "config.lua is not valid: " .. table.concat(deps.configErrors, "; ") end
  if not systemOf(options.version) then return nil, "the clothing system is not known" end
  return Correction.alone(function() return run(deps, options) end)
end
