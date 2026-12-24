dofile("server/config_report.lua")

local Report = Wardlock.ConfigReport
local function same(got, want, label)
  assert(got == want, ("%s: got %s, want %s"):format(label or "value", tostring(got), tostring(want)))
end

local config, err = Report.load('Config.Blacklist = { male = {} }', "blacklist.lua")
same(err, nil)
assert(type(config.Blacklist) == "table")
local syntax, syntaxError = Report.load("Config = {", "bad.lua")
same(syntax, nil)
assert(type(syntaxError) == "string")
local runtime, runtimeError = Report.load("unknown_function()", "runtime.lua")
same(runtime, nil)
assert(type(runtimeError) == "string")
local absent, absentError = Report.load(nil, "missing.lua")
same(absent, nil)
same(absentError, "not found")
assert(rawget(_G, "Leak") == nil)
Report.load("Leak = 1", "leak.lua")
assert(rawget(_G, "Leak") == nil, "a file cannot set a global of wardlock")

local male = {
  hair = { { drawables = { [0] = 0, 1, 2, 3, 4, 5, 6, 7 } } },
  components = {
    masks = { { drawables = { 8 } } }, jackets = { { drawables = { 9 } } },
  },
  props = { hats = { { drawables = { 10 } } } },
}
local female = {
  hair = { { drawables = { 11 } } },
  components = { upperBody = { { drawables = { 12 } } } },
  props = { bracelets = { { drawables = { 13 } } } },
}
local files = {
  { name = "shared/blacklist.lua", table = "Blacklist", config = {
    WardlockList = 3, Blacklist = { male = male, female = female },
    Whitelist = { male = { hair = { { drawables = { 14 } } } } },
  } },
  { name = "shared/bad.lua", error = "syntax error" },
  { name = "shared/empty.lua", table = "Blacklist", config = { Blacklist = { male = {} } } },
}
local calls = {}
local function convert(list, model, kind, slot, number)
  calls[#calls + 1] = { list, model, kind, slot, number }
  if number == 0 then return { number = 2, status = "ok" } end
  if number == 1 then return { number = 1.0, status = "ok" } end
  if number == 2 then return { number = -1, status = "none" } end
  if number == 3 then return { number = 3, status = "missing" } end
  if number == 4 then return { number = 4, status = "not in list" } end
  if number == 5 then return { number = 5, status = "unknown list" } end
  if number == 6 then return { number = 6, status = "ok" } end
  if number == 7 then return { number = 7, status = "not in list" } end
  return { number = number, status = "missing" }
end
local result = Report.check(files, convert)
same(result.unchanged, 3, "unchanged including none")
same(#result.failed, 1)
same(result.failed[1].file, "shared/bad.lua")
same(#result.entries, 12)
same(result.entries[1].number, 0, "index zero first")
same(result.entries[1].status, "moved")
same(result.entries[1].new, 2)
same(result.entries[2].number, 3)
same(result.entries[2].status, "missing")
same(result.entries[3].number, 4)
same(result.entries[4].number, 5)
same(result.entries[5].number, 7)
same(result.entries[6].number, 8)
same(result.entries[6].model, "mp_m_freemode_01")
same(result.entries[6].section, "components.masks")
same(result.entries[6].list, 3)
same(result.entries[6].table, "Blacklist")
same(result.entries[7].section, "components.jackets")
same(result.entries[7].model, "mp_m_freemode_01")
same(result.entries[8].section, "props.hats")
same(result.entries[8].status, "missing")
same(result.entries[9].number, 11)
same(result.entries[9].model, "mp_f_freemode_01")
same(result.entries[9].section, "hair")
same(result.entries[10].section, "components.upperBody")
same(result.entries[11].section, "props.bracelets")
same(result.entries[12].table, "Whitelist")
same(result.entries[12].number, 14)
same(calls[1][1], 3, "configured list")
same(calls[1][2], "mp_m_freemode_01")
same(calls[1][3], "component")
same(calls[1][4], 2)
same(calls[2][5], 1)
same(calls[9][3], "component")
same(calls[9][4], 1)
same(calls[10][3], "component")
same(calls[10][4], 11)
same(calls[11][3], "prop")
same(calls[11][4], 0)
same(calls[12][1], 3)
same(calls[12][4], 2)
same(calls[13][4], 3)
same(calls[14][3], "prop")
same(calls[14][4], 7)
local defaultConfig = { Blacklist = { male = { hair = { { drawables = { 20 } } } } } }
Report.check({ { name = "default.lua", table = "Blacklist", config = defaultConfig } }, convert)
same(calls[16][1], 1, "default list")

local numericConfig = { Blacklist = { male = { hair = { { drawables = { 1.5, "x", 5.0 } } } } } }
local numeric = Report.check({
  { name = "bad-numbers", table = "Blacklist", config = numericConfig },
}, function(_, _, _, _, number)
  assert(number == 5 and math.type(number) == "integer", "convert should receive integer 5")
  return { number = number, status = "ok" }
end)
same(#numeric.entries, 2)
same(numeric.entries[1].status, "invalid")
same(numeric.entries[1].number, 1.5)
same(numeric.entries[2].status, "invalid")
same(numeric.entries[2].number, "x")
same(numeric.unchanged, 1, "5.0 is an integer")

local text, mustFix = Report.text({ entries = {
  { file = "a.lua", list = 2, table = "Blacklist", model = "mp_m_freemode_01", section = "hair",
    number = 4, status = "moved", new = 7 },
  { file = "a.lua", list = 2, table = "Whitelist", model = "mp_f_freemode_01", section = "props.hats",
    number = 8, status = "missing" },
}, failed = { { file = "b.lua", error = "bad" } }, unchanged = 1 }, 9)
same(mustFix, true)
same(text, "wardlock: numbers in the clothing configuration, compared with clothing list 9\n"
  .. "b.lua: could not be read: bad\n"
  .. "a.lua (numbers of list 2)\n"
  .. "  Blacklist mp_m_freemode_01 hair: 4 -> 7\n"
  .. "  Whitelist mp_f_freemode_01 props.hats: 8 missing\n"
  .. "1 number did not move\n")
local clean, cleanMustFix = Report.text({ entries = {}, failed = {}, unchanged = 2 }, 1)
same(cleanMustFix, false)
same(clean, "wardlock: numbers in the clothing configuration, compared with clothing list 1\n"
  .. "Nothing to fix.\n2 numbers did not move\n")

-- A file that runs without its table was not checked, so the report cannot say that everything is right.
local function reportOf(source, name, tableName)
  local loaded, loadError = Report.load(source, name)
  local checked = Report.check({ { name = name, table = tableName, config = loaded, error = loadError } }, convert)
  return Report.text(checked, 2)
end
local TITLE = "wardlock: numbers in the clothing configuration, compared with clothing list 2\n"
for source, want in pairs({
  ["Config.BlackList = { male = {} }"] = "Blacklist",
  ["Config.Blacklist = 5"] = "Blacklist",
  ["Config = nil"] = "Blacklist",
  ["Config = 5"] = "Blacklist",
  [""] = "Whitelist",
}) do
  local report, fix = reportOf(source, "file.lua", want)
  same(report, TITLE .. "file.lua: Config." .. want .. " was not found\n0 numbers did not move\n", source)
  same(fix, true, source)
end
local emptyTable, emptyFix = reportOf("Config.Blacklist = {}", "file.lua", "Blacklist")
same(emptyTable, TITLE .. "Nothing to fix.\n0 numbers did not move\n", "an empty table is right")
same(emptyFix, false)
