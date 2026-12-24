-- The smallest JSON that the tests need. Keys are sorted, so equal tables give equal texts. An empty table is `[]`.
local Json = {}

function Json.encode(value)
  if type(value) == "string" then return '"' .. value:gsub('[%c"\\]', function(c)
    return ("\\u%04x"):format(c:byte())
  end) .. '"' end
  if type(value) ~= "table" then return tostring(value) end
  local parts = {}
  if next(value) == nil or #value > 0 then
    for i, item in ipairs(value) do parts[i] = Json.encode(item) end
    return "[" .. table.concat(parts, ",") .. "]"
  end
  for key, item in pairs(value) do parts[#parts + 1] = Json.encode(key) .. ":" .. Json.encode(item) end
  table.sort(parts)
  return "{" .. table.concat(parts, ",") .. "}"
end

-- Raises an error if the text is not valid.
function Json.decode(text)
  local at = 1
  local function take(pattern)
    local from, to, found = text:find("^%s*(" .. pattern .. ")", at)
    if from then at = to + 1 end
    return found
  end
  local value
  local function members(close, read)
    if take(close) then return end
    repeat read() until not take(",")
    assert(take(close), "broken JSON")
  end
  function value()
    local result = {}
    if take("{") then
      members("}", function()
        local key = value()
        assert(type(key) == "string" and take(":"), "broken JSON")
        result[key] = value()
      end)
      return result
    elseif take("%[") then
      members("%]", function() result[#result + 1] = value() end)
      return result
    end
    local word = take('"[^"]*"')
    if word then return (word:sub(2, -2):gsub("\\u(%x%x%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end
    word = take("[%w%.%+%-]+")
    if word == "null" then return nil end
    if word == "true" or word == "false" then return word == "true" end
    return assert(tonumber(word), "broken JSON")
  end
  local result = value()
  assert(not text:find("%S", at), "broken JSON")
  return result
end

return Json
