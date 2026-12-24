Wardlock = Wardlock or {}

local Ranges = {}
Wardlock.Ranges = Ranges

function Ranges.build(lists, convert, pause)
  local result, conversions = {}, 0
  for listNumber, list in pairs(lists) do
    result[listNumber] = {}
    for model, ped in pairs(list.peds) do
      result[listNumber][model] = {}
      for _, kind in ipairs({ "component", "prop" }) do
        result[listNumber][model][kind] = {}
        for index, slot in ipairs(ped[kind]) do
          local ranges = {}
          result[listNumber][model][kind][index] = ranges
          for number = 0, slot.total - 1 do
            local converted = convert(listNumber, model, kind, index - 1, number)
            conversions = conversions + 1
            if pause and conversions % 500 == 0 then pause() end

            local entry
            if converted.status == "ok" then
              entry = { first = number, count = 1, shift = converted.number - number }
            else
              entry = { first = number, count = 1, status = converted.status }
            end
            local previous = ranges[#ranges]
            if previous and previous.first + previous.count == number
              and previous.shift == entry.shift and previous.status == entry.status then
              previous.count = previous.count + 1
            else
              ranges[#ranges + 1] = entry
            end
          end
        end
      end
    end
  end
  return result
end

function Ranges.lookup(ranges, list, model, kind, slot, number)
  local integer = type(number) == "number" and math.tointeger(number) or nil
  if integer == -1 then return { number = -1, status = "none" } end
  if list == nil or ranges[list] == nil then return { number = number, status = "unknown list" } end
  slot = type(slot) == "number" and math.tointeger(slot) or nil

  local found
  if slot ~= nil and model ~= nil and kind ~= nil and ranges[list][model] and ranges[list][model][kind] then
    found = ranges[list][model][kind][slot + 1]
  end
  if not integer or not found then return { number = number, status = "not in list" } end

  local low, high = 1, #found
  while low <= high do
    local middle = (low + high) // 2
    local range = found[middle]
    if integer < range.first then
      high = middle - 1
    elseif integer >= range.first + range.count then
      low = middle + 1
    elseif range.shift ~= nil then
      return { number = integer + range.shift, status = "ok" }
    else
      return { number = integer, status = range.status }
    end
  end
  return { number = number, status = "not in list" }
end
