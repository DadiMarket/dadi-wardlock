-- luacheck: globals CheckCollections
dofile("tools/check-collections/logic.lua")

-- counts[collection][slot] is the number of drawables; it builds a correct game by default.
local function fake(names, counts, slots)
  local function kind()
    local k = { slots = slots }
    function k.count(slot, name) return counts[name][slot] or 0 end
    function k.total(slot)
      local n = 0
      for _, name in ipairs(names) do n = n + k.count(slot, name) end
      return n
    end
    local function find(slot, global)
      for _, name in ipairs(names) do
        if global < k.count(slot, name) then return name, global end
        global = global - k.count(slot, name)
      end
    end
    function k.nameFromGlobal(slot, global) return (find(slot, global)) end
    function k.localFromGlobal(slot, global) return (select(2, find(slot, global))) end
    function k.globalFromLocal(slot, name, index)
      local n = 0
      for _, other in ipairs(names) do
        if other == name then return n + index end
        n = n + k.count(slot, other)
      end
      return -1
    end
    return k
  end
  return {
    collectionsCount = function() return #names end,
    collectionName = function(i) return names[i + 1] end,
    component = kind(),
    prop = kind(),
  }
end
local names = { "", "dlc", "my_pack" }
local counts = { [""] = { [0] = 3, [11] = 2 }, dlc = { [11] = 4 }, my_pack = { [0] = 1, [11] = 5 } }
local function game() return fake(names, counts, { 0, 11 }) end
local run = CheckCollections.run

local yields = 0
local ok = run(game(), function() yields = yields + 1 end)
assert(ok.failed == 0 and #ok.failures == 0)
assert(ok.checked == 30, ok.checked)
assert(yields == 4, yields)
assert(#ok.collections == 3 and ok.collections[1] == "" and ok.collections[3] == "my_pack")
assert(run(game()).failed == 0, "yield is optional")

local g = game()
g.component.nameFromGlobal = function(slot, i)
  if slot == 11 and i == 6 then return "x" end
  return game().component.nameFromGlobal(slot, i)
end
local r = run(g)
assert(r.failed == 1 and r.failures[1] == "component 11 global 6: collection is 'x', expected 'my_pack'", r.failures[1])

g = game()
g.prop.localFromGlobal = function(slot, i)
  if slot == 0 and i == 3 then return nil end
  return game().prop.localFromGlobal(slot, i)
end
r = run(g)
assert(r.failed == 1 and r.failures[1] == "prop 0 global 3: local index is nil, expected 0", r.failures[1])

g = game()
g.component.globalFromLocal = function(slot, name, i)
  if name == "dlc" and i == 1 then return 99 end
  return game().component.globalFromLocal(slot, name, i)
end
r = run(g)
assert(r.failed == 1 and r.failures[1] == "component 11 'dlc' 1: global is 99, expected 3", r.failures[1])

g = game()
g.component.total = function(slot) return slot == 0 and 7 or game().component.total(slot) end
r = run(g)
assert(r.failed == 1 and r.failures[1] == "component 0: walked 4 drawables, the game says 7", r.failures[1])

g = game()
g.component.localFromGlobal = function() return -1 end
g.prop.localFromGlobal = function() return -1 end
r = run(g)
assert(r.failed == 30 and #r.failures == 20)

local empty = run(fake({}, {}, { 0 }))
assert(empty.checked == 0 and empty.failed == 0)
