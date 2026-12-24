dofile("server/fingerprint.lua")
local Fingerprint = Wardlock.Fingerprint

-- Official test values of XXH64 with seed 0.
assert(Fingerprint.xxh64("") == "ef46db3751d8e999")
assert(Fingerprint.xxh64("a") == "d24ec4f1a98c6e5b")
assert(Fingerprint.xxh64("abc") == "44bc2cf5ad770999")
assert(Fingerprint.xxh64("Nobody inspects the spammish repetition") == "fbcea83c8a378bf1")

local function open(data)
  local file = assert(io.tmpfile())
  file:write(data)
  file:seek("set", 0)
  return file
end
local function fp(data) return Fingerprint.ofFile(open(data)) end

local print0, size0 = fp("")
assert(print0 == "xxh64-3x4k:0:ef46db3751d8e999" and size0 == 0)
assert(fp("abc") == "xxh64-3x4k:3:44bc2cf5ad770999")

local block = ("x"):rep(4096)
assert(fp(block:sub(2)) == "xxh64-3x4k:4095:" .. Fingerprint.xxh64(block:sub(2)))
assert(fp(block) == "xxh64-3x4k:4096:" .. Fingerprint.xxh64(block:rep(3)))
-- The blocks overlap, and still cover the whole file.
local small = ("abcdefg"):rep(1000)
local parts = small:sub(1, 4096) .. small:sub(1453, 5548) .. small:sub(2905)
assert(fp(small) == "xxh64-3x4k:7000:" .. Fingerprint.xxh64(parts))
local limit = ("x"):rep(12288)
assert(fp(limit) == "xxh64-3x4k:12288:" .. Fingerprint.xxh64(limit))

local a, m, z = ("a"):rep(4096), ("m"):rep(4096), ("z"):rep(4096)
local gap = ("-"):rep(5000)
local big = a .. gap .. m .. gap .. z
local got, size = fp(big)
assert(size == #big and got == ("xxh64-3x4k:%d:%s"):format(#big, Fingerprint.xxh64(a .. m .. z)), got)
assert(fp("b" .. big:sub(2)) ~= got, "start")
assert(fp(big:sub(1, -2) .. "b") ~= got, "end")
assert(fp(big:sub(1, 9200) .. "b" .. big:sub(9202)) ~= got, "middle")

local bad, reason = Fingerprint.ofFile({ seek = function() return nil, "denied" end, read = function() end })
assert(bad == nil and type(reason) == "string")
bad, reason = Fingerprint.ofFile({ seek = function() return 20000 end, read = function() return "short" end })
assert(bad == nil and type(reason) == "string")
bad, reason = Fingerprint.ofFile({ seek = function() return 100 end, read = function() return nil end })
assert(bad == nil and type(reason) == "string")

-- A file of more than 12 KB is never read in full.
local bytes = 0
local real = open(("y"):rep(500000))
assert(Fingerprint.ofFile({
  seek = function(_, ...) return real:seek(...) end,
  read = function(_, length)
    bytes = bytes + length
    return real:read(length)
  end,
}))
assert(bytes == 12288)
