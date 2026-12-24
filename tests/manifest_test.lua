-- Runs the manifest with fake functions, because a misspelled name is not an error for Lua.
local known = {
  fx_version = true, game = true, name = true, author = true, description = true, version = true,
  shared_scripts = true, client_scripts = true, server_scripts = true,
}
local seen = {}
local env = setmetatable({}, {
  __index = function(_, name)
    assert(known[name], "unknown entry in fxmanifest.lua: " .. name)
    return function(value) seen[name] = value end
  end,
})
assert(loadfile("fxmanifest.lua", "t", env))()

for name in pairs(known) do assert(seen[name], "missing in fxmanifest.lua: " .. name) end
assert(seen.fx_version == "cerulean")
assert(seen.game == "gta5")
assert(seen.shared_scripts[1] == "config.lua", "config.lua must load first")
