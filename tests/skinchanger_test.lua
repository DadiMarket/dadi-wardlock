dofile("shared/clothing_list.lua")
dofile("server/skinchanger.lua")
dofile("server/converter.lua")
local Skin = Wardlock.Skinchanger
local Json = dofile("tests/sample_json.lua")
local M, F = "mp_m_freemode_01", "mp_f_freemode_01"

local function same(got, want, name)
  if type(got) ~= "string" and got ~= nil then got = Json.encode(got) end
  if type(want) ~= "string" and want ~= nil then want = Json.encode(want) end
  assert(got == want, ("%s\ngot:  %s\nwant: %s"):format(name or "", tostring(got), tostring(want)))
end

-- A pack with 20 garments was added before number 400: 412 is 432 today. 500 is not in the list, 600 is gone.
local asked = {}
local function convert(ped, kind, slot, number)
  asked[#asked + 1] = ("%s %s %d %d"):format(ped, kind, slot, number)
  if number == -1 then return { number = -1, status = "none" } end
  if number == 500 then return { number = 500, status = "not in list" } end
  if number == 600 then return { number = 600, status = "missing", id = 6 } end
  return { number = number < 400 and number or number + 20, status = "ok", id = number }
end
local function run(part, value)
  asked = {}
  return Skin.convert(part, type(value) == "table" and Json.encode(value) or value, convert, Json)
end
local function status(result)
  local list = {}
  for i, g in ipairs(result.garments) do list[i] = ("%s %s %s %s"):format(g.kind, g.slot, g.number, g.status) end
  return table.concat(list, ", ")
end

-- A record with every garment that skinchanger saves, and some other fields. The numbers are made up. The fields that
-- are not garments have numbers that would change if they were converted.
local function skin(sex)
  return {
    sex = sex, mom = 421, dad = 422, face_md_weight = 450, nose_1 = 423, beard_1 = 424, makeup_1 = 425, eye_color = 426,
    hair_color_1 = 427, chest_1 = 428, bodyb_1 = 429,
    mask_1 = 401, mask_2 = 411, hair_1 = 402, hair_2 = 412, arms = 403, arms_2 = 413, pants_1 = 404, pants_2 = 414,
    bags_1 = 405, bags_2 = 415, shoes_1 = 406, shoes_2 = 416, chain_1 = 407, chain_2 = 417, tshirt_1 = 15,
    tshirt_2 = 418, bproof_1 = 409, bproof_2 = 419, decals_1 = 0, decals_2 = 420, torso_1 = 412, torso_2 = 405,
    helmet_1 = 400, helmet_2 = 401, glasses_1 = 0, glasses_2 = 402, ears_1 = -1, ears_2 = 403, watches_1 = 405,
    watches_2 = 404, bracelets_1 = 406, bracelets_2 = 405,
  }
end
local function wanted(sex)
  local want = skin(sex)
  for name, number in pairs({ mask_1 = 421, hair_1 = 422, arms = 423, pants_1 = 424, bags_1 = 425, shoes_1 = 426,
    chain_1 = 427, bproof_1 = 429, torso_1 = 432, helmet_1 = 420, watches_1 = 425, bracelets_1 = 426 }) do
    want[name] = number
  end
  return want
end

-- Player clothes.
local result = run("skin", skin(0))
same(result.text, wanted(0), "only the numbers of the garments change")
same(result.problem, nil)
same(result.ped, M)
same(status(result), "component 1 401 changed, component 2 402 changed, component 3 403 changed, "
  .. "component 4 404 changed, component 5 405 changed, component 6 406 changed, component 7 407 changed, "
  .. "component 8 15 kept, component 9 409 changed, component 10 0 kept, component 11 412 changed, "
  .. "prop 0 400 changed, prop 1 0 kept, prop 2 -1 none, prop 6 405 changed, prop 7 406 changed")
same(result.garments[11], { kind = "component", slot = 11, number = 412, status = "changed", to = 432 })
same(run("skin", skin(1)).ped, F)
same(asked[1], F .. " component 1 401")

-- Uniforms: the ped comes from the column and not from `sex`, and the hair is not used.
for part, ped in pairs({ male = M, female = F }) do
  result = run(part, { sex = 5, torso_1 = 412, torso_2 = 412, hair_1 = 402, helmet_1 = -1 })
  same(result.ped, ped)
  same(result.text, { sex = 5, torso_1 = 432, torso_2 = 412, hair_1 = 402, helmet_1 = -1 }, part)
  same(asked, { ped .. " component 11 412", ped .. " prop 0 -1" })
end
same(run("male", { torso_1 = 15 }).text, nil)

-- What cannot be converted keeps its value, and the rest of the record is converted.
result = run("skin", { sex = 1, arms = 500, pants_1 = 600, torso_1 = 412 })
same(result.text, { sex = 1, arms = 500, pants_1 = 600, torso_1 = 432 })
same(status(result), "component 3 500 not in list, component 4 600 missing, component 11 412 changed")
same(run("skin", { sex = 1, arms = 500 }).text, nil)

-- Garments that are not written as expected are left as they are. A whole number with decimals is a number.
result = run("skin", { sex = 0, arms = "412", pants_1 = 1.5, mask_1 = {}, torso_1 = 412 })
same(result.text, { sex = 0, arms = "412", pants_1 = 1.5, mask_1 = {}, torso_1 = 432 })
same(status(result), "component 1 nil invalid, component 3 nil invalid, component 4 nil invalid, "
  .. "component 11 412 changed")
same(status(run("skin", '{"sex":0.0,"torso_1":412.0}')), "component 11 412 changed")

-- Records that are not converted: nothing is written, and it says why.
local function problem(part, text, reason)
  local got = run(part, text)
  same(got.text, nil)
  same(got.problem, reason, tostring(text))
  same(got.ped, nil)
  same(#got.garments, 0)
  same(asked, {})
end
problem("skin", nil, "empty")
problem("skin", "", "empty")
problem("skin", "null", "empty")
problem("male", "{}", "empty") -- the jobs of ESX without uniform
problem("female", "[]", "empty")
problem("skin", '{"torso_1":', "it cannot be read")
problem("skin", "7", "other format")
problem("skin", { sex = 0, mom = 21 }, "other format")
problem("skin", { model = M, components = { { component_id = 11, drawable = 412 } } }, "other format") -- illenium
problem("skin", { torso2 = { item = 412 } }, "other format") -- qb-clothing
problem("skin", { torso_1 = 412 }, "other ped")
problem("skin", { sex = 2, torso_1 = 412 }, "other ped")
problem("skin", { sex = "0", torso_1 = 412 }, "other ped")
assert(not pcall(Skin.convert, "other", "{}", convert, Json))

-- With the real converter: `my_pack` was after 400 garments, and `new_dlc` came with 20 before it.
local function list(names, counts)
  local peds = {}
  for _, ped in ipairs({ M, F }) do
    peds[ped] = { collections = names, component = {}, prop = {} }
    for kind, slots in pairs(Wardlock.ClothingList.slots) do
      for i = 1, slots do
        local textures = {}
        for c, count in ipairs(counts) do
          textures[c] = {}
          for g = 1, count do textures[c][g] = 1 end
        end
        peds[ped][kind][i] = { textures = textures }
      end
    end
  end
  return { peds = peds }
end
local lists = { list({ "", "my_pack" }, { 400, 30 }), list({ "", "new_dlc", "my_pack" }, { 400, 20, 30 }) }
local ids, positions = {}, {}
local converter = Wardlock.Converter.new({
  current = 2,
  list = function(number) return lists[number] end,
  idAt = function(_, ped, kind, slot, collection, index)
    local key = table.concat({ ped, kind, slot, collection, index }, " ")
    if not ids[key] then
      positions[#positions + 1] = { collection = collection, index = index }
      ids[key] = #positions
    end
    return ids[key]
  end,
  isPaused = function() return false end,
  positionOf = function(id) return positions[id].collection, positions[id].index end,
})
for sex = 0, 1 do
  result = Skin.convert("skin", Json.encode(skin(sex)), function(...) return converter:convert(1, ...) end, Json)
  same(result.text, wanted(sex), "with the real converter")
end

same(Skin.tables(), {
  { name = "users", key = "identifier", owner = "identifier", columns = { { name = "skin", part = "skin" } } },
  { name = "job_grades", key = "id",
    columns = { { name = "skin_male", part = "male" }, { name = "skin_female", part = "female" } } },
})
