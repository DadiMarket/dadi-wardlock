-- Translates a saved number to the current one. Pure logic, without natives. See docs/converter.md.
Wardlock = Wardlock or {}

local Converter = {}
Converter.__index = Converter
Wardlock.Converter = Converter

-- source: current, the number of the current list; list(number) returns a list or nil;
-- idAt(number, ped, kind, slot, collection, index) returns an ID or nil; positionOf(id) returns the current
-- collection and index, or nil; and isPaused(number, ped, collection) says if a pack was paused in that list.
-- A list must not change once it was given.
function Converter.new(source)
  return setmetatable({ source = source, cache = {} }, Converter)
end

-- Returns the slot of a list with the first number of each collection, or nil if it does not exist.
local function readSlot(list, ped, kind, slot)
  local data = list.peds[ped]
  local found = data and (kind == "component" or kind == "prop") and slot and data[kind][slot + 1]
  if not found then return nil end
  local result = { collections = data.collections, first = {}, count = {}, position = {}, total = 0 }
  for c, name in ipairs(data.collections) do
    result.first[c], result.count[c], result.position[name] = result.total, #found.textures[c], c
    result.total = result.total + #found.textures[c]
  end
  return result
end

-- Returns the slot, or nil and if the list exists. Each one is only calculated once.
local function getSlot(self, number, ped, kind, slot)
  number = math.type(number) == "integer" and number or nil
  local cached = number and self.cache[number]
  if number and not cached then
    local list = self.source.list(number)
    if list then
      cached = { list = list, slots = {} }
      self.cache[number] = cached
    end
  end
  if not cached then return nil, false end
  local key = ("%s\n%s\n%s"):format(tostring(ped), tostring(kind), tostring(slot))
  if cached.slots[key] == nil then
    cached.slots[key] = ped ~= nil and readSlot(cached.list, ped, kind, slot) or false
  end
  return cached.slots[key] or nil, true
end

-- Returns the last collection that starts at the number or before. An empty one starts where the next one does.
local function findCollection(slot, number)
  local low, high = 1, #slot.first
  while low < high do
    local middle = (low + high + 1) // 2
    if slot.first[middle] <= number then low = middle else high = middle - 1 end
  end
  return low
end

-- Returns { number, status, id, collection, index }. The number is the original one if it cannot be converted.
function Converter:convert(list, ped, kind, slot, number)
  -- A decoder of JSON can give 12.0, which is a valid number.
  local integer = type(number) == "number" and math.tointeger(number) or nil
  if integer == -1 then return { number = -1, status = "none" } end
  slot = type(slot) == "number" and math.tointeger(slot) or nil

  local old, exists = getSlot(self, list, ped, kind, slot)
  local new, currentExists = getSlot(self, self.source.current, ped, kind, slot)
  if not exists or not currentExists then return { number = number, status = "unknown list" } end
  if not old or not integer or integer < 0 or integer >= old.total then
    return { number = number, status = "not in list" }
  end

  local c = findCollection(old, integer)
  if self.source.isPaused(list, ped, old.collections[c]) then
    return { number = number, status = "paused", collection = old.collections[c] }
  end
  local id = self.source.idAt(list, ped, kind, slot, old.collections[c], integer - old.first[c])
  if not id then return { number = number, status = "not in list" } end

  local collection, index = self.source.positionOf(id)
  if collection and self.source.isPaused(self.source.current, ped, collection) then
    return { number = number, status = "paused", id = id, collection = collection, index = index }
  end
  local now = new and collection and new.position[collection]
  if not now or index >= new.count[now] then
    return { number = number, status = "missing", id = id, collection = collection, index = index }
  end
  return { number = new.first[now] + index, status = "ok", id = id, collection = collection, index = index }
end
