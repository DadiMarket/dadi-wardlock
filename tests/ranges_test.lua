dofile("shared/clothing_list.lua")
dofile("shared/ranges.lua")

local model = Wardlock.ClothingList.models[1]

local function makeList(totals)
  local ped = { component = {}, prop = {} }
  for _, kind in ipairs({ "component", "prop" }) do
    local count = kind == "component" and Wardlock.ClothingList.slots.component
      or Wardlock.ClothingList.slots.prop
    for slot = 1, count do
      local total = totals[kind .. slot] or 0
      local textures = {}
      for number = 1, total do textures[number] = 1 end
      ped[kind][slot] = { total = total, textures = { textures } }
    end
  end
  return { peds = { [model] = ped } }
end

local lists = {
  [1] = makeList({ component1 = 6, component2 = 500 }),
  [3] = makeList({ component1 = 3 }),
}

local function convert(list, _, kind, slot, number)
  if list == 1 and kind == "component" and slot == 0 then
    if number == 2 then return { number = number + 20, status = "ok" } end
    if number == 4 then return { number = number, status = "missing" } end
    return { number = number + 10, status = "ok" }
  end
  if list == 1 and kind == "component" and slot == 1 then
    return { number = number + 5, status = "ok" }
  end
  return { number = number, status = "ok" }
end

local pauses = 0
local ranges = Wardlock.Ranges.build(lists, convert, function() pauses = pauses + 1 end)
assert(pauses == 1, "pause once after 500 conversions")

local first = ranges[1][model].component[1]
assert(#first == 5)
assert(first[1].first == 0 and first[1].count == 2 and first[1].shift == 10)
assert(first[2].first == 2 and first[2].count == 1 and first[2].shift == 20)
assert(first[3].first == 3 and first[3].count == 1 and first[3].shift == 10)
assert(first[4].first == 4 and first[4].count == 1 and first[4].status == "missing")
assert(first[5].first == 5 and first[5].count == 1 and first[5].shift == 10)
assert(#ranges[1][model].component[2] == 1 and ranges[1][model].component[2][1].count == 500)
assert(#ranges[1][model].component[3] == 0, "empty slot")
assert(ranges[3] and not ranges[2], "list number gap")

for listNumber, list in pairs(lists) do
  local ped = list.peds[model]
  for _, kind in ipairs({ "component", "prop" }) do
    for slot, data in ipairs(ped[kind]) do
      for number = 0, data.total - 1 do
        local got = Wardlock.Ranges.lookup(ranges, listNumber, model, kind, slot - 1, number)
        local want = convert(listNumber, model, kind, slot - 1, number)
        assert(got.number == want.number and got.status == want.status,
          ("list %d %s %d number %d"):format(listNumber, kind, slot - 1, number))
      end
    end
  end
end

local function check(number, status, want)
  local got = Wardlock.Ranges.lookup(ranges, 1, model, "component", 0, number)
  assert(got.status == status and got.number == want)
end

check(-1, "none", -1)
check(1.5, "not in list", 1.5)
check(6, "not in list", 6)
local integral = Wardlock.Ranges.lookup(ranges, 1, model, "component", 1, 12.0)
assert(integral.number == 17 and integral.status == "ok" and math.type(integral.number) == "integer")
local unknownList = Wardlock.Ranges.lookup(ranges, 0, model, "component", 0, 0)
assert(unknownList.number == 0 and unknownList.status == "unknown list")
local absent = Wardlock.Ranges.lookup(ranges, 1, "unknown", "component", 0, 0)
assert(absent.number == 0 and absent.status == "not in list")
