-- Reads and writes the clothes saved by esx_skin / skinchanger. The format is in docs/skinchanger.md.
-- No natives and no database: the caller reads the records, and writes the new text with server/backup.lua.
Wardlock = Wardlock or {}

local Skinchanger = {}
Wardlock.Skinchanger = Skinchanger

local MALE, FEMALE = "mp_m_freemode_01", "mp_f_freemode_01"

-- The fields with a clothing number. The others are textures, or the face, the makeup and the eyes.
local GARMENTS = {
  { name = "mask_1", kind = "component", slot = 1 },
  { name = "hair_1", kind = "component", slot = 2 },
  { name = "arms", kind = "component", slot = 3 },
  { name = "pants_1", kind = "component", slot = 4 },
  { name = "bags_1", kind = "component", slot = 5 },
  { name = "shoes_1", kind = "component", slot = 6 },
  { name = "chain_1", kind = "component", slot = 7 },
  { name = "tshirt_1", kind = "component", slot = 8 },
  { name = "bproof_1", kind = "component", slot = 9 },
  { name = "decals_1", kind = "component", slot = 10 },
  { name = "torso_1", kind = "component", slot = 11 },
  { name = "helmet_1", kind = "prop", slot = 0 },
  { name = "glasses_1", kind = "prop", slot = 1 },
  { name = "ears_1", kind = "prop", slot = 2 },
  { name = "watches_1", kind = "prop", slot = 6 },
  { name = "bracelets_1", kind = "prop", slot = 7 },
}

-- The ped of each part of Skinchanger.tables. The one of a player is in the clothes.
local PEDS = { male = MALE, female = FEMALE }

-- Returns the tables with clothes, in the same form as Illenium.tables. No table has a column with the ped.
function Skinchanger.tables()
  return {
    { name = "users", key = "identifier", owner = "identifier", columns = { { name = "skin", part = "skin" } } },
    { name = "job_grades", key = "id",
      columns = { { name = "skin_male", part = "male" }, { name = "skin_female", part = "female" } } },
  }
end

-- illenium-appearance uses the same column of `users` with another format, without these fields.
local function isSkin(value)
  if type(value) ~= "table" then return false end
  for _, info in ipairs(GARMENTS) do
    if value[info.name] ~= nil then return true end
  end
  return false
end

-- Converts one garment in its place. Returns what happened with it.
local function convertGarment(value, ped, info, convert)
  local saved = value[info.name]
  local number = type(saved) == "number" and math.tointeger(saved) or nil
  local garment = { kind = info.kind, slot = info.slot, number = number, status = "invalid" }
  if not number then return garment end

  local result = convert(ped, info.kind, info.slot, number)
  garment.status = result.status
  if result.status ~= "ok" then return garment end
  garment.to = result.number
  garment.status = result.number == number and "kept" or "changed"
  if garment.status == "changed" then value[info.name] = result.number end
  return garment
end

-- Converts the text of a column. `part` is the one of Skinchanger.tables, convert(ped, kind, slot, number) is the
-- converter for the list of the record, and `json` has encode and decode. Returns the same as Illenium.convert:
--   text: the new text, or nil if there is nothing to write
--   garments: { kind, slot, number, status, to } of each one. `status` is "changed", "kept" (it was right),
--     "invalid" (it is not written as expected), or the one of the converter
--   ped: the ped of the garments, or nil if there is a problem
--   problem: why the record was not converted, or nil: "empty", "it cannot be read", "other format" or "other ped"
function Skinchanger.convert(part, text, convert, json)
  assert(part == "skin" or PEDS[part], "unknown part")
  local function stop(problem) return { garments = {}, problem = problem } end

  if text == nil or text == "" then return stop("empty") end
  local ok, value = pcall(json.decode, text)
  if not ok then return stop("it cannot be read") end
  if value == nil then return stop(text:find("^%s*null%s*$") and "empty" or "it cannot be read") end
  if type(value) == "table" and next(value) == nil then return stop("empty") end -- a job without uniform
  if not isSkin(value) then return stop("other format") end
  local ped = PEDS[part]
  if part == "skin" then ped = value.sex == 0 and MALE or value.sex == 1 and FEMALE or nil end
  if not ped then return stop("other ped") end

  local garments, changed = {}, false
  for _, info in ipairs(GARMENTS) do
    -- skinchanger does not use the hair of a uniform.
    if value[info.name] ~= nil and (part == "skin" or info.name ~= "hair_1") then
      local garment = convertGarment(value, ped, info, convert)
      garments[#garments + 1] = garment
      changed = changed or garment.status == "changed"
    end
  end
  return { text = changed and json.encode(value) or nil, garments = garments, ped = ped }
end
