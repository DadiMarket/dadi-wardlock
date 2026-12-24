-- A database in memory for the queries of the registry. Returns a new one each time.
return function()
  local db = { lists = {}, garments = {}, transactions = 0, largest = 0, created = 0 }
  local function copy(rows)
    local result = {}
    for i, row in ipairs(rows) do
      result[i] = {}
      for key, value in pairs(row) do result[i][key] = value end
    end
    return result
  end
  function db.query(sql)
    if db.broken then error("no connection") end
    if sql:find("CREATE TABLE IF NOT EXISTS", 1, true) then
      db.created = db.created + 1
      return {}
    end
    return copy(assert(sql:find("FROM `wardlock_lists`", 1, true) and db.lists
      or sql:find("FROM `wardlock_garments`", 1, true) and db.garments, sql))
  end
  function db.transaction(queries)
    db.transactions = db.transactions + 1
    if db.broken == "raises" then error("no connection") end
    if db.broken then return false end
    if db.during then db.during() end
    local first = queries[1].values
    for _, row in ipairs(db.lists) do if row.number == first[1] then return false end end
    for i, item in ipairs(queries) do
      local columns = i == 1 and 3 or 7
      local _, marks = item.query:gsub("%?", "")
      assert(marks == #item.values and marks % columns == 0 and marks > 0, "wrong number of values")
      db.largest = math.max(db.largest, marks)
      for at = 1, #item.values, columns do
        local v = table.move(item.values, at, at + columns - 1, 1, {})
        if i == 1 then
          assert(item.query:find("INTO `wardlock_lists`", 1, true))
          db.lists[#db.lists + 1] = { number = v[1], build = v[2], content = v[3] }
        else
          assert(item.query:find("INTO `wardlock_garments`", 1, true))
          db.garments[#db.garments + 1] = { id = v[1], first_list = v[2], ped = v[3], kind = v[4], slot = v[5],
            collection = v[6], local_index = v[7] }
        end
      end
    end
    return true
  end
  return db
end
