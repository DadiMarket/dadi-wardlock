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
files["server"] = {
  ignore = { "113" },
  read_globals = { io = { fields = { "readdir" } }, os = { fields = { "nanotime" } } }, -- FiveM adds them
}
-- These files run inside illenium-appearance, and replace its functions.
files["illenium"] = {
  globals = { "Framework", "Database" },
  read_globals = {
    Config = { fields = { Outfits = { read_only = false, other_fields = true } }, other_fields = true },
    AddEventHandler = {}, GetGameTimer = {}, GetPlayers = {}, IsDuplicityVersion = {}, Wait = {},
    exports = { other_fields = true }, GetConvar = {}, json = { other_fields = true }, lib = { other_fields = true }, source = {},
    TriggerClientEvent = {}, TriggerEvent = {},
  },
}
-- This one runs inside qb-clothing, and replaces the functions that register its events.
files["qb-clothing"] = {
  read_globals = {
    AddEventHandler = {}, CreateThread = {}, GetConvar = {}, GetGameTimer = {}, TriggerClientEvent = {}, Wait = {},
    exports = { other_fields = true }, json = { other_fields = true }, source = {},
  },
}
files["config.lua"] = { globals = { "Config" } }
