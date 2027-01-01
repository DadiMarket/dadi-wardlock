-- Runs the manifest with fake functions, because a misspelled name is not an error for Lua.
local known = {
  fx_version = true, game = true, name = true, author = true, description = true, version = true,
  shared_scripts = true, client_scripts = true, server_scripts = true, dependency = true, file = true, provide = true,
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
assert(seen.provide == "dadi-wardlock", "the lines of illenium-appearance keep working if the folder is renamed")
assert(seen.shared_scripts[1] == "config.lua", "config.lua must load first")

assert(seen.file == "illenium/outfits.lua", "clients only download the files of the manifest")

-- The server files are listed one by one, so a new one must not be forgotten. main.lua uses the others.
local listed = {}
for _, file in ipairs(seen.server_scripts) do listed[file] = true end
local files = assert(io.popen("ls server/*.lua"))
for file in files:lines() do assert(listed[file], file .. " is missing in fxmanifest.lua") end
files:close()
assert(seen.server_scripts[#seen.server_scripts] == "server/main.lua", "main.lua must load last")

-- A module kept in a local must have loaded before the file that reads it.
local loading
Wardlock = setmetatable({}, {
  __index = function(_, module) error(("missing Wardlock.%s while loading %s"):format(module, loading), 2) end,
})
local function run(file)
  loading = file
  dofile(file)
end
for _, entry in ipairs(seen.shared_scripts) do
  if entry == "shared/*.lua" then
    local shared = assert(io.popen("ls shared/*.lua"))
    for file in shared:lines() do run(file) end
    shared:close()
  else
    run(entry)
  end
end
for _, file in ipairs(seen.server_scripts) do
  if file:sub(1, 1) ~= "@" and file ~= "server/main.lua" then run(file) end
end
setmetatable(Wardlock, nil)
