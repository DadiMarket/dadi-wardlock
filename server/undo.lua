-- Undoes the last corrections. See "Undoing a correction" in docs/correction.md. No natives.
local Undo = {}
Wardlock.Undo = Undo

local PAGE = 500 -- records in one query

-- How many records have copies of a correction, and how many have one of `mark`, where no column has a value. A record
-- that the correction changed can have a column without a value too, if it was empty.
local function countRecords(db, run)
  local row = db.query("SELECT COUNT(DISTINCT `table_name`, `record`) AS `total`, COUNT(DISTINCT "
    .. "CASE WHEN `changed` IS NOT NULL THEN `table_name` END, `record`) AS `changed` FROM `wardlock_backups` "
    .. "WHERE `run` = ?", { run })[1]
  local changed = tonumber(row.changed)
  return changed, tonumber(row.total) - changed
end

-- Returns the corrections that can be undone, the newest first: the last one that finished and the ones after it.
-- Each one is { run, version, from, to, finished, date, records }. After undoing one that finished, the one before is
-- not in the list: the records that kept the numbers of the newer list would be mixed.
function Undo.list(db)
  local result = {}
  for _, row in ipairs(db.query("SELECT `run`, `version`, `from_list`, `to_list`, `finished_at` IS NOT NULL AS "
    .. "`finished`, DATE_FORMAT(`started_at`, '%Y-%m-%d %H:%i') AS `date` FROM `wardlock_corrections` "
    .. "ORDER BY `id` DESC", {})) do
    local records, marked = countRecords(db, row.run)
    local finished = row.finished == 1 or row.finished == true
    if finished or records > 0 then
      result[#result + 1] = { run = row.run, version = row.version, from = row.from_list, to = row.to_list,
        finished = finished, date = row.date, records = records }
    end
    if finished or marked > 0 then break end
  end
  return result
end

-- The records without a copy already had the numbers of the new list, or were saved after the correction. They get a
-- copy without values, so the next correction reads them with that list, like the records of an interrupted one.
local function mark(db, correction)
  local tables, reason = Wardlock.Correction.tables(db, correction.version)
  if not tables then error(reason, 0) end
  for _, info in ipairs(tables) do
    db.update(("INSERT INTO `wardlock_backups` (`run`, `table_name`, `key_column`, `record`, `column_name`) "
      .. "SELECT ?, ?, ?, t.`%s`, ? FROM `%s` t WHERE NOT EXISTS (SELECT 1 FROM `wardlock_backups` b "
      .. "WHERE b.`run` = ? AND b.`table_name` = ? AND b.`record` = CAST(t.`%s` AS CHAR))"):format(
      info.key, info.name, info.key),
      { correction.run, info.name, info.key, info.columns[1].name, correction.run, info.name })
  end
end

local function undo(db, correction)
  if correction.finished then
    mark(db, correction)
    -- From here it is like an interrupted correction, so the server can stop at any point.
    db.update("UPDATE `wardlock_corrections` SET `finished_at` = NULL WHERE `run` = ?", { correction.run })
  end
  local last, read = 0, 0
  repeat
    local rows = db.query("SELECT `table_name`, `key_column`, `record`, GROUP_CONCAT(`column_name`) AS `names`, "
      .. "MIN(`id`) AS `position` FROM `wardlock_backups` WHERE `run` = ? GROUP BY `table_name`, `key_column`, "
      .. "`record` HAVING MIN(`id`) > ? AND MAX(`changed` IS NOT NULL) = 1 ORDER BY `position` LIMIT " .. PAGE,
      { correction.run, last })
    for _, row in ipairs(rows) do
      local names = {}
      for name in row.names:gmatch("[^,]+") do names[#names + 1] = name end
      local queries = Wardlock.Backup.undoQueries(correction.run, row.table_name, row.key_column, row.record, names)
      -- Only if its copies were deleted, so only if it went back to the numbers of before.
      queries[#queries + 1] = {
        query = "DELETE FROM `wardlock_kept_garments` WHERE `run` = ? AND `table_name` = ? AND `record` = ? "
          .. "AND NOT EXISTS (SELECT 1 FROM `wardlock_backups` b WHERE b.`run` = ? AND b.`table_name` = ? "
          .. "AND b.`record` = ?)",
        values = { correction.run, row.table_name, row.record, correction.run, row.table_name, row.record },
      }
      if db.transaction(queries) ~= true then
        error(("%s %s: the transaction failed"):format(row.table_name, row.record), 0)
      end
      last = row.position
    end
    read = read + #rows
  until #rows < PAGE
  return read
end

-- Undoes a correction of Undo.list, and first the newer ones. What a player saved later is not touched.
-- Returns { runs, restored, kept }: `kept` is how many records changed later. Or nil and the reason. If it does not
-- finish, it can be called again.
function Undo.run(db, run)
  return Wardlock.Correction.alone(function()
    local chosen, found = {}, false
    for _, correction in ipairs(Undo.list(db)) do
      chosen[#chosen + 1] = correction
      found = correction.run == run
      if found then break end
    end
    if not found then return nil, "this correction cannot be undone" end
    local result = { runs = #chosen, restored = 0, kept = 0 }
    for _, correction in ipairs(chosen) do
      local read = undo(db, correction)
      local kept = countRecords(db, correction.run)
      result.restored, result.kept = result.restored + read - kept, result.kept + kept
    end
    return result
  end)
end

-- The corrections that have copies, the newest first: { run, from, to, finished, date, copies, reason }. `reason` says
-- why they cannot be deleted, or is nil. See "How long the copies are kept" in docs/backup.md.
function Undo.copies(db)
  local totals, result = {}, {}
  for _, row in ipairs(db.query("SELECT `run`, COUNT(*) AS `total` FROM `wardlock_backups` GROUP BY `run`", {})) do
    totals[row.run] = tonumber(row.total)
  end
  local finished = 0 -- how many that finished are newer than the one of this row
  local after = {} -- for each version, the correction that finished after the one of this row
  for _, row in ipairs(db.query("SELECT `run`, `version`, `from_list`, `to_list`, `finished_at` IS NOT NULL AS "
    .. "`finished`, DATE_FORMAT(`started_at`, '%Y-%m-%d %H:%i') AS `date` FROM `wardlock_corrections` "
    .. "ORDER BY `id` DESC", {})) do
    local isFinished = row.finished == 1 or row.finished == true
    local reason
    if finished == 0 or (finished == 1 and not isFinished) then
      reason = "undoing the last correction needs them"
    elseif not isFinished then
      -- The next one started from what this one changed. If that one could still put its records back without these
      -- copies, nobody would know which list their numbers belong to.
      local other = after[row.version]
      if not other then
        reason = "the next correction needs them"
      elseif totals[other] then
        reason = "first delete the copies of " .. other
      end
    end
    if totals[row.run] then
      result[#result + 1] = { run = row.run, from = row.from_list, to = row.to_list, finished = isFinished,
        date = row.date, copies = totals[row.run], reason = reason }
    end
    if isFinished then finished, after[row.version] = finished + 1, row.run end
  end
  return result
end

-- Deletes the copies of a correction of Undo.copies. Returns how many, or nil and the reason.
-- It is one query, so it never leaves a record with only some of its columns.
function Undo.deleteCopies(db, run)
  return Wardlock.Correction.alone(function()
    for _, correction in ipairs(Undo.copies(db)) do
      if correction.run == run then
        if correction.reason then return nil, correction.reason end
        return db.update("DELETE FROM `wardlock_backups` WHERE `run` = ?", { run })
      end
    end
    return nil, "this correction has no copies"
  end)
end
