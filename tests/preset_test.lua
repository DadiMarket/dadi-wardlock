dofile("shared/clothing_list.lua")
dofile("shared/preset.lua")

local M = "mp_m_freemode_01"
local F = "mp_f_freemode_01"

local function same(got, want, name)
  assert(got == want and math.type(got) == math.type(want),
    ("%s: got %s, want %s"):format(name or "value", tostring(got), tostring(want)))
end

local function equal(got, want, name)
  if type(got) ~= type(want) then error((name or "value") .. ": type differs") end
  if type(got) ~= "table" then same(got, want, name); return end
  for key, value in pairs(want) do equal(got[key], value, name) end
  for key in pairs(got) do assert(want[key] ~= nil, (name or "value") .. ": unexpected key") end
end

local calls = {}
local source = {
  ready = true,
  hasList = function(list) return list == 1 or list == 3 end,
  convert = function(list, model, kind, slot, number)
    calls[#calls + 1] = { list, model, kind, slot, number }
    if number == -1 then return { number = -1, status = "none" } end
    if number == 99 then return { number = number, status = "missing" } end
    return { number = number + list, status = "ok" }
  end,
}

local original = {
  wardlock = 3.0,
  components = {
    { component_id = 0, drawable = 2, texture = 4, extra = "keep" },
    { component_id = 1, drawable = -1, texture = 8 },
    "unchanged",
    { component_id = "bad", drawable = "bad" },
    { component_id = 2, drawable = "bad" },
    { drawable = 4 },
  },
  props = { { prop_id = 0, drawable = 99, texture = 7 } },
  mask = { item = 5, texture = 2 },
  hat = { item = 6, texture = 3 },
  mystery = { item = 7, texture = 1 },
  outfitData = { pants = { item = 8, texture = 6 }, glass = { item = 9, texture = 5 } },
}
local function clone(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, item in pairs(value) do result[clone(key)] = clone(item) end
  return result
end
local before = clone(original)
local converted, problems = Wardlock.Preset.convert(original, { model = M, list = 1 }, source)
equal(original, before, "input unchanged")
same(converted.components[1].drawable, 5)
same(converted.components[1].texture, 4)
same(converted.components[1].extra, "keep")
same(converted.components[2].drawable, -1)
same(converted.props[1].drawable, 99)
same(converted.mask.item, 8)
same(converted.hat.item, 9)
same(converted.outfitData.pants.item, 11)
same(converted.outfitData.glass.item, 12)
same(converted.mystery.item, 7)
same(#problems, 4)
same(problems[1].key, "components.4")
same(problems[1].status, "invalid")
same(problems[2].key, "components.5")
same(problems[2].status, "invalid")
same(problems[3].key, "components.6")
same(problems[3].status, "invalid")
same(problems[4].key, "props.1")
same(problems[4].status, "missing")
-- Invalid list entries do not prevent the valid entries from converting.
same(converted.components[5].drawable, "bad")
same(converted.components[6].drawable, 4)
same(calls[1][1], 3, "preset list overrides options")
same(calls[1][2], M)
same(calls[1][3], "component")
same(calls[1][4], 0)

-- Option list is used when the preset has no mark, then list 1 is the default.
calls = {}
local optionPreset = { shoes = { item = 1, texture = 10 } }
local optionConverted = Wardlock.Preset.convert(optionPreset, { model = F, list = 3.0 }, source)
same(optionConverted.shoes.item, 4)
same(calls[1][1], 3)
same(calls[1][2], F)
calls = {}
local defaultConverted = Wardlock.Preset.convert(optionPreset, { model = M }, source)
same(defaultConverted.shoes.item, 2)
same(calls[1][1], 1)

local function status(preset, options, inputSource, want, name)
  local result, issues = Wardlock.Preset.convert(preset, options, inputSource)
  same(issues[1].status, want, name)
  return result, issues
end
local notPreset, invalid = status("no", { model = M }, source, "invalid preset")
same(notPreset, "no")
same(invalid[1].key, nil)
local unknownModel = status({ mask = { item = 1 } }, { model = "other" }, source, "unknown model")
same(unknownModel.mask.item, 1)
local unavailable = { ready = false, hasList = source.hasList, convert = source.convert }
status({}, { model = M }, unavailable, "not ready")
local unknownList, listProblem = status({}, { model = M, list = 0 }, source, "unknown list")
same(listProblem[1].list, 0)
equal(unknownList, {})
local absentList, absentProblem = status({}, { model = M, list = 2 }, source, "unknown list")
same(absentProblem[1].list, 2)
equal(absentList, {})
local none, noneProblems = Wardlock.Preset.convert(
  { components = { { component_id = 0, drawable = -1 } } }, { model = M }, source)
same(none.components[1].drawable, -1)
same(#noneProblems, 0)

-- Named invalid values report a problem, while unknown names and non-table entries remain untouched.
local named = { mask = { item = "bad" }, arms = false, unrelated = "x" }
local namedCopy, namedProblems = Wardlock.Preset.convert(named, { model = M }, source)
same(namedCopy.mask.item, "bad")
same(namedCopy.arms, false)
same(namedCopy.unrelated, "x")
same(#namedProblems, 1)
same(namedProblems[1].key, "mask")
same(namedProblems[1].status, "invalid")

-- Non-integer garment numbers and slots are invalid and remain unchanged.
local fractional, fractionalProblems = Wardlock.Preset.convert({
  components = {
    { component_id = 0, drawable = 1.5 },
    { component_id = 0.5, drawable = 4 },
  },
  mask = { item = 2.5 },
}, { model = M }, source)
same(fractional.components[1].drawable, 1.5)
same(fractional.components[2].component_id, 0.5)
same(fractional.components[2].drawable, 4)
same(fractional.mask.item, 2.5)
same(#fractionalProblems, 3)
same(fractionalProblems[1].key, "components.1")
same(fractionalProblems[2].key, "components.2")
same(fractionalProblems[3].key, "mask")

-- Problems retain numeric array order rather than sorting positions as text.
local ordered = { components = {} }
for i = 1, 11 do
  ordered.components[i] = { component_id = 0, drawable = 1 }
end
-- Use invalid strings at positions 2 and 10 to check the problem order.
ordered.components[2].drawable = "bad"
ordered.components[10].drawable = "bad"
local _, orderedProblems = Wardlock.Preset.convert(ordered, { model = M }, source)
same(#orderedProblems, 2)
same(orderedProblems[1].key, "components.2")
same(orderedProblems[2].key, "components.10")

-- Models are accepted from the shared model list, not a hard-coded copy.
local models = Wardlock.ClothingList.models
models[#models + 1] = "custom_model"
local custom, customProblems = Wardlock.Preset.convert({}, { model = "custom_model" }, source)
models[#models] = nil
equal(custom, {})
same(#customProblems, 0)

-- A known number that cannot be converted keeps its original number and reports the status.
local missing = Wardlock.Preset.convert({ shoes = { item = 99, texture = 12 } }, { model = M }, source)
same(missing.shoes.item, 99)
same(missing.shoes.texture, 12)

-- A selected mark takes priority even when it is invalid.
local badMark, badMarkProblems = Wardlock.Preset.convert({ wardlock = -2 }, { model = M, list = 3 }, source)
same(badMarkProblems[1].status, "unknown list")
same(badMarkProblems[1].list, -2)
equal(badMark, { wardlock = -2 })

-- A hole does not stop the conversion, and a list can use the slots as keys, starting at 0.
local holes = Wardlock.Preset.convert({
  components = { [1] = { component_id = 0, drawable = 1 }, [3] = { component_id = 2, drawable = 99 } },
  props = { [0] = { prop_id = 0, drawable = 2 }, [6] = { prop_id = 6, drawable = 3 } },
}, { model = M }, source)
same(holes.components[1].drawable, 2)
same(holes.props[0].drawable, 3)
same(holes.props[6].drawable, 4)
local _, holeProblems = Wardlock.Preset.convert({
  components = { [1] = { component_id = 0, drawable = 1 }, [3] = { component_id = 2, drawable = 99 } },
}, { model = M }, source)
same(#holeProblems, 1)
same(holeProblems[1].key, "components.3")
same(holeProblems[1].status, "missing")

-- A table with a metatable, such as a function that crossed an export, is kept as it is and never copied.
local collected = 0
do
  local gc = { __gc = function() collected = collected + 1 end }
  local reference = setmetatable({ __cfx_functionReference = "ref" }, gc)
  local withFunction = { onApply = reference, components = { { component_id = 0, drawable = 1 } } }
  local keptFunction = Wardlock.Preset.convert(withFunction, { model = M }, source)
  assert(keptFunction.onApply == reference, "the reference is the same table")
  same(keptFunction.components[1].drawable, 2)
  local wrapped = setmetatable({ components = { { component_id = 0, drawable = 1 } } }, {})
  local keptPreset, wrappedProblems = Wardlock.Preset.convert(wrapped, { model = M }, source)
  assert(keptPreset == wrapped and wrapped.components[1].drawable == 1, "a preset with a metatable is not changed")
  same(wrappedProblems[1].status, "invalid preset")
end
collectgarbage()
collectgarbage()
same(collected, 1)
