-- A database in memory for the queries of the registry. Returns a new one each time.
return function()
  local db = { lists = {}, garments = {}, pauses = {}, transactions = 0, largest = 0, created = 0 }
  local function copy(rows)
    local result = {}
    for i, row in ipairs(rows) do
      result[i] = {}
      for key, value in pairs(row) do result[i][key] = value end
    end
    return result
  end
  -- One page of garments, in the order of the primary key.
  local function page(sql, values)
    local id, list = values[1], values[3]
    local limit = tonumber(sql:match("ORDER BY `id`, `first_list` LIMIT (%d+)$"))
    assert(limit < 1000 and #values == 3 and values[2] == id)
    local rows, result = copy(db.garments), {}
    table.sort(rows, function(a, b)
      if a.id ~= b.id then return a.id < b.id end
      return a.first_list < b.first_list
    end)
    for _, row in ipairs(rows) do
      if #result < limit and (row.id > id or row.id == id and row.first_list > list) then result[#result + 1] = row end
    end
    return result
  end
  function db.query(sql, values)
    if db.broken then error("no connection") end
    if sql:find("CREATE TABLE IF NOT EXISTS", 1, true) then
      db.created = db.created + 1
      return {}
    end
    if sql:find("FROM `wardlock_garments`", 1, true) then return page(sql, values) end
    if sql:find("FROM `wardlock_pauses`", 1, true) then
      local rows = {} -- only the columns that are asked for
      for i, row in ipairs(db.pauses) do
        rows[i] = {}
        for name in sql:match("SELECT (.-) FROM"):gmatch("`([%w_]+)`") do rows[i][name] = row[name] end
      end
      return rows
    end
    assert(sql:find("FROM `wardlock_lists`", 1, true), sql)
    return copy(db.lists)
  end
  function db.transaction(queries)
    db.transactions = db.transactions + 1
    if db.broken == "raises" then error("no connection") end
    if db.broken then return false end
    if db.during then db.during() end
    local first = queries[1].values
    for _, row in ipairs(db.lists) do if row.number == first[1] then return false end end
    assert(queries[1].query:find("INTO `wardlock_lists`", 1, true) and #first == 3)
    db.lists[#db.lists + 1] = { number = first[1], build = first[2], content = first[3] }
    local at = 2
    while queries[at] and queries[at].query:find("`wardlock_pauses`", 1, true) do
      local sql, v = queries[at].query, queries[at].values
      assert(#v == 4)
      if sql:find("INSERT INTO", 1, true) then
        db.pauses[#db.pauses + 1] = { ped = v[1], collection = v[2], first_list = v[3], known_list = v[4] }
      else
        local updated = 0
        for _, row in ipairs(db.pauses) do
          if row.ped == v[2] and row.collection == v[3] and row.first_list == v[4] then
            row.last_list, updated = v[1], updated + 1
          end
        end
        assert(updated == 1, "one pause ends")
      end
      at = at + 1
    end
    for i = at, #queries do
      local sql, rows = queries[i].query, 0
      assert(sql:find("INTO `wardlock_garments`", 1, true) and #queries[i].values == 0 and not sql:find("?", 1, true))
      for id, list, ped, kind, slot, name, index in
        sql:gmatch("%((%d+), (%d+), '([%w_]+)', '(%l+)', (%d+), X'(%x*)', (%d+)%)") do
        rows = rows + 1
        db.garments[#db.garments + 1] = { id = math.tointeger(id), first_list = math.tointeger(list), ped = ped,
          kind = kind, slot = math.tointeger(slot), local_index = math.tointeger(index),
          collection = name:gsub("%x%x", function(byte) return string.char(tonumber(byte, 16)) end) }
      end
      assert(rows > 0 and select(2, sql:gsub("%(", "")) == rows + 1, "a row was not understood")
      db.largest = math.max(db.largest, rows)
    end
    return true
  end
  return db
end
