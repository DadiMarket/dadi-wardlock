Wardlock = Wardlock or {}

local ConfigReport = {}
Wardlock.ConfigReport = ConfigReport

local MODELS = {
  { name = "male", model = "mp_m_freemode_01" },
  { name = "female", model = "mp_f_freemode_01" },
}
local COMPONENTS = {
  { name = "masks", slot = 1 }, { name = "upperBody", slot = 3 }, { name = "lowerBody", slot = 4 },
  { name = "bags", slot = 5 }, { name = "shoes", slot = 6 }, { name = "scarfAndChains", slot = 7 },
  { name = "shirts", slot = 8 }, { name = "bodyArmor", slot = 9 }, { name = "decals", slot = 10 },
  { name = "jackets", slot = 11 },
}
local PROPS = {
  { name = "hats", slot = 0 }, { name = "glasses", slot = 1 }, { name = "ear", slot = 2 },
  { name = "watches", slot = 6 }, { name = "bracelets", slot = 7 },
}

function ConfigReport.load(text, name)
  if type(text) ~= "string" then return nil, "not found" end
  local env = { Config = {} }
  local chunk, err = load(text, "@" .. tostring(name), "t", env)
  if not chunk then return nil, err end
  local ok, runError = pcall(chunk)
  if not ok then return nil, tostring(runError) end
  return env.Config
end

local function appendDrawable(result, convert, file, list, tableName, model, section, kind, slot, number)
  local converted
  local status
  local integer = type(number) == "number" and math.tointeger(number) or nil
  if not integer then
    status = "invalid"
  else
    number = integer
    converted = convert(list, model, kind, slot, number)
    status = converted.status
    if status == "none" or (status == "ok" and converted.number == number) then
      result.unchanged = result.unchanged + 1
      return
    end
  end
  local entry = {
    file = file, list = list, table = tableName, model = model, section = section,
    number = number, status = status,
  }
  if status == "ok" then
    entry.status, entry.new = "moved", converted.number
  end
  result.entries[#result.entries + 1] = entry
end

local function scanSection(result, convert, file, list, tableName, model, sectionName, section, kind, slot)
  if type(section) ~= "table" then return end
  for _, item in ipairs(section) do
    if type(item) == "table" and type(item.drawables) == "table" then
      local drawables = item.drawables
      local name = sectionName
      if drawables[0] ~= nil then
        appendDrawable(result, convert, file, list, tableName, model, name, kind, slot, drawables[0])
      end
      for index = 1, #drawables do
        appendDrawable(result, convert, file, list, tableName, model, name, kind, slot, drawables[index])
      end
    end
  end
end

local function scanList(result, convert, file, list, tableName, listConfig)
  if type(listConfig) ~= "table" then return end
  for _, modelInfo in ipairs(MODELS) do
    local modelConfig = listConfig[modelInfo.name]
    if type(modelConfig) == "table" then
      scanSection(result, convert, file, list, tableName, modelInfo.model, "hair", modelConfig.hair, "component", 2)
      local components = modelConfig.components
      if type(components) == "table" then
        for _, info in ipairs(COMPONENTS) do
          scanSection(result, convert, file, list, tableName, modelInfo.model,
            "components." .. info.name, components[info.name], "component", info.slot)
        end
      end
      local props = modelConfig.props
      if type(props) == "table" then
        for _, info in ipairs(PROPS) do
          scanSection(result, convert, file, list, tableName, modelInfo.model,
            "props." .. info.name, props[info.name], "prop", info.slot)
        end
      end
    end
  end
end

-- Each file is { name, table, config } or { name, error }. `table` is the table of `Config` that the file must have:
-- without it nothing would be checked, and the report would look right.
function ConfigReport.check(files, convert)
  local result = { entries = {}, unchanged = 0, failed = {} }
  for _, file in ipairs(files) do
    if file.error then
      result.failed[#result.failed + 1] = { file = file.name, error = file.error }
    else
      local config = type(file.config) == "table" and file.config or {}
      if type(config[file.table]) ~= "table" then
        result.failed[#result.failed + 1] = { file = file.name, table = file.table }
      end
      local list = config.WardlockList
      if list == nil then list = 1 end
      scanList(result, convert, file.name, list, "Blacklist", config.Blacklist)
      scanList(result, convert, file.name, list, "Whitelist", config.Whitelist)
    end
  end
  return result
end

function ConfigReport.text(result, current)
  local mustFix = #result.entries > 0 or #result.failed > 0
  local lines = { "wardlock: numbers in the clothing configuration, compared with clothing list " .. tostring(current) }
  for _, failed in ipairs(result.failed) do
    lines[#lines + 1] = failed.file .. ": "
      .. (failed.table and ("Config.%s was not found"):format(failed.table) or "could not be read: " .. failed.error)
  end
  local groups, groupOrder = {}, {}
  for _, entry in ipairs(result.entries) do
    local group = groups[entry.file]
    if not group then
      group = { list = entry.list, entries = {} }
      groups[entry.file] = group
      groupOrder[#groupOrder + 1] = entry.file
    end
    group.entries[#group.entries + 1] = entry
  end
  for _, file in ipairs(groupOrder) do
    local group = groups[file]
    lines[#lines + 1] = file .. " (numbers of list " .. tostring(group.list) .. ")"
    for _, entry in ipairs(group.entries) do
      local line = ("  %s %s %s: %s"):format(entry.table, entry.model, entry.section, tostring(entry.number))
      if entry.status == "moved" then
        line = line .. " -> " .. tostring(entry.new)
      else
        line = line .. " " .. entry.status
      end
      lines[#lines + 1] = line
    end
  end
  if not mustFix then lines[#lines + 1] = "Nothing to fix." end
  local count = result.unchanged
  lines[#lines + 1] = (count == 1 and "1 number did not move" or tostring(count) .. " numbers did not move")
  return table.concat(lines, "\n") .. "\n", mustFix
end
