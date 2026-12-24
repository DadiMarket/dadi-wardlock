-- luacheck: globals CheckCollections
-- Walks the collections of a ped in order and compares every index with the one the game gives.
-- No FiveM native is called here: everything goes through `api`, so it can be tested outside the game.
CheckCollections = {}

local MAX_FAILURES = 20

function CheckCollections.run(api, yield)
  local result = { collections = {}, checked = 0, failed = 0, failures = {} }
  for i = 0, api.collectionsCount() - 1 do
    result.collections[i + 1] = api.collectionName(i)
  end

  local function check(ok, message, ...)
    if ok then return end
    result.failed = result.failed + 1
    if #result.failures < MAX_FAILURES then
      result.failures[#result.failures + 1] = message:format(...)
    end
  end

  for _, kind in ipairs({ "component", "prop" }) do
    local game = api[kind]
    for _, slot in ipairs(game.slots) do
      local where = kind .. " " .. slot
      local global = 0
      for _, name in ipairs(result.collections) do
        for index = 0, game.count(slot, name) - 1 do
          local gotName = game.nameFromGlobal(slot, global)
          check(gotName == name, "%s global %d: collection is '%s', expected '%s'",
            where, global, tostring(gotName), name)
          local gotIndex = game.localFromGlobal(slot, global)
          check(gotIndex == index, "%s global %d: local index is %s, expected %d",
            where, global, tostring(gotIndex), index)
          local gotGlobal = game.globalFromLocal(slot, name, index)
          check(gotGlobal == global, "%s '%s' %d: global is %s, expected %d",
            where, name, index, tostring(gotGlobal), global)
          global = global + 1
        end
      end
      result.checked = result.checked + global
      local total = game.total(slot)
      check(global == total, "%s: walked %d drawables, the game says %s", where, global, tostring(total))
      if yield then yield() end
    end
  end
  return result
end
