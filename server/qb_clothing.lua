-- Reads and writes the clothes saved by qb-clothing. The format is in docs/qb-clothing.md.
-- No natives and no database: the caller reads the records, and writes the new text with server/backup.lua.
Wardlock = Wardlock or {}

local QbClothing = {}
Wardlock.QbClothing = QbClothing

-- The names that are garments. The others are the face, the makeup and the eyes, which have no clothing number.
local GARMENTS = {
  { name = "mask", kind = "component", slot = 1 },
  { name = "hair", kind = "component", slot = 2 },
  { name = "arms", kind = "component", slot = 3 },
  { name = "pants", kind = "component", slot = 4 },
  { name = "bag", kind = "component", slot = 5 },
  { name = "shoes", kind = "component", slot = 6 },
  { name = "accessory", kind = "component", slot = 7 },
  { name = "t-shirt", kind = "component", slot = 8 },
  { name = "vest", kind = "component", slot = 9 },
  { name = "decals", kind = "component", slot = 10 },
  { name = "torso2", kind = "component", slot = 11 },
  { name = "hat", kind = "prop", slot = 0 },
  { name = "glass", kind = "prop", slot = 1 },
  { name = "ear", kind = "prop", slot = 2 },
  { name = "watch", kind = "prop", slot = 6 },
  { name = "bracelet", kind = "prop", slot = 7 },
}

-- qb-clothing saves the hash of the ped, not its name. These are the hashes without sign.
local HASHES = { [1885233650] = "mp_m_freemode_01", [2627665880] = "mp_f_freemode_01" }

-- Returns the tables with clothes. `model` is the column with the ped, and `owner` the one with the player.
function QbClothing.tables()
  return {
    { name = "playerskins", key = "id", owner = "citizenid", model = "model",
      columns = { { name = "skin", part = "skin" } } },
    { name = "player_outfits", key = "id", owner = "citizenid", model = "model",
      columns = { { name = "skin", part = "skin" } } },
  }
end

-- Returns the name of a freemode ped from its hash, with or without sign, or from its name. Or nil.
local function pedOf(model)
  for _, name in ipairs(Wardlock.ClothingList.models) do
    if model == name then return name end
  end
  local hash = math.tointeger(tonumber(model))
  return hash and HASHES[hash < 0 and hash + (1 << 32) or hash]
end

-- Other clothing systems use the same columns with another format. Only this one has `item` in its garments.
local function isSkin(value)
  if type(value) ~= "table" then return false end
  for _, info in ipairs(GARMENTS) do
    if type(value[info.name]) == "table" and value[info.name].item ~= nil then return true end
  end
  return false
end

-- Converts one garment in its place. Returns what happened with it.
local function convertGarment(item, ped, info, convert)
  local number = type(item) == "table" and type(item.item) == "number" and math.tointeger(item.item) or nil
  local garment = { kind = info.kind, slot = info.slot, number = number, status = "invalid" }
  if not number then return garment end
  -- When qb-clothing loads the clothes, it takes off a prop with number 0, the same as with -1.
  if info.kind == "prop" and number == 0 then
    garment.status = "none"
    return garment
  end

  local result = convert(ped, info.kind, info.slot, number)
  garment.status = result.status
  if result.status ~= "ok" then return garment end
  garment.to = result.number
  garment.status = result.number == number and "kept" or "changed"
  if garment.status == "changed" then item.item = result.number end
  return garment
end

-- Converts the text of a `skin` column. `model` is the ped of the record, convert(ped, kind, slot, number) is the
-- converter for the list of the record, and `json` has encode and decode. Returns the same as Illenium.convert:
--   text: the new text, or nil if there is nothing to write
--   garments: { kind, slot, number, status, to } of each one. `status` is "changed", "kept" (it was right),
--     "none" (nothing is worn), "invalid" (it is not written as expected), or the one of the converter
--   ped: the ped of the garments, or nil if there is a problem
--   problem: why the record was not converted, or nil: "empty", "it cannot be read", "other format" or "other ped"
function QbClothing.convert(text, model, convert, json)
  local function stop(problem) return { garments = {}, problem = problem } end

  if text == nil or text == "" then return stop("empty") end
  local ok, value = pcall(json.decode, text)
  if not ok then return stop("it cannot be read") end
  if value == nil then return stop(text:find("^%s*null%s*$") and "empty" or "it cannot be read") end
  if not isSkin(value) then return stop("other format") end
  local ped = pedOf(model)
  if not ped then return stop("other ped") end

  local garments, changed = {}, false
  for _, info in ipairs(GARMENTS) do
    if value[info.name] ~= nil then
      local garment = convertGarment(value[info.name], ped, info, convert)
      garments[#garments + 1] = garment
      changed = changed or garment.status == "changed"
    end
  end
  return { text = changed and json.encode(value) or nil, garments = garments, ped = ped }
end

-- Returns the clothes as Saves.canSave reads them: { model, components, props }. Without clothes that can be read,
-- `components` is nil.
function QbClothing.clothes(skin, model)
  local result = { model = pedOf(model) or "" }
  if not isSkin(skin) then return result end
  result.components, result.props = {}, {}
  for _, info in ipairs(GARMENTS) do
    local item = skin[info.name]
    if item ~= nil then
      local number = type(item) == "table" and math.tointeger(tonumber(item.item)) or nil
      if info.kind == "prop" and number == 0 then number = -1 end -- nothing, see convertGarment
      local list = result[info.kind .. "s"]
      list[#list + 1] = { [info.kind .. "_id"] = info.slot, drawable = number }
    end
  end
  return result
end

-- Says if a `server.lua` is the one of qb-clothing. Many resources have a file with this name, so its events say it.
function QbClothing.isServer(text)
  return text ~= nil and text:find("qb-clothing:saveSkin", 1, true) ~= nil
    and text:find("qb-clothes:saveOutfit", 1, true) ~= nil
end

-- Says if the manifest of qb-clothing loads the script that blocks its saves, before its `server.lua`.
function QbClothing.hasSaves(manifest)
  local code = (manifest or ""):gsub("%-%-[^\n]*", "")
  local script = code:find("/qb-clothing/saves.lua", 1, true)
  local server = code:find("[\"']server%.lua[\"']")
  return script ~= nil and server ~= nil and script < server
end

-- The same as Illenium.system. qb-clothing only saves numbers and has one format, the one of its version 1.
QbClothing.VERSION = 1
function QbClothing.system()
  return {
    version = QbClothing.VERSION, numbers = QbClothing.VERSION, name = "qb-clothing-" .. QbClothing.VERSION,
    tables = QbClothing.tables,
    narrowColumns = function() return {} end,
    convert = function(_, ...) return QbClothing.convert(...) end,
  }
end
