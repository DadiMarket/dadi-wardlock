-- Random changes of the clothing and of the saved clothes, as a server can have them. A model that does not use the
-- code under test says which garment each saved record is, and is compared after each correction and undo.
return function(H, ok, version)
  local db, same, Saves, Undo = H.db, H.same, Wardlock.Saves, Wardlock.Undo
  local BASE = { "", jacket = 8, hat = 4, hair = 3 }
  local PACKS = {
    { "a", jacket = 5, hat = 2, hair = 2 },
    { "b", jacket = 4, hat = 3, hair = 1 },
    { "c", jacket = 6, hat = 1, hair = 2 },
    { "d", jacket = 3, hat = 2, hair = 1 },
  }
  H.version = version
  local TABLES = {}
  for _, name in ipairs({ "playerskins", "users", "player_outfits", "management_outfits" }) do
    if H.has(name) then TABLES[#TABLES + 1] = name end
  end

  local function world(registry)
    return { registry = registry, automatic = H.automatic(registry), packs = { BASE }, records = {}, lastId = 0,
      runs = {}, history = {}, banned = {}, count = {} }
  end

  local function tally(state, name) state.count[name] = (state.count[name] or 0) + 1 end

  local function on(state, pack)
    for _, other in ipairs(state.packs) do if other[1] == pack then return true end end
    return false
  end

  -- A player can only choose what is on the server. wardlock takes a number that a removed garment of the same record
  -- and slot still has as that garment (the limit in docs/correction.md), so the model does not choose those.
  local function key(record) return record.table .. " " .. record.id end

  local function choose(state, record, kind)
    for _ = 1, 20 do
      local pack = state.packs[math.random(#state.packs)]
      local index = math.random(0, pack[kind] - 1)
      local number = H.number(state.packs, pack[1], kind, index)
      local banned = record and state.banned[key(record)]
      if not (banned and banned[kind .. number]) then return { pack[1], index } end
    end
  end

  local function wear(state, record)
    local worn = {}
    for _, kind in ipairs(H.KINDS) do
      local old = record and record.items[kind]
      -- A save changes some garments, and keeps the others as they are.
      if not old or math.random() < 0.6 then worn[kind] = choose(state, record, kind) end
    end
    return worn
  end

  local function newRecord(state)
    state.lastId = state.lastId + 1
    local name = TABLES[math.random(#TABLES)]
    local id = name == "users" and ("char" .. state.lastId .. ":x") or state.lastId
    local model = (name ~= "users" and math.random() < 0.25) and H.F or H.M
    return H.record(state.packs, name, id, wear(state), model)
  end

  local function copy(record)
    local result = { table = record.table, id = record.id, model = record.model, items = {} }
    for kind, item in pairs(record.items) do
      result.items[kind] = { pack = item.pack, index = item.index, number = item.number }
    end
    return result
  end

  -- Another list: packs are added, removed or moved.
  local function change(state)
    local packs = { table.unpack(state.packs) }
    local missing = {}
    for _, pack in ipairs(PACKS) do
      if not on(state, pack[1]) then missing[#missing + 1] = pack end
    end
    local what = math.random(3)
    if (what == 1 or #packs == 1) and #missing > 0 then
      table.insert(packs, math.random(2, #packs + 1), missing[math.random(#missing)])
    elseif what == 2 and #packs > 1 then
      table.remove(packs, math.random(2, #packs))
    elseif #packs > 2 then
      local pack = table.remove(packs, math.random(2, #packs))
      table.insert(packs, math.random(2, #packs + 1), pack)
    else
      return false
    end
    local before = state.registry.current
    local after = H.register(state.registry, packs)
    state.packs = packs
    if after == before then return false end
    Saves.close("the clothing changed, and the saved clothes are not corrected yet") -- as server/main.lua does
    tally(state, "lists")
    return true
  end

  -- The automatic correction of the server, which stops after `limit` writes if it is not nil.
  local function correct(state, limit)
    local pending = Wardlock.Correction.pending(db, version, state.registry.current)
    local run = pending and pending.run
    if run then
      local known = false
      for _, other in ipairs(state.runs) do known = known or other == run end
      if not known then state.runs[#state.runs + 1] = run end
      state.history[run] = state.history[run] or {}
      for _, record in ipairs(state.records) do
        for kind, item in pairs(record.items) do
          if not on(state, item.pack) then
            local id = key(record)
            state.banned[id] = state.banned[id] or {}
            state.banned[id][kind .. item.number] = true
          end
        end
      end
    end

    state.automatic.deps.db = limit and H.flaky(limit) or db
    state.automatic:run()
    state.automatic.deps.db = db
    local finished = Saves.canSave({})
    local messages = state.automatic.messages
    assert(finished or limit, "the correction did not end: " .. tostring(messages[#messages]))

    local rows = H.read(state.records)
    for i, record in ipairs(state.records) do
      local want = H.settled(record, state.packs)
      local row = rows[key(record)]
      if H.matches(row, want) then
        local moved = false
        for kind, item in pairs(want.items) do
          local old = record.items[kind]
          if old.number ~= item.number then
            moved = true
            local banned = state.banned[key(record)]
            if banned and banned[kind .. old.number] then tally(state, "returned") end
          end
        end
        if moved then
          assert(run, "a record moved without a correction")
          state.history[run][key(record)] = { original = copy(record), changed = copy(want) }
        end
        state.records[i] = want
      elseif finished or not H.matches(row, record) then
        H.differ(row, want, "after a correction")
      end
    end
    H.compare(state.records, "after a correction")
    if run then tally(state, finished and "corrections" or "interrupted corrections") end
  end

  -- Undoes one of the corrections of Undo.list, and first the newer ones.
  local function undo(state, limit)
    local list = Undo.list(db)
    if #list == 0 then return end
    local chosen = list[math.random(#list)].run
    state.automatic.deps.db = limit and H.flaky(limit) or db
    local result, reason = state.automatic:undo(chosen)
    state.automatic.deps.db = db
    assert(result or (limit and reason == H.DIED), "the undo failed: " .. tostring(reason))
    assert(not Saves.canSave({}), "saves must be closed after an undo")

    local rows = H.read(state.records)
    for i, record in ipairs(state.records) do
      local row = rows[key(record)]
      -- The states that the record goes through, from today to the oldest one.
      local states, undone = { record }, {}
      for r = #state.runs, 1, -1 do
        local run = state.runs[r]
        local history, last = state.history[run][key(record)], states[#states]
        if history and H.matches(row and H.columns(last), history.changed) then
          states[#states + 1] = history.original
          undone[#states] = run
        end
        if run == chosen then break end
      end
      local reached
      for at = #states, 1, -1 do
        if H.matches(row, states[at]) then
          reached = at
          break
        end
      end
      if not reached or (result and reached ~= #states) then
        H.differ(row, states[result and #states or 1], "after an undo")
      end
      for at = 2, reached do state.history[undone[at]][key(record)] = nil end
      state.records[i] = copy(states[reached])
    end
    H.compare(state.records, "after an undo")
    tally(state, result and "undos" or "interrupted undos")
  end

  -- An administrator deletes old copies. Those corrections cannot put anything back, and the rest works as before.
  local function deleteCopies(state)
    for _, item in ipairs(Undo.copies(db)) do
      if math.random() < 0.5 then
        local deleted = Undo.deleteCopies(db, item.run)
        same(deleted ~= nil, item.reason == nil, "deleting the copies of " .. item.run)
        if deleted then
          state.history[item.run] = {}
          tally(state, "deleted copies")
          return
        end
      end
    end
  end

  local function play(state)
    if math.random() < 0.15 then deleteCopies(state) end
    local roll = math.random(100)
    local limit = math.random() < 0.4 and math.random(0, 12) or nil
    if roll <= 30 then
      -- The server corrects right after a new list, but it can stop before that.
      if change(state) and math.random() < 0.85 then correct(state, limit) end
    elseif roll <= 45 then
      correct(state, limit)
    elseif roll <= 60 then
      undo(state, limit)
    elseif roll <= 68 then
      if #state.records > 6 then
        local record = table.remove(state.records, math.random(#state.records))
        db.update(("DELETE FROM `%s` WHERE `%s` = ?"):format(record.table,
          record.table == "users" and "identifier" or "id"), { record.id })
        tally(state, "deleted")
      end
    elseif not Saves.canSave({}) then
      -- Players cannot save until the next correction ends.
      correct(state)
    elseif math.random() < 0.7 then
      local at = math.random(#state.records)
      local record = state.records[at]
      local saved = copy(record)
      for kind, garment in pairs(wear(state, record)) do
        if record.items[kind] then
          saved.items[kind] = { pack = garment[1], index = garment[2],
            number = H.number(state.packs, garment[1], kind, garment[2]) }
        end
      end
      H.save(saved)
      state.records[at] = saved
      tally(state, "saves")
    else
      local record = newRecord(state)
      H.insert({ record })
      state.records[#state.records + 1] = record
      tally(state, "new records")
    end
  end

  local function run(seed, steps)
    math.randomseed(seed)
    for _, name in ipairs({ "wardlock_lists", "wardlock_garments", "wardlock_pauses", "wardlock_corrections",
      "wardlock_kept_garments", "wardlock_backups", table.unpack(TABLES) }) do
      db.update("DELETE FROM `" .. name .. "`")
    end
    local state = world(Wardlock.Registry.load(db))
    Saves.close()
    local step = 0
    local good, problem = pcall(function()
      state.packs = { BASE, PACKS[1], PACKS[2] }
      H.register(state.registry, state.packs)
      for _ = 1, 16 do state.records[#state.records + 1] = newRecord(state) end
      H.insert(state.records)
      correct(state)
      for i = 1, steps do
        step = i
        play(state)
      end
      -- At the end, every pack comes back, and every garment must be the same one.
      step = steps + 1
      state.packs = { BASE, PACKS[4], PACKS[2], PACKS[3], PACKS[1] }
      H.register(state.registry, state.packs)
      Saves.close("the clothing changed")
      correct(state)
    end)
    if not good then
      error(("random changes failed with seed %d at step %d (repeat it with WARDLOCK_TEST_SEED=%d): %s"):format(seed,
        step, seed, tostring(problem)), 0)
    end
    return state.count
  end

  H.reset(version)
  local chosen = os.getenv("WARDLOCK_TEST_SEED")
  local seeds = chosen and { (assert(math.tointeger(tonumber(chosen)), "WARDLOCK_TEST_SEED must be an integer")) }
    or { 20260101, 7, 4242 }
  local total = {}
  for _, seed in ipairs(seeds) do
    io.stderr:write("random changes, seed ", seed, "\n")
    for name, times in pairs(run(seed, 60)) do total[name] = (total[name] or 0) + times end
  end
  local summary = {}
  for _, name in ipairs({ "lists", "corrections", "interrupted corrections", "undos", "interrupted undos", "saves",
    "new records", "deleted", "deleted copies", "returned" }) do
    -- With the usual seeds, every kind of change must happen.
    assert(chosen or (total[name] or 0) > 0, "the random changes never had: " .. name)
    summary[#summary + 1] = ("%d %s"):format(total[name] or 0, name)
  end
  ok("random changes, version " .. version .. ": " .. table.concat(summary, ", "))
end
