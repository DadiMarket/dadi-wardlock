dofile("shared/clothing_list.lua")
dofile("server/illenium.lua")
local Illenium = Wardlock.Illenium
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
  if number < 400 then return { number = number, status = "ok", id = number, collection = "", index = number } end
  return { number = number + 20, status = "ok", id = number, collection = "my_pack", index = number - 400 }
end
local function run(version, part, value, model)
  asked = {}
  local text = type(value) == "table" and Json.encode(value) or value
  return Illenium.convert(version, part, text, model, convert, Json)
end
local function status(result)
  local list = {}
  for i, g in ipairs(result.garments) do list[i] = ("%s %s %s %s"):format(g.kind, g.slot, g.number, g.status) end
  return table.concat(list, ", ")
end

-- The appearance that both versions save (game/util.lua), with only some of the other fields.
local function skin(ped)
  return {
    model = ped or M,
    headBlend = { shapeFirst = 21, shapeMix = 0.52 },
    headOverlays = { beard = { style = 3, opacity = 0.8 } },
    faceFeatures = { noseWidth = -0.3 },
    components = {
      { component_id = 0, drawable = 0, texture = 0 },
      { component_id = 11, drawable = 412, texture = 2 },
      { component_id = 8, drawable = 15, texture = 0 },
    },
    props = { { prop_id = 0, drawable = -1, texture = -1 }, { prop_id = 1, drawable = 405, texture = 1 } },
    hair = { style = 420, color = 3, highlight = 4, texture = 0 },
    tattoos = {},
    eyeColor = 2,
  }
end

-- 5.x: only the numbers change.
local want = skin()
want.components[2].drawable, want.props[2].drawable, want.hair.style = 432, 425, 440
local result = run(5, "skin", skin())
same(result.text, want, "5.x")
same(status(result), "component 0 0 kept, component 11 412 changed, component 8 15 kept, "
  .. "prop 0 -1 none, prop 1 405 changed, component 2 420 changed")
same(result.garments[2].to, 432)
same(result.problem, nil)
same(asked, { M .. " component 0 0", M .. " component 11 412", M .. " component 8 15", M .. " prop 0 -1",
  M .. " prop 1 405", M .. " component 2 420" })

-- 6.x: the number stays, and the collection is added, also to the base game.
local function with(item, collection, index)
  item.collection, item.localIndex, item.collectionDrawable = collection, index, item.drawable or item.style
end
want = skin(F)
with(want.components[1], "", 0)
with(want.components[2], "my_pack", 12)
with(want.components[3], "", 15)
with(want.props[2], "my_pack", 5)
with(want.hair, "my_pack", 20)
result = run(6, "skin", skin(F))
same(result.text, want, "6.x")
assert(asked[1]:find(F, 1, true))
same(result.garments[2], { kind = "component", slot = 11, number = 412, status = "changed", to = 432 })

-- Running it again changes nothing, and does not ask for garments that already have their collection.
result = run(6, "skin", want)
same(result.text, nil)
same(asked, { F .. " prop 0 -1" })
same(status(result), "component 0 0 kept, component 11 412 kept, component 8 15 kept, "
  .. "prop 0 -1 none, prop 1 405 kept, component 2 420 kept")

-- In 6.x a valid collection is the truth: its number can be from another list.
local moved = { { component_id = 11, drawable = 777, texture = 0, collection = "other", localIndex = 3,
  collectionDrawable = 777 } }
same(run(6, "components", moved, M).text, nil)
-- 5.x ignores the collection.
result = run(5, "components", moved, M)
same(Json.decode(result.text)[1], { component_id = 11, drawable = 797, texture = 0, collection = "other",
  localIndex = 3, collectionDrawable = 777 })

-- A collection that 6.x ignores is replaced: it was read for another number, or it is not complete.
for _, broken in ipairs({
  { collection = "old", localIndex = 3, collectionDrawable = 411 },
  { collection = "old", localIndex = 3 },
  { collection = 5, localIndex = 3, collectionDrawable = 412 },
  { collection = "old", localIndex = "3", collectionDrawable = 412 },
  { collection = "old", collectionDrawable = 412 },
  { collection = "old", localIndex = -1, collectionDrawable = 412 },
}) do
  broken.component_id, broken.drawable, broken.texture = 11, 412, 0
  result = run(6, "components", { broken }, M)
  same(Json.decode(result.text)[1], { component_id = 11, drawable = 412, texture = 0, collection = "my_pack",
    localIndex = 12, collectionDrawable = 412 })
end

-- Outfits: a list of components, a list of props, and in 6.x the hair. The ped is in another column.
result = run(5, "components", { { component_id = 4, drawable = 450, texture = 0 } }, F)
same(result.text, { { component_id = 4, drawable = 470, texture = 0 } })
same(asked, { F .. " component 4 450" })
result = run(6, "props", { { prop_id = 6, drawable = 401, texture = 0 } }, M)
same(result.text, { { prop_id = 6, drawable = 401, texture = 0, collection = "my_pack", localIndex = 1,
  collectionDrawable = 401 } })
result = run(6, "hair", { style = 410, color = 1, highlight = 2, texture = 0 }, M)
same(result.text, { style = 410, color = 1, highlight = 2, texture = 0, collection = "my_pack", localIndex = 10,
  collectionDrawable = 410 })
same(asked, { M .. " component 2 410" })

-- What cannot be converted keeps its value, and the rest of the record is converted.
for _, version in ipairs({ 5, 6 }) do
  result = run(version, "components", {
    { component_id = 3, drawable = 500, texture = 1 }, { component_id = 4, drawable = 600, texture = 1 },
    { component_id = 11, drawable = 412, texture = 1 },
  }, M)
  same(status(result), "component 3 500 not in list, component 4 600 missing, component 11 412 changed")
  local got = Json.decode(result.text)
  same(got[1], { component_id = 3, drawable = 500, texture = 1 })
  same(got[2], { component_id = 4, drawable = 600, texture = 1 })
  same(run(version, "components", { { component_id = 3, drawable = 500, texture = 1 } }, M).text, nil)
end

-- Garments that are not written as expected are left as they are.
local odd = { "text", { drawable = 412 }, { component_id = "11", drawable = 412 }, { component_id = 11 },
  { component_id = 11, drawable = "412" }, { component_id = 11, drawable = 1.5 } }
result = run(5, "components", odd, M)
same(result.text, nil)
same(#result.garments, #odd)
for _, garment in ipairs(result.garments) do same(garment.status, "invalid") end
same(asked, {})
-- Next to a good one, they are written back.
odd[7] = { component_id = 11, drawable = 412, extra = { a = 1 } }
result = run(5, "components", odd, M)
odd[7].drawable = 432
same(result.text, odd)
-- A whole number written with decimals is a number.
same(run(5, "components", '[{"component_id":11.0,"drawable":412.0}]', M).garments[1].status, "changed")

-- Other keys, such as an object instead of a list, also work.
result = run(5, "components", { a = { component_id = 11, drawable = 412 } }, M)
same(result.text, { a = { component_id = 11, drawable = 432 } })

-- Records without clothes that can be converted: nothing is written, and it says why.
local function problem(part, text, model, reason)
  for _, version in ipairs({ 5, 6 }) do
    local got = run(version, part, text, model)
    same(got.text, nil)
    same(got.problem, reason, tostring(text))
    same(#got.garments, 0)
  end
end
problem("skin", nil, nil, "empty")
problem("skin", "", nil, "empty")
problem("skin", "null", nil, "empty")
problem("hair", nil, M, "empty")
problem("skin", '{"model":', nil, "it cannot be read")
problem("skin", "7", nil, "other format")
problem("components", '"x"', M, "other format")
problem("components", { { component_id = 11, drawable = 412 } }, "a_m_y_beach_01", "other ped")
problem("components", { { component_id = 11, drawable = 412 } }, nil, "other ped")
problem("skin", skin("a_c_husky"), M, "other ped")
problem("skin", { pants = { item = 412, texture = 0 } }, M, "other format") -- qb-clothing
problem("skin", { sex = 0, torso_1 = 412, hair_1 = 420 }, nil, "other format") -- skinchanger
problem("components", {}, M, nil)

-- Without a model inside the skin, the one of the column is used. Missing sections are not a problem.
result = run(5, "skin", { components = { { component_id = 11, drawable = 412 } } }, F)
same(asked, { F .. " component 11 412" })
same(result.text, { components = { { component_id = 11, drawable = 432 } } })
result = run(5, "skin", { components = {}, props = 5, hair = {} }, F)
same(result.text, nil)
same(status(result), "component 2 nil invalid")

local ok = pcall(Illenium.convert, 7, "skin", "{}", M, convert, Json)
assert(not ok, "a version that is not known must not be guessed")

-- Tables of each version.
local function columns(version)
  local list = {}
  for _, t in ipairs(Illenium.tables(version)) do
    for _, c in ipairs(t.columns) do
      list[#list + 1] = ("%s.%s %s %s %s"):format(t.name, c.name, c.part, t.key, tostring(t.model))
    end
  end
  return table.concat(list, "\n")
end
local five = [[
playerskins.skin skin id model
users.skin skin identifier nil
player_outfits.components components id model
player_outfits.props props id model
]]
local management = [[
management_outfits.components components id model
management_outfits.props props id model]]
same(columns(5), five .. management)
same(columns(6), five .. "player_outfits.hair hair id model\n" .. management .. [[

starter_outfits.components components id model
starter_outfits.props props id model]])

-- Outfit columns that are too small. Tables that the server does not have are not a problem.
local types = {
  player_outfits = { components = "varchar", props = "text", hair = "varchar" },
  management_outfits = { components = "LONGTEXT", props = "varchar" },
  playerskins = { skin = "text" },
}
same(Illenium.narrowColumns(5, types), { { table = "player_outfits", column = "components" },
  { table = "management_outfits", column = "props" } })
same(Illenium.narrowColumns(6, { starter_outfits = { components = "mediumtext", props = "char" } }),
  { { table = "starter_outfits", column = "props" } })
same(Illenium.narrowColumns(5, { starter_outfits = { props = "char" } }), {})
same(Illenium.narrowColumns(6, {}), {})
