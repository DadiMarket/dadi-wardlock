-- luacheck: ignore 1
-- Runs the whole command with a fake FiveM.
local big = "RSC7" .. ("a"):rep(20000)
local folders = {
  ["@pack/stream"] = { ".", "..", "b.ytd", "a.ydd", "copy.ydd", "readme.txt", "sub", "locked" },
  ["@pack/stream/sub"] = { "c.YDD", "bad.ytd", "d.ymt" },
  ["@empty/stream"] = { "." },
}
local contents = {
  ["@pack/stream/a.ydd"] = big, ["@pack/stream/copy.ydd"] = big,
  ["@pack/stream/b.ytd"] = "FXAP" .. ("b"):rep(100),
  ["@pack/stream/sub/c.YDD"] = "RSC7c", ["@pack/stream/sub/d.ymt"] = "",
}
local clock = 0
local opened, closed, waits, handler, out, saved = 0, 0, 0, nil, {}, {}

io.readdir = function(path)
  local names = folders[path]
  if not names then error("no access") end
  local i = 0
  return {
    lines = function() return function() i = i + 1 return names[i] end end,
    close = function() end,
  }
end
io.open = function(path, mode)
  assert(mode == "rb", "files must be opened with rb")
  local data = contents[path]
  if not data then return nil, "denied" end
  opened = opened + 1
  local file = io.tmpfile()
  file:write(data)
  file:seek("set", 0)
  return {
    read = function(_, ...)
      clock = clock + 1000000000 -- each read takes one second
      return file:read(...)
    end,
    seek = function(_, ...) return file:seek(...) end,
    close = function() closed = closed + 1 return file:close() end,
  }
end
os.nanotime = function() clock = clock + 1000000 return clock end
GetResourcePath = function(name) return (name == "pack" or name == "empty") and "/x/" .. name or "" end
GetCurrentResourceName = function() return "check-files" end
SaveResourceFile = function(resource, file, text, length)
  assert(resource == "check-files" and length == -1)
  saved[file] = text
  return true
end
CreateThread = function(fn) fn() end
Wait = function() waits = waits + 1 end
RegisterCommand = function(name, fn, restricted)
  assert(name == "wardlock_check_files" and restricted == true)
  handler = fn
end
print = function(line) out[#out + 1] = line end

dofile("tools/check-files/logic.lua")
dofile("tools/check-files/server.lua")

local function run(source, ...)
  out = {}
  handler(source, { ... })
  return table.concat(out, "\n")
end
local function has(text, wanted) assert(text:find(wanted, 1, true), "missing '" .. wanted .. "' in:\n" .. text) end

assert(run(1, "pack") == "", "players cannot run it")
has(run(0), "[check-files] usage: wardlock_check_files <resource> [<resource>...]")
has(run(0, "nope"), "[check-files] nope: resource not found")
has(run(0, "empty"), "[check-files] empty: no clothing files")

local text = run(0, "pack")
has(text, "cannot list @pack/stream/locked")
has(text, "[check-files] pack: 3 ydd, 2 ytd, 1 ymt, 0 meta, 0.0 MB")
has(text, "read errors: 1")
has(text, "@pack/stream/sub/bad.ytd: denied")
has(text, "not encrypted (RSC7): 3 of 3 ydd, 0 of 2 ytd")
has(text, "changed in the second pass: 0")
has(text, "full read of 4 files: reading 0 MB/s, XXH64 10 MB/s")
has(text, "example: @pack/stream/sub/d.ymt")
has(text, "same fingerprint: 1 groups")
has(text, "@pack/stream/a.ydd, @pack/stream/copy.ydd")
has(text, "saved results-pack.txt")
assert(opened > 0 and opened == closed, "every file must be closed")
assert(waits > 0, "it must wait between files")

local lines = {}
for line in saved["results-pack.txt"]:gmatch("(.-)\n") do lines[#lines + 1] = line end
assert(#lines == 6)
assert(lines[1] == "@pack/stream/a.ydd\t20004\txxh64-3x4k:20004:"
 .. lines[1]:match("(%x+)\tRSC7$") .. "\tRSC7", lines[1])
assert(lines[3]:match("^@pack/stream/copy%.ydd\t20004\t"))
assert(lines[4] == "@pack/stream/sub/bad.ytd\t-\terror: denied\t-", lines[4])
assert(lines[6] == "@pack/stream/sub/d.ymt\t0\txxh64-3x4k:0:ef46db3751d8e999\t-", lines[6])

-- An error does not leave the command blocked.
GetResourcePath = function() error("boom 100%") end
has(run(0, "pack"), "boom 100%")
has(run(0, "pack"), "boom")
