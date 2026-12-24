Wardlock = Wardlock or {}

local Preset = {}
Wardlock.Preset = Preset

local COMPONENTS = {
  mask = 1, arms = 3, pants = 4, bag = 5, shoes = 6, accessory = 7,
  ["t-shirt"] = 8, vest = 9, decals = 10, torso2 = 11,
}
local PROPS = { hat = 0, glass = 1, ear = 2, watch = 6, bracelet = 7 }

-- A table with a metatable is kept as it is. A function that crosses an export is such a table, and its
-- metatable deletes the reference when it is collected: a copy would delete it twice.
local function copy(value, seen)
  if type(value) ~= "table" or getmetatable(value) ~= nil then return value end
  seen = seen or {}
  if seen[value] then return seen[value] end
  local result = {}
  seen[value] = result
  for key, item in pairs(value) do result[copy(key, seen)] = copy(item, seen) end
  return result
end

-- Only plain tables were copied, so only they can be changed.
local function plain(value)
  return type(value) == "table" and getmetatable(value) == nil
end

local function integer(value)
  return type(value) == "number" and math.tointeger(value) or nil
end

local function problem(status, extra)
  local result = { status = status }
  if extra then
    for key, value in pairs(extra) do result[key] = value end
  end
  return result
end

local function convert(source, list, model, kind, slot, garment, field, key, problems)
  local number = garment[field]
  if type(number) ~= "number" or not integer(number) or not integer(slot) then
    problems[#problems + 1] = { key = key, number = number, status = "invalid" }
    return
  end

  local result = source.convert(list, model, kind, slot, number)
  if result.status == "ok" or result.status == "none" then
    garment[field] = result.number
  else
    problems[#problems + 1] = { key = key, number = number, status = result.status }
  end
end

local function convertList(source, list, model, garments, kind, id, problems)
  if not plain(garments) then return end
  -- All the integer keys in order: a list can have holes, or use the slots as keys, starting at 0.
  local indexes = {}
  for index in pairs(garments) do
    if math.type(index) == "integer" then indexes[#indexes + 1] = index end
  end
  table.sort(indexes)
  for _, index in ipairs(indexes) do
    local garment = garments[index]
    if plain(garment) then
      local key = (kind == "component" and "components." or "props.") .. index
      convert(source, list, model, kind, garment[id], garment, "drawable", key, problems)
    end
  end
end

local function convertNamed(source, list, model, garments, prefix, problems)
  if not plain(garments) then return end
  local keys = {}
  for key in pairs(garments) do
    if type(key) == "string" then keys[#keys + 1] = key end
  end
  table.sort(keys)
  for _, name in ipairs(keys) do
    local garment = garments[name]
    local slot = COMPONENTS[name]
    local kind = "component"
    if not slot then
      slot, kind = PROPS[name], "prop"
    end
    if slot and plain(garment) then
      convert(source, list, model, kind, slot, garment, "item",
        prefix .. name, problems)
    end
  end
end

function Preset.convert(preset, options, source)
  if not plain(preset) then
    return preset, { problem("invalid preset") }
  end
  local converted = copy(preset)
  options = type(options) == "table" and options or {}
  local model = options.model
  local knownModel = false
  for _, name in ipairs(Wardlock.ClothingList.models) do
    if model == name then knownModel = true; break end
  end
  if not knownModel then return converted, { problem("unknown model") } end
  if source.ready ~= true then return converted, { problem("not ready") } end

  local chosenList = preset.wardlock
  if chosenList == nil then chosenList = options.list end
  if chosenList == nil then chosenList = 1 end
  local list = integer(chosenList)
  if not list or list <= 0 or not source.hasList(list) then
    return converted, { problem("unknown list", { list = chosenList }) }
  end

  local problems = {}
  convertList(source, list, model, converted.components, "component", "component_id", problems)
  convertList(source, list, model, converted.props, "prop", "prop_id", problems)
  convertNamed(source, list, model, converted, "", problems)
  convertNamed(source, list, model, converted.outfitData, "outfitData.", problems)
  return converted, problems
end
