dofile("shared/clothing_list.lua")
dofile("server/clothing_list.lua")
local List = Wardlock.ClothingList
local sample = dofile("tests/sample_list.lua")
local M, F = "mp_m_freemode_01", "mp_f_freemode_01"

local list = assert(List.check(sample()))
local text = List.encode(list)
assert(text == List.encode(assert(List.check(sample()))), "two equal lists have the same text")
assert(text:find(M .. ":,my_pack\ncomponent 0:4 1,2\n", 1, true), text)
assert(select(2, text:gsub("\n", "")) == 2 * 26 - 1)

-- It returns a copy without anything that it does not know.
local extra = sample()
extra.more, extra.peds.other, extra.peds[M].more = 1, {}, 1
local clean = List.check(extra)
assert(clean.more == nil and clean.peds.other == nil and clean.peds[M].more == nil)
assert(clean.peds[M].component ~= extra.peds[M].component)

-- Every difference in the clothing changes the text. The game build does not.
local function changed(edit)
  local other = sample()
  edit(other)
  return List.encode(assert(List.check(other))) ~= text
end
assert(changed(function(l) l.peds[F].collections[2] = "renamed" end))
assert(changed(function(l) l.peds[F].component[12].textures[2][1] = 3 end))
assert(changed(function(l) l.peds[M].prop[13] = { total = 1, textures = { {}, { 1 } } } end))
assert(changed(function(l) l.peds[M].component[1].textures = { { 4 }, { 1, 2 } } end), "same numbers, other collection")
assert(not changed(function(l) l.build = 3570 end))

-- Incomplete, malformed or huge lists.
local function rejected(edit, want)
  local bad = sample()
  bad = edit(bad) or bad
  local result, reason = List.check(bad)
  assert(result == nil and reason:find(want, 1, true), ("want '%s', got %s"):format(want, tostring(reason)))
end
for _, value in ipairs({ "text", 5, true }) do
  rejected(function() return value end, "not a list")
end
assert(List.check(nil) == nil)
rejected(function(l) l.build = "3407" end, "build")
rejected(function(l) l.build = 0 / 0 end, "build")
rejected(function(l) l.peds = 5 end, "no peds")
rejected(function(l) l.peds[F] = nil end, F .. " is missing")
for _, names in ipairs({
  5, {}, { "my_pack" }, { "", "" }, { "", "a", "a" }, { "", 5 }, { "", ("x"):rep(65) }, { "", "a\nb" }, { "", "a,b" },
  { "", x = "a" }, { "", nil, "b" },
}) do
  rejected(function(l) l.peds[M].collections = names end, "wrong collections")
end
rejected(function(l) l.peds[M].collections[3] = "one_more" end, "wrong")
rejected(function(l) l.peds[M].component[12] = nil end, "component slots")
rejected(function(l) l.peds[M].component[13] = { total = 0, textures = { {}, {} } } end, "component slots")
rejected(function(l) l.peds[M].prop = "x" end, "prop slots")
rejected(function(l) l.peds[M].component[3] = 5 end, "component 2")
rejected(function(l) l.peds[M].component[3].textures = nil end, "component 2")
rejected(function(l) l.peds[M].component[3].textures[2] = nil end, "component 2")
rejected(function(l) l.peds[M].component[3].textures[1][1] = nil end, "component 2")
rejected(function(l) l.peds[M].component[3].total = 4 end, "component 2")
for _, textures in ipairs({ -1, 1.5, 0 / 0, 1001, "4", {} }) do
  rejected(function(l) l.peds[M].component[3].textures[1][1] = textures end, "component 2")
end
rejected(function(l)
  for i = 1, 12 do l.peds[F].component[i] = { total = 0, textures = { {}, {} } } end
end, F .. " has no garments")
rejected(function(l)
  local many = {}
  for i = 1, 200001 do many[i] = 1 end
  l.peds[M].component[1] = { total = 200001, textures = { many, {} } }
end, "component 0")

-- Lists with holes: `#` can give any border, so the keys themselves are checked.
for _, holes in ipairs({ { 1, 2, 4, 9 }, { 1, 2, 3, 4, 6 }, { 2 }, { 1, 3 }, { 1, 2, 4, 8 } }) do
  rejected(function(l)
    local textures = {}
    for _, key in ipairs(holes) do textures[key] = 1 end
    l.peds[M].component[1] = { total = #holes, textures = { textures, {} } }
  end, "component 0")
  -- The same with a table that was built with room for more, as a decoder does.
  rejected(function(l)
    local textures = { 1, 1, 1, 1, 1, 1, 1, 1, 1 }
    local keep = {}
    for _, key in ipairs(holes) do keep[key] = true end
    for key = 1, 9 do if not keep[key] then textures[key] = nil end end
    l.peds[M].component[1] = { total = #holes, textures = { textures, {} } }
  end, "component 0")
end
