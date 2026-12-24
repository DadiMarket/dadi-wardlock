-- Checks a clothing list that comes from a client. Nothing in it is trusted.
local List = Wardlock.ClothingList

local MAX_COLLECTIONS = 1000
local MAX_GARMENTS = 200000 -- in the whole list
local MAX_TEXTURES = 1000 -- in one garment

local function isCount(value, max)
  return math.type(value) == "integer" and value >= 0 and value <= max
end

-- Returns the length of a list, or nil if it is not one, it has holes or it is too long.
local function length(value, max)
  if type(value) ~= "table" then return nil end
  local count, last = 0, 0
  for key in pairs(value) do
    count = count + 1
    if count > max or not isCount(key, max) or key == 0 then return nil end
    last = math.max(last, key)
  end
  return count == last and count or nil
end

local function checkCollections(names)
  local count = length(names, MAX_COLLECTIONS)
  if not count or count == 0 then return nil end
  local clean, used = {}, {}
  for i, name in ipairs(names) do
    -- The clothing of the base game has an empty name, and is always the first one.
    if type(name) ~= "string" or #name > 64 or name:find("[%c,]") or (name == "") ~= (i == 1) or used[name] then
      return nil
    end
    used[name] = true
    clean[i] = name
  end
  return clean
end

local function checkSlot(slot, collections, budget)
  if type(slot) ~= "table" or length(slot.textures, MAX_COLLECTIONS) ~= #collections then return nil end
  local clean, total = {}, 0
  for c, list in ipairs(slot.textures) do
    local count = length(list, budget.left)
    if not count then return nil end
    budget.left = budget.left - count
    total = total + count
    clean[c] = {}
    for i, textures in ipairs(list) do
      if not isCount(textures, MAX_TEXTURES) then return nil end
      clean[c][i] = textures
    end
  end
  -- The game also gives the total, so a list without some garments does not match.
  if slot.total ~= total then return nil end
  return { total = total, textures = clean }
end

-- Returns a clean copy of the list, or nil and the reason why it is not valid.
function List.check(list)
  if type(list) ~= "table" then return nil, "it is not a list" end
  if not isCount(list.build, 1000000) then return nil, "wrong game build" end
  if type(list.peds) ~= "table" then return nil, "it has no peds" end
  local clean = { build = list.build, peds = {} }
  local budget = { left = MAX_GARMENTS }
  for _, model in ipairs(List.models) do
    local ped = list.peds[model]
    if type(ped) ~= "table" then return nil, model .. " is missing" end
    local collections = checkCollections(ped.collections)
    if not collections then return nil, model .. ": wrong collections" end
    local copy, before = { collections = collections }, budget.left
    for kind, slots in pairs(List.slots) do
      if length(ped[kind], slots) ~= slots then return nil, ("%s: wrong %s slots"):format(model, kind) end
      copy[kind] = {}
      for i, slot in ipairs(ped[kind]) do
        copy[kind][i] = checkSlot(slot, collections, budget)
        if not copy[kind][i] then return nil, ("%s: wrong %s %d"):format(model, kind, i - 1) end
      end
    end
    if budget.left == before then return nil, model .. " has no garments" end
    clean.peds[model] = copy
  end
  return clean
end

-- Writes a checked list as text. Two lists are the same only if their texts are the same.
-- The game build is not part of it: a new build without new clothing changes nothing.
function List.encode(list)
  local lines = {}
  for _, model in ipairs(List.models) do
    local ped = list.peds[model]
    lines[#lines + 1] = model .. ":" .. table.concat(ped.collections, ",")
    for _, kind in ipairs(List.kinds) do
      for i, slot in ipairs(ped[kind]) do
        local parts = {}
        for c, textures in ipairs(slot.textures) do parts[c] = table.concat(textures, " ") end
        lines[#lines + 1] = ("%s %d:%s"):format(kind, i - 1, table.concat(parts, ","))
      end
    end
  end
  return table.concat(lines, "\n")
end

local function split(text, separator)
  local parts = {}
  for part in (text .. separator):gmatch("(.-)" .. separator) do parts[#parts + 1] = part end
  return parts
end

-- The opposite of encode.
function List.decode(text, build)
  local list, lines, at = { build = build, peds = {} }, split(text, "\n"), 1
  for _, model in ipairs(List.models) do
    local ped = { collections = split(lines[at]:sub(#model + 2), ",") }
    at = at + 1
    for _, kind in ipairs(List.kinds) do
      ped[kind] = {}
      for i = 1, List.slots[kind] do
        local total, textures = 0, {}
        for c, part in ipairs(split(lines[at]:match(":(.*)"), ",")) do
          textures[c] = {}
          for count in part:gmatch("%d+") do table.insert(textures[c], math.tointeger(tonumber(count))) end
          total = total + #textures[c]
        end
        ped[kind][i] = { total = total, textures = textures }
        at = at + 1
      end
    end
    list.peds[model] = ped
  end
  return list
end
