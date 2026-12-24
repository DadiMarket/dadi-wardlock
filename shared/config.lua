Wardlock = Wardlock or {}

function Wardlock.checkConfig(config)
  local errors = {}
  if type(config) ~= "table" then
    errors = { "Config must be a table" }
    return errors
  end

  if config.Debug ~= true and config.Debug ~= false then
    table.insert(errors, "Config.Debug must be true or false")
  end

  local unknown = {}
  for key in pairs(config) do
    if key ~= "Debug" then
      table.insert(unknown, ("Config.%s is not a known option"):format(tostring(key)))
    end
  end
  table.sort(unknown)
  for i = 1, #unknown do
    table.insert(errors, unknown[i])
  end

  return errors
end
