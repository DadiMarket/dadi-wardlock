dofile("server/backup.lua")
local Backup = Wardlock.Backup

local function same(got, want) assert(got == want, ("got:  %s\nwant: %s"):format(tostring(got), tostring(want))) end
local function sameList(got, want)
  same(#got, #want)
  for i = 1, #want do same(got[i], want[i]) end
end

-- Answers the count of copies before the transaction, and the one after it.
local function counts(before, after)
  local answers = { before, after }
  return function() return { { total = table.remove(answers, 1) } } end
end

-- Remembers what it receives and answers what the test says.
local function fake(answers)
  local db = { calls = {} }
  for _, name in ipairs({ "transaction", "query", "update" }) do
    db[name] = function(a, b)
      db.calls[#db.calls + 1] = { name = name, a = a, b = b }
      local answer = answers[name]
      if type(answer) == "function" then return answer(a, b) end
      return answer
    end
  end
  return db
end

local function change(columns)
  return { table = "player_outfits", key = "id", record = 7, columns = columns }
end
local one = { { name = "props", from = "[]", to = "[1]" } }
local two = { { name = "components", from = "old", to = "new" }, { name = "props", to = "[1]" } }

-- One transaction: a copy of each column, and then the change. An empty column (NULL) has no `from`.
local db = fake({ transaction = true, query = counts(0, 2) })
same(Backup.apply(db, "run-1", change(two)), "changed")
same(#db.calls, 3)
same(db.calls[2].name, "transaction")
local queries = db.calls[2].a
same(#queries, 3)
local copy = "INSERT INTO `wardlock_backups` (`run`, `table_name`, `key_column`, `record`, `column_name`, "
  .. "`original`, `changed`) SELECT ?, ?, ?, ?, ?, `%s`, ? FROM `player_outfits` "
  .. "WHERE `id` = ? AND BINARY CONVERT(`components` USING utf8mb4) <=> BINARY CONVERT(? USING utf8mb4) "
  .. "AND `props` IS NULL"
same(queries[1].query, copy:format("components"))
sameList(queries[1].values, { "run-1", "player_outfits", "id", "7", "components", "new", "7", "old" })
same(queries[2].query, copy:format("props"))
sameList(queries[2].values, { "run-1", "player_outfits", "id", "7", "props", "[1]", "7", "old" })
local join = "JOIN `wardlock_backups` b%d ON b%d.`run` = ? AND b%d.`table_name` = ? AND b%d.`record` = ? "
  .. "AND b%d.`column_name` = ? "
local joins = join:gsub("%%d", "1") .. join:gsub("%%d", "2")
same(queries[3].query, "UPDATE `player_outfits` t " .. joins
  .. "SET t.`components` = b1.`changed`, t.`props` = b2.`changed` WHERE t.`id` = ? "
  .. "AND BINARY CONVERT(t.`components` USING utf8mb4) <=> BINARY CONVERT(b1.`original` USING utf8mb4) "
  .. "AND BINARY CONVERT(t.`props` USING utf8mb4) <=> BINARY CONVERT(b2.`original` USING utf8mb4)")
local joinValues = {
  "run-1", "player_outfits", "7", "components", "run-1", "player_outfits", "7", "props", "7",
}
sameList(queries[3].values, joinValues)
for _, i in ipairs({ 1, 3 }) do
  same(db.calls[i].name, "query")
  same(db.calls[i].a,
    "SELECT COUNT(*) AS total FROM `wardlock_backups` WHERE `run` = ? AND `table_name` = ? AND `record` = ?")
  sameList(db.calls[i].b, { "run-1", "player_outfits", "7" })
end

-- A column that does not change is copied with the same value on both sides, also an empty one.
db = fake({ transaction = true, query = counts(0, 3) })
same(Backup.apply(db, "run-1", change({ { name = "components", from = "old", to = "new" },
  { name = "props", from = "[]", to = "[]" }, { name = "hair" } })), "changed")
queries = db.calls[2].a
same(#queries, 4)
sameList(queries[2].values, { "run-1", "player_outfits", "id", "7", "props", "[]", "7", "old", "[]" })
assert(queries[3].query:find("SELECT ?, ?, ?, ?, ?, `hair`, NULL FROM", 1, true))
sameList(queries[3].values, { "run-1", "player_outfits", "id", "7", "hair", "7", "old", "[]" })
for _, item in ipairs(queries) do same(select(2, item.query:gsub("?", "")), #item.values) end

-- The record is not what wardlock read before, or it no longer exists: nothing was copied or changed.
same(Backup.apply(fake({ transaction = true, query = counts(0, 0) }), "run-1", change(one)), "skipped")

-- The transaction fails: nothing changes and the reason is returned.
local result, reason = Backup.apply(fake({ transaction = false, query = counts(0) }), "run-1", change(one))
same(result, nil)
same(reason, "player_outfits 7: the transaction failed")

-- The run already has copies of the record: it is not reported as changed, and nothing is written.
db = fake({ transaction = true, query = counts(1, 1) })
result, reason = Backup.apply(db, "run-1", change(one))
same(result, nil)
same(reason, "player_outfits 7: this run already changed it")
same(#db.calls, 1)

-- Wrong input never reaches the database.
local function rejected(run, bad, want)
  local unused = fake({})
  local got, why = Backup.apply(unused, run, bad)
  same(got, nil)
  same(why, want)
  same(#unused.calls, 0)
end
for _, run in ipairs({ "", ("x"):rep(65), 5 }) do rejected(run, change(one), "invalid run") end
rejected(nil, change(one), "invalid run")
rejected("r", nil, "invalid change")
for _, name in ipairs({ "", "a b", "a`b", "a;", ("x"):rep(65), 5 }) do
  local bad = change(one)
  bad.table = name
  rejected("r", bad, "invalid table")
  bad = change(one)
  bad.key = name
  rejected("r", bad, "invalid key")
  rejected("r", change({ { name = name, from = "a", to = "b" } }), "invalid column")
end
for _, record in ipairs({ "", ("x"):rep(192), 1.5, 0 / 0, true }) do
  local bad = change(one)
  bad.record = record
  rejected("r", bad, "invalid record")
end
rejected("r", { table = "a", key = "b", columns = one }, "invalid record")
rejected("r", change({}), "invalid columns")
rejected("r", change(nil), "invalid columns")
rejected("r", change({ "props" }), "invalid column")
rejected("r", change({ { name = "a", from = "x", to = "y" }, { name = "A", from = "x", to = "y" } }), "repeated column")
rejected("r", change({ { name = "id", from = "x", to = "y" } }), "invalid column")
rejected("r", change({ { name = "props", from = "x" } }), "invalid value")
rejected("r", change({ { name = "props", from = 5, to = "x" } }), "invalid value")
rejected("r", change({ { name = "props", from = "x", to = "x" } }), "nothing to change")
rejected("r", change({ { name = "props", from = "x", to = "x" }, { name = "hair" } }), "nothing to change")

-- Restore: one update for each record, with all its columns. The rest is reported, not touched.
local rows = {
  { table_name = "player_outfits", key_column = "id", record = "7", column_name = "components" },
  { table_name = "player_outfits", key_column = "id", record = "8", column_name = "props" },
  { table_name = "player_outfits", key_column = "id", record = "7", column_name = "props" },
  { table_name = "users", key_column = "identifier", record = "7", column_name = "skin" },
}
db = fake({ query = rows, update = function(_, values) return values[3] == "8" and 0 or 1 end })
local done = Backup.restore(db, "run-1")
same(done.restored, 2)
same(#done.skipped, 1)
same(done.skipped[1].table, "player_outfits")
same(done.skipped[1].record, "8")
same(db.calls[1].a, "SELECT `table_name`, `key_column`, `record`, `column_name` FROM `wardlock_backups` "
  .. "WHERE `run` = ? ORDER BY `id`")
sameList(db.calls[1].b, { "run-1" })
same(#db.calls, 4)
same(db.calls[2].a, "UPDATE `player_outfits` t " .. joins
  .. "SET t.`components` = b1.`original`, t.`props` = b2.`original` WHERE t.`id` = ? "
  .. "AND BINARY CONVERT(t.`components` USING utf8mb4) <=> BINARY CONVERT(b1.`changed` USING utf8mb4) "
  .. "AND BINARY CONVERT(t.`props` USING utf8mb4) <=> BINARY CONVERT(b2.`changed` USING utf8mb4)")
sameList(db.calls[2].b, joinValues)
sameList(db.calls[3].b, { "run-1", "player_outfits", "8", "props", "8" })
sameList(db.calls[4].b, { "run-1", "users", "7", "skin", "7" })

-- A run without copies restores nothing, and a wrong run is an error.
done = Backup.restore(fake({ query = {} }), "run-2")
same(done.restored, 0)
same(#done.skipped, 0)
result, reason = Backup.restore(fake({}), "")
same(result, nil)
same(reason, "invalid run")

-- The table is created only once.
db = fake({ query = {} })
Backup.setup(db)
same(#db.calls, 1)
assert(db.calls[1].a:find("^CREATE TABLE IF NOT EXISTS `wardlock_backups` %("))
