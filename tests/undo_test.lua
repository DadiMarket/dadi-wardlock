-- luacheck: ignore 1
-- Which corrections can be undone, and the order of the steps. The queries were run on real databases.
Wardlock = {}
dofile("server/backup.lua")
dofile("server/correction.lua")
dofile("server/undo.lua")
local Undo = Wardlock.Undo
local function same(got, want, name)
  assert(got == want, ("%s: got %s, want %s"):format(name or "", tostring(got), tostring(want)))
end

local world, db, steps
local function start(corrections)
  world, steps = { corrections = corrections }, {}
  Wardlock.Correction.tables = function(_, version)
    same(version, 5)
    return { { name = "users", key = "identifier", columns = { { name = "skin" } } } }
  end
end
local function find(run) for _, row in ipairs(world.corrections) do if row.run == run then return row end end end
db = {
  query = function(sql, values)
    if sql:find("FROM `wardlock_corrections`", 1, true) then
      assert(sql:find("ORDER BY `id` DESC", 1, true))
      return world.corrections
    end
    local row = find(values[1])
    if sql:find("SELECT COUNT", 1, true) then
      return { { total = #row.copies + (row.marked or 0), changed = #row.copies } }
    end
    local rows = {}
    for i, record in ipairs(row.copies) do
      if i > values[2] then rows[#rows + 1] = { table_name = "users", key_column = "identifier", record = record,
        names = "skin,hair", position = i } end
    end
    return rows
  end,
  update = function(sql, values)
    if sql:find("^INSERT INTO `wardlock_backups`") then
      same(select(2, sql:gsub("?", "")), #values)
      steps[#steps + 1] = "mark " .. values[1]
    else
      assert(sql:find("SET `finished_at` = NULL", 1, true))
      steps[#steps + 1] = "open " .. values[1]
      find(values[1]).finished = 0
    end
    return 1
  end,
  transaction = function(queries)
    same(#queries, 3, "restore, delete the copies and delete the kept garments")
    for _, item in ipairs(queries) do same(select(2, item.query:gsub("?", "")), #item.values) end
    assert(queries[1].query:find("^UPDATE `users` t .*SET t.`skin` = b1.`original`, "
      .. "b1.`changed` = b1.`original`, t.`hair` = b2.`original`, b2.`changed` = b2.`original` "))
    assert(queries[2].query:find("^DELETE b1, b2 FROM `users` t .*t.`skin` USING utf8mb4%) <=> .*b1.`original`"))
    -- Only the copies of a record that was just put back, and not of one that was saved later with the same text.
    for _, copy in ipairs({ "b1", "b2" }) do
      assert(queries[2].query:find(("BINARY CONVERT(%s.`changed` USING utf8mb4) <=> BINARY CONVERT(%s.`original` "
        .. "USING utf8mb4)"):format(copy, copy), 1, true))
    end
    assert(queries[3].query:find("NOT EXISTS", 1, true))
    steps[#steps + 1] = "restore " .. queries[3].values[3]
    return world.fail ~= queries[3].values[3]
  end,
}
local function correction(run, finished, copies, marked)
  return { run = run, version = 5, from_list = 1, to_list = 2, finished = finished, date = "", copies = copies,
    marked = marked }
end
local function names()
  local result = {}
  for i, item in ipairs(Undo.list(db)) do result[i] = item.run end
  return table.concat(result, " ")
end

start({})
same(names(), "")
-- The last one that finished, and the ones after it that changed something.
start({ correction("d", 0, { "1" }), correction("c", 0, {}), correction("b", 1, { "2", "3" }),
  correction("a", 1, { "4" }) })
same(names(), "d b")
same(Undo.list(db)[2].records, 2)
same(select(2, Undo.run(db, "a")), "this correction cannot be undone")
same(#steps, 0)
local result = assert(Undo.run(db, "b"))
same(result.runs, 2)
same(table.concat(steps, ", "), "restore 1, mark b, open b, restore 2, restore 3", "the newest one first")
-- One that was undone hides the ones before it.
start({ correction("b", 0, {}, 5), correction("a", 1, { "4" }) })
same(names(), "")
-- If a record fails, it says which one, and it can be called again.
start({ correction("b", 1, { "2", "3" }) })
world.fail = "3"
local reason
result, reason = Undo.run(db, "b")
same(result, nil)
same(reason, "users 3: the transaction failed")
steps, world.fail = {}, nil
assert(Undo.run(db, "b"))
same(table.concat(steps, ", "), "restore 2, restore 3", "the records are only marked once")
-- Not while something else runs.
Wardlock.Correction.alone(function() same(select(2, Undo.run(db, "b")), "another correction is running") end)
print("undo: ok")
