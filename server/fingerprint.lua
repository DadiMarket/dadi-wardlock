-- Recognizes a file by its size and three blocks of 4 KB, hashed with XXH64. See docs/fingerprints.md.
Wardlock = Wardlock or {}

local Fingerprint = {}
Wardlock.Fingerprint = Fingerprint

-- It goes first in each fingerprint, so two methods are never mixed.
Fingerprint.METHOD = "xxh64-3x4k"

local unpack = string.unpack
local P1, P2, P3 = 0x9E3779B185EBCA87, 0xC2B2AE3D27D4EB4F, 0x165667B19E3779F9
local P4, P5 = 0x85EBCA77C2B2AE63, 0x27D4EB2F165667C5

local function round(acc, input)
  acc = acc + input * P2
  return ((acc << 31) | (acc >> 33)) * P1
end

-- XXH64 with seed 0, returns 16 lowercase hex characters.
function Fingerprint.xxh64(data)
  local n, i, h = #data, 1, P5
  if n >= 32 then
    local a, b, c, d = P1 + P2, P2, 0, -P1
    while i + 31 <= n do
      local w, x, y, z = unpack("<i8i8i8i8", data, i)
      a, b, c, d = round(a, w), round(b, x), round(c, y), round(d, z)
      i = i + 32
    end
    h = ((a << 1) | (a >> 63)) + ((b << 7) | (b >> 57)) + ((c << 12) | (c >> 52)) + ((d << 18) | (d >> 46))
    for _, v in ipairs({ a, b, c, d }) do h = (h ~ round(0, v)) * P1 + P4 end
  end
  h = h + n
  while i + 7 <= n do
    h = h ~ round(0, (unpack("<i8", data, i)))
    h = ((h << 27) | (h >> 37)) * P1 + P4
    i = i + 8
  end
  if i + 3 <= n then
    h = h ~ ((unpack("<I4", data, i)) * P1)
    h = ((h << 23) | (h >> 41)) * P2 + P3
    i = i + 4
  end
  while i <= n do
    h = h ~ (data:byte(i) * P5)
    h = ((h << 11) | (h >> 53)) * P1
    i = i + 1
  end
  h = (h ~ (h >> 33)) * P2
  h = (h ~ (h >> 29)) * P3
  return ("%016x"):format(h ~ (h >> 32))
end

local BLOCK = 4096

local function readAt(file, offset, length)
  if not file:seek("set", offset) then return nil, "cannot seek to " .. offset end
  local data = file:read(length)
  if not data or #data < length then return nil, "cannot read " .. length .. " bytes at " .. offset end
  return data
end

-- Returns the fingerprint and the size, or nil and the reason. See "File fingerprints" in docs/fingerprints.md.
function Fingerprint.ofFile(file)
  local size = file:seek("end")
  if not size then return nil, "cannot get the size" end
  local data = ""
  if size > 0 and size < BLOCK then
    local reason
    data, reason = readAt(file, 0, size)
    if not data then return nil, reason end
  elseif size >= BLOCK then
    local blocks = {}
    for i, offset in ipairs({ 0, (size - BLOCK) // 2, size - BLOCK }) do
      local block, reason = readAt(file, offset, BLOCK)
      if not block then return nil, reason end
      blocks[i] = block
    end
    data = table.concat(blocks)
  end
  return ("%s:%d:%s"):format(Fingerprint.METHOD, size, Fingerprint.xxh64(data)), size
end
