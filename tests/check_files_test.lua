-- luacheck: globals CheckFiles
dofile("tools/check-files/logic.lua")

-- Official test values of XXH64 with seed 0.
assert(CheckFiles.xxh64("") == "ef46db3751d8e999")
assert(CheckFiles.xxh64("a") == "d24ec4f1a98c6e5b")
assert(CheckFiles.xxh64("abc") == "44bc2cf5ad770999")

local function open(data)
  local file = assert(io.tmpfile())
  file:write(data)
  file:seek("set", 0)
  return file
end
local function fp(data) return CheckFiles.fingerprint(open(data)) end

local print0, size0 = fp("")
assert(print0 == "xxh64-3x4k:0:ef46db3751d8e999" and size0 == 0)
assert(fp("abc") == "xxh64-3x4k:3:44bc2cf5ad770999")

local block = ("x"):rep(4096)
assert(fp(block:sub(2)) == "xxh64-3x4k:4095:" .. CheckFiles.xxh64(block:sub(2)))
assert(fp(block) == "xxh64-3x4k:4096:" .. CheckFiles.xxh64(block:rep(3)))
-- The blocks overlap, and still cover the whole file.
local small = ("abcdefg"):rep(1000)
local parts = small:sub(1, 4096) .. small:sub(1453, 5548) .. small:sub(2905)
assert(fp(small) == "xxh64-3x4k:7000:" .. CheckFiles.xxh64(parts))
local limit = ("x"):rep(12288)
assert(fp(limit) == "xxh64-3x4k:12288:" .. CheckFiles.xxh64(limit))

local a, m, z = ("a"):rep(4096), ("m"):rep(4096), ("z"):rep(4096)
local gap = ("-"):rep(5000)
local big = a .. gap .. m .. gap .. z
local got, size = fp(big)
assert(size == #big and got == ("xxh64-3x4k:%d:%s"):format(#big, CheckFiles.xxh64(a .. m .. z)), got)
assert(fp("b" .. big:sub(2)) ~= got, "start")
assert(fp(big:sub(1, -2) .. "b") ~= got, "end")
assert(fp(big:sub(1, 9200) .. "b" .. big:sub(9202)) ~= got, "middle")

local bad, reason = CheckFiles.fingerprint({ seek = function() return nil, "denied" end, read = function() end })
assert(bad == nil and type(reason) == "string")
bad, reason = CheckFiles.fingerprint({ seek = function() return 20000 end, read = function() return "short" end })
assert(bad == nil and type(reason) == "string")
bad, reason = CheckFiles.fingerprint({ seek = function() return 100 end, read = function() return nil end })
assert(bad == nil and type(reason) == "string")

assert(CheckFiles.kind("jbib_000_u.YDD") == "ydd")
assert(CheckFiles.kind("a.b.ytd") == "ytd")
assert(CheckFiles.kind("folder") == "")

local groups = CheckFiles.duplicates({
  { path = "1", fingerprint = "A" }, { path = "2", fingerprint = "B" }, { path = "3" },
  { path = "4", fingerprint = "B" }, { path = "5", fingerprint = "A" }, { path = "6" },
  { path = "7", fingerprint = "C" }, { path = "8", fingerprint = "A" },
})
assert(#groups == 2)
assert(table.concat(groups[1], ",") == "1,5,8" and table.concat(groups[2], ",") == "2,4")
assert(#CheckFiles.duplicates({}) == 0)
