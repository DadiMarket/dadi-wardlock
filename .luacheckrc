std = "lua54"
max_line_length = 120
exclude_files = { ".git" }

globals = { "Wardlock" }
read_globals = { "Config" }

-- fxmanifest.lua is a list of calls to functions that FiveM provides.
files["fxmanifest.lua"] = { ignore = { "113" } }

-- FiveM adds thousands of natives as globals, so reading an unknown global is allowed here.
-- Code in shared/ and tests/ stays strict: it must run without the game.
files["client"] = { ignore = { "113" } }
files["server"] = { ignore = { "113" } }
files["config.lua"] = { globals = { "Config" } }
