dofile("shared/clothing_list.lua")
dofile("server/qb_clothing.lua")
dofile("server/converter.lua")
local Qb = Wardlock.QbClothing
local Json = dofile("tests/sample_json.lua")
local M, F = "mp_m_freemode_01", "mp_f_freemode_01"
local HASH_M, HASH_F = "1885233650", "-1667301416"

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
local function run(value, model)
  asked = {}
  return Qb.convert(type(value) == "table" and Json.encode(value) or value, model, convert, Json)
end
local function status(result)
  local list = {}
  for i, g in ipairs(result.garments) do list[i] = ("%s %s %s %s"):format(g.kind, g.slot, g.number, g.status) end
  return table.concat(list, ", ")
end

-- A record as client.lua saves it: all the garments, and some of the other fields. The numbers are made up.
-- The fields that are not garments have numbers that would change if they were converted.
local function skin()
  local function item(number, texture)
    return { item = number, texture = texture or 0, defaultItem = 0, defaultTexture = 0 }
  end
  return {
    face = item(420), face2 = item(421), eyebrows = item(422, 1), beard = item(423, 1), eye_color = item(424),
    moles = item(425), nose_0 = item(426), facemix = { skinMix = 0.5, shapeMix = 0.25, defaultSkinMix = 0.0 },
    mask = item(401), hair = item(402, 3), arms = item(403), pants = item(404, 2), bag = item(405),
    shoes = item(406), accessory = item(407), ["t-shirt"] = item(15), vest = item(409), decals = item(0),
    torso2 = item(412, 5),
    hat = item(400, 1), glass = item(0), ear = item(-1), watch = item(405), bracelet = item(406),
  }
end

local want = skin()
for name, number in pairs({ mask = 421, hair = 422, arms = 423, pants = 424, bag = 425, shoes = 426, accessory = 427,
  vest = 429, torso2 = 432, hat = 420, watch = 425, bracelet = 426 }) do
  want[name].item = number
end
local result = run(skin(), HASH_M)
same(result.text, want, "only the numbers of the garments change")
same(result.problem, nil)
same(result.ped, M)
same(status(result), "component 1 401 changed, component 2 402 changed, component 3 403 changed, "
  .. "component 4 404 changed, component 5 405 changed, component 6 406 changed, component 7 407 changed, "
  .. "component 8 15 kept, component 9 409 changed, component 10 0 kept, component 11 412 changed, "
  .. "prop 0 400 changed, prop 1 0 none, prop 2 -1 none, prop 6 405 changed, prop 7 406 changed")
same(result.garments[11], { kind = "component", slot = 11, number = 412, status = "changed", to = 432 })

-- The ped is a hash, with or without sign. A name also works.
local jacket = { torso2 = { item = 412, texture = 0 } }
for model, ped in pairs({ [HASH_M] = M, [HASH_F] = F, ["2627665880"] = F, ["1885233650.0"] = M, [M] = M, [F] = F }) do
  result = run(jacket, model)
  same(asked, { ped .. " component 11 412" }, model)
  same(result.ped, ped)
  same(result.text, { torso2 = { item = 432, texture = 0 } })
end
same(run(jacket, 1885233650).garments[1].status, "changed")
-- The hashes are the ones that the game calculates.
local function joaat(name)
  local hash = 0
  for i = 1, #name do
    hash = (hash + name:byte(i)) & 0xffffffff
    hash = (hash + (hash << 10)) & 0xffffffff
    hash = hash ~ (hash >> 6)
  end
  hash = (hash + (hash << 3)) & 0xffffffff
  hash = hash ~ (hash >> 11)
  return (hash + (hash << 15)) & 0xffffffff
end
for _, ped in ipairs({ M, F }) do
  run(jacket, tostring(joaat(ped)))
  same(asked, { ped .. " component 11 412" })
end

-- Number 0 of a prop is nothing, but in a component it is a garment.
result = run({ hat = { item = 0, texture = 0 }, mask = { item = 0, texture = 0 } }, HASH_M)
same(result.text, nil)
same(asked, { M .. " component 1 0" })

-- What cannot be converted keeps its value, and the rest of the record is converted.
result = run({ arms = { item = 500 }, pants = { item = 600 }, torso2 = { item = 412 } }, HASH_F)
same(result.text, { arms = { item = 500 }, pants = { item = 600 }, torso2 = { item = 432 } })
same(status(result), "component 3 500 not in list, component 4 600 missing, component 11 412 changed")
same(run({ arms = { item = 500 } }, HASH_F).text, nil)

-- Garments that are not written as expected are left as they are.
local odd = { mask = "x", arms = {}, pants = { item = "412" }, vest = { item = 1.5 }, torso2 = { item = 412 } }
result = run(odd, HASH_M)
odd.torso2.item = 432
same(result.text, odd)
same(status(result), "component 1 nil invalid, component 3 nil invalid, component 4 nil invalid, "
  .. "component 9 nil invalid, component 11 412 changed")
-- A number can be null. A whole number written with decimals is a number.
result = run('{"pants":{"item":null,"texture":0},"torso2":{"item":412.0,"texture":0}}', HASH_M)
same(status(result), "component 4 nil invalid, component 11 412 changed")

-- Records that are not converted: nothing is written, and it says why.
local function problem(text, model, reason)
  local got = run(text, model)
  same(got.text, nil)
  same(got.problem, reason, tostring(text))
  same(got.ped, nil)
  same(#got.garments, 0)
  same(asked, {})
end
problem(nil, HASH_M, "empty")
problem("", HASH_M, "empty")
problem("null", HASH_M, "empty")
problem('{"pants":', HASH_M, "it cannot be read")
problem("7", HASH_M, "other format")
problem("[]", HASH_M, "other format")
problem({ components = { { component_id = 11, drawable = 412 } }, hair = { style = 412 } }, HASH_M, "other format")
problem({ sex = 0, torso_1 = 412, hair_1 = 420 }, HASH_M, "other format") -- skinchanger
problem(jacket, "a_m_y_beach_01", "other ped")
problem(jacket, "-1", "other ped")
problem(jacket, "", "other ped")
problem(jacket, nil, "other ped")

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
result = Qb.convert(Json.encode(skin()), HASH_F, function(...) return converter:convert(1, ...) end, Json)
same(result.text, want, "with the real converter")

same(Qb.tables(), {
  { name = "playerskins", key = "id", owner = "citizenid", model = "model",
    columns = { { name = "skin", part = "skin" } } },
  { name = "player_outfits", key = "id", owner = "citizenid", model = "model",
    columns = { { name = "skin", part = "skin" } } },
})
