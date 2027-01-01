-- Reads and writes the clothes saved by illenium-appearance. The format is in docs/illenium-appearance.md.
-- No natives and no database: the caller reads the records, and writes the new text with server/backup.lua.
Wardlock = Wardlock or {}

local Illenium = {}
Wardlock.Illenium = Illenium

-- `part` is what the column has. `model` is the column with the ped; a skin also has it inside. `owner` is the one with
-- the ID that illenium-appearance uses for the player.
local TABLES = {
  { name = "playerskins", key = "id", owner = "citizenid", model = "model", columns = {
    { name = "skin", part = "skin" },
  } },
  { name = "users", key = "identifier", owner = "identifier", columns = { { name = "skin", part = "skin" } } },
  { name = "player_outfits", key = "id", owner = "citizenid", model = "model", columns = {
    { name = "components", part = "components" }, { name = "props", part = "props" },
    { name = "hair", part = "hair", since = 6 },
  } },
  { name = "management_outfits", key = "id", model = "model", columns = {
    { name = "components", part = "components" }, { name = "props", part = "props" },
  } },
  { name = "starter_outfits", key = "id", model = "model", since = 6, columns = {
    { name = "components", part = "components" }, { name = "props", part = "props" },
  } },
}

local TEXT = { text = true, mediumtext = true, longtext = true }

local function checkVersion(version)
  assert(version == 5 or version == 6, "the version of illenium-appearance must be 5 or 6")
end

-- Returns the tables that a version uses, with only the columns that it has. A server has some of them.
function Illenium.tables(version)
  checkVersion(version)
  local list = {}
  for _, info in ipairs(TABLES) do
    if version >= (info.since or 5) then
      local columns = {}
      for _, column in ipairs(info.columns) do
        if version >= (column.since or 5) then columns[#columns + 1] = { name = column.name, part = column.part } end
      end
      list[#list + 1] = { name = info.name, key = info.key, owner = info.owner, model = info.model,
        columns = columns }
    end
  end
  return list
end

-- types[table][column] is the DATA_TYPE of information_schema. Returns the outfit columns that may be too small.
-- `hair` is not one of them: its longest text, with a collection, fits in the varchar(255) of 6.x.
function Illenium.narrowColumns(version, types)
  local narrow = {}
  for _, info in ipairs(Illenium.tables(version)) do
    for _, column in ipairs(info.columns) do
      local dataType = types[info.name] and types[info.name][column.name]
      if dataType and (column.part == "components" or column.part == "props") and not TEXT[dataType:lower()] then
        narrow[#narrow + 1] = { table = info.name, column = column.name }
      end
    end
  end
  return narrow
end

local function toInteger(value)
  return type(value) == "number" and math.tointeger(value) or nil
end

-- 6.x only uses the collection if it was read for the number that is saved.
local function hasCollection(item, number)
  return type(item.collection) == "string" and (toInteger(item.localIndex) or -1) >= 0
    and item.collectionDrawable == number
end

-- Converts one garment in its place. `field` has its number. Returns what happened.
local function convertGarment(state, item, kind, slot, field)
  local number = type(item) == "table" and toInteger(item[field]) or nil
  local garment = { kind = kind, slot = slot, number = number, status = "invalid" }
  state.garments[#state.garments + 1] = garment
  if not slot or not number then return end
  if state.version == 6 and hasCollection(item, number) then
    garment.status = "kept"
    return
  end

  local result = state.convert(state.ped, kind, slot, number)
  garment.status = result.status
  if result.status ~= "ok" then return end
  garment.to = result.number
  if state.version == 6 then
    item.collection, item.localIndex, item.collectionDrawable = result.collection, result.index, number
  elseif result.number == number then
    garment.status = "kept"
    return
  else
    item[field] = result.number
  end
  garment.status, state.changed = "changed", true
end

local function convertList(state, list, kind)
  local id = kind == "component" and "component_id" or "prop_id"
  for _, item in pairs(list) do
    convertGarment(state, item, kind, type(item) == "table" and toInteger(item[id]) or nil, "drawable")
  end
end

local parts = {
  components = function(state, value) convertList(state, value, "component") end,
  props = function(state, value) convertList(state, value, "prop") end,
  hair = function(state, value) convertGarment(state, value, "component", 2, "style") end,
}
function parts.skin(state, value)
  for _, name in ipairs({ "components", "props", "hair" }) do
    if type(value[name]) == "table" then parts[name](state, value[name]) end
  end
end

-- Converts the text of a column. `version` is 5 or 6, `part` comes from Illenium.tables, `model` is the ped of the
-- record, convert(ped, kind, slot, number) is the converter for the list of the record, and `json` has encode and
-- decode. Returns a table:
--   text: the new text, or nil if there is nothing to write
--   garments: { kind, slot, number, status, to } of each one. `status` is "changed", "kept" (it was right),
--     "invalid" (it is not written as expected), or the one of the converter. `to` is its number today
--   ped: the ped of the garments, or nil if there is a problem
--   problem: why the record was not converted, or nil: "empty", "it cannot be read", "other format" or "other ped"
function Illenium.convert(version, part, text, model, convert, json)
  checkVersion(version)
  local state = { version = version, convert = convert, garments = {}, changed = false }
  local function stop(problem) return { garments = {}, problem = problem } end

  if text == nil or text == "" then return stop("empty") end
  local ok, value = pcall(json.decode, text)
  if not ok then return stop("it cannot be read") end
  if value == nil then return stop(text:find("^%s*null%s*$") and "empty" or "it cannot be read") end
  -- Other clothing systems use the same columns with another format.
  if type(value) ~= "table" or (part == "skin" and type(value.components) ~= "table") then
    return stop("other format")
  end

  local ped = part == "skin" and value.model or model
  for _, name in ipairs(Wardlock.ClothingList.models) do
    if ped == name then state.ped = name end
  end
  if not state.ped then return stop("other ped") end

  parts[part](state, value)
  return { text = state.changed and json.encode(value) or nil, garments = state.garments, ped = state.ped }
end

-- What server/correction.lua needs to know of a clothing system. 5.x and 6.x share their state: `numbers` is the
-- version whose runs change the saved numbers.
--   version: what `wardlock_corrections` stores. It is not repeated in another system
--   name: how the names of its runs start
--   tables(): the tables and columns, as Illenium.tables
--   narrowColumns(types): the columns that are too small, as Illenium.narrowColumns
--   convert(part, text, model, convert, json): the same as Illenium.convert, without the version
function Illenium.system(version)
  checkVersion(version)
  return {
    version = version, numbers = 5, name = "illenium-" .. version,
    tables = function() return Illenium.tables(version) end,
    narrowColumns = function(types) return version == 6 and Illenium.narrowColumns(version, types) or {} end,
    convert = function(...) return Illenium.convert(version, ...) end,
  }
end
