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
    if sql:find("GROUP BY `run`", 1, true) then
      local rows = {}
      for _, item in ipairs(world.corrections) do
        local total = #item.copies + (item.marked or 0)
        if total > 0 then rows[#rows + 1] = { run = item.run, total = total } end
      end
      return rows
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
    elseif sql == "DELETE FROM `wardlock_backups` WHERE `run` = ?" then
      local row = find(values[1])
      local total = #row.copies + (row.marked or 0)
      row.copies, row.marked = {}, nil
      steps[#steps + 1] = "delete " .. values[1]
      return total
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
-- Which copies can be deleted. The newest correction goes first, and `reason` says why one cannot.
local function copies()
  local list = {}
  for i, item in ipairs(Undo.copies(db)) do list[i] = item.run .. (item.reason and "!" or "") end
  return table.concat(list, " ")
end
local function six(item) item.version = 6 return item end
start({})
same(copies(), "")
start({ correction("b", 0, { "1" }), correction("a", 1, { "2" }) })
same(copies(), "b! a!", "with one that finished, everything is needed")
start({ correction("f", 0, { "1" }), correction("e", 1, { "2" }), correction("d", 0, { "3" }),
  correction("c", 1, { "4", "5" }, 1), correction("b", 0, { "6" }), correction("a", 1, { "7" }) })
same(copies(), "f! e! d! c b! a")
same(Undo.copies(db)[4].copies, 3)
assert(Undo.copies(db)[5].reason:find("first delete the copies of c", 1, true))
for _, run in ipairs({ "f", "e", "d", "b", "other", "" }) do
  local done, why = Undo.deleteCopies(db, run)
  same(done, nil)
  assert(type(why) == "string")
end
same(#steps, 0, "nothing was deleted")
same(Undo.deleteCopies(db, "c"), 3)
same(Undo.deleteCopies(db, "b"), 1)
same(table.concat(steps, ", "), "delete c, delete b")
same(copies(), "f! e! d! a", "without copies, it is not in the list")
same(select(2, Undo.deleteCopies(db, "c")), "this correction has no copies")
same(names(), "f e", "the last ones can still be undone")
-- After a change to 6.x, an interrupted correction of 5.x still says which list its records belong to.
start({ six(correction("d", 1, { "1" })), six(correction("c", 1, { "2" })), correction("b", 0, { "3" }),
  correction("a", 1, { "4" }) })
same(copies(), "d! c b! a")
assert(Undo.deleteCopies(db, "c"))
same(copies(), "d! b! a")
Wardlock.Correction.alone(function()
  same(select(2, Undo.deleteCopies(db, "a")), "another correction is running")
end)

-- Not while something else runs.
start({ correction("b", 1, { "2", "3" }) })
Wardlock.Correction.alone(function() same(select(2, Undo.run(db, "b")), "another correction is running") end)
print("undo: ok")
