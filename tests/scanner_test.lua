dofile("server/fingerprint.lua")
dofile("server/scanner.lua")
local Scanner = Wardlock.Scanner

-- Names, taken from the packs of a real server.
local function name(file, ped, collection, kind, slot, index, part, texture)
  local got = assert(Scanner.parseName(file), file)
  local want = { ped = ped, collection = collection, kind = kind, slot = slot, index = index,
    part = part, texture = texture }
  for key, value in pairs(want) do assert(got[key] == value, file .. ": " .. key .. " " .. tostring(got[key])) end
  for key in pairs(got) do assert(want[key] ~= nil, file .. ": " .. key) end
end
local F, M = "mp_f_freemode_01", "mp_m_freemode_01"
name("mp_m_freemode_01_male_xmas^jbib_088_u.ydd", M, "male_xmas", "component", 11, 88, "model")
name("mp_m_freemode_01_male_xmas^uppr_014_r.ydd", M, "male_xmas", "component", 3, 14, "model")
name("mp_f_freemode_01_mp_f_2^jbib_diff_030_t_uni.ytd", F, "mp_f_2", "component", 11, 30, "texture", "t")
name("mp_f_freemode_01^teef_008_u.ydd", F, "", "component", 7, 8, "model")
name("mp_f_freemode_01^head_diff_014_a_bla.ytd", F, "", "component", 0, 14, "texture", "a")
name("mp_m_freemode_01_p_mp_m_xrm3^p_head_066.ydd", M, "mp_m_xrm3", "prop", 0, 66, "model")
name("mp_m_freemode_01_p_mp_m_xrm3^p_eyes_diff_027_g.ytd", M, "mp_m_xrm3", "prop", 1, 27, "texture", "g")
name("mp_f_freemode_01_p^p_rwrist_000.ydd", F, "", "prop", 7, 0, "model")
name("mp_f_freemode_01_X^ACCS_004_U.ydd", F, "X", "component", 8, 4, "model")
name("mp_f_freemode_01_x^jbib_1000_u.YDD", F, "x", "component", 11, 1000, "model")

for slot, short in pairs({ [0] = "head", "berd", "hair", "uppr", "lowr", "hand", "feet", "teef", "accs", "task",
  "decl", "jbib" }) do
  name(("mp_f_freemode_01_x^%s_001_u.ydd"):format(short), F, "x", "component", slot, 1, "model")
end
for slot, short in pairs({ [0] = "head", "eyes", "ears", "mouth", "lhand", "rhand", "lwrist", "rwrist", "hip",
  "lfoot", "rfoot" }) do
  name(("mp_f_freemode_01_p_x^p_%s_001.ydd"):format(short), F, "x", "prop", slot, 1, "model")
end

for _, file in ipairs({
  "", "adder.ytd", "s_m_y_cop_01^jbib_000_u.ydd", "mp_f_freemode_01.ydd",
  "mp_f_freemode_01_x^nose_000_u.ydd", "mp_f_freemode_01_x^jbib_u.ydd", "mp_f_freemode_01_x^jbib_000.ydd",
  "mp_f_freemode_01_x^jbib_000_u.ytd", "mp_f_freemode_01_x^jbib_diff_000_a_uni.ydd",
  "mp_f_freemode_01_x^jbib_diff_000_uni.ytd", "mp_f_freemode_01_x^p_head_000.ydd",
  "mp_f_freemode_01_p_x^p_head_000_u.ydd", "mp_f_freemode_01x^jbib_000_u.ydd", "mp_f_freemode_01_^jbib_000_u.ydd",
  "mp_f_freemode_01_x^jbib_000_u.ydd.bak",
}) do
  assert(Scanner.parseName(file) == nil, file)
end

-- A disk in memory. A folder is a table; a string is the content of a file; false cannot be opened.
-- Listing a folder costs `cost` nanoseconds per name, and so does each block read.
local function disk(tree, cost)
  local self = { clock = 0, reads = 0, opened = 0, closed = 0, waits = 0, longest = 0, since = 0 }
  local function spend()
    self.clock = self.clock + (cost or 0)
  end
  local function find(path)
    local node = tree
    for part in path:sub(2):gmatch("[^/]+") do node = type(node) == "table" and node[part] or nil end
    return node
  end
  self.deps = {
    now = function() return self.clock end,
    wait = function()
      self.waits = self.waits + 1
      self.longest = math.max(self.longest, self.clock - self.since)
      self.clock = self.clock + 1000000000
      self.since = self.clock
    end,
    readdir = function(path)
      local node = find(path)
      if node == "raises" then error("not allowed") end
      if type(node) ~= "table" then return nil, "no such folder" end
      local names = { ".", ".." }
      for key in pairs(node) do names[#names + 1] = key end
      local i = 0
      return {
        lines = function()
          return function()
            i = i + 1
            spend()
            if names[i] == "breaks.ydd" then error("listing failed") end
            return names[i]
          end
        end,
        close = function() end,
      }
    end,
    open = function(path, mode)
      assert(mode == "rb")
      local data = find(path)
      if type(data) ~= "string" then return nil, "permission denied" end
      if data == "raises" then error("not allowed") end
      self.opened = self.opened + 1
      local at = 0
      return {
        seek = function(_, whence, offset)
          at = whence == "end" and #data or offset
          return at
        end,
        read = function(_, length)
          self.reads = self.reads + 1
          spend()
          if data == "unreadable" then return nil end
          return data:sub(at + 1, at + length)
        end,
        close = function() self.closed = self.closed + 1 end,
      }
    end,
  }
  return self
end

local function known(result)
  local list = {}
  for _, file in ipairs(result.files) do list[file.path] = file.fingerprint end
  return list
end
local function same(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  for key, value in pairs(a) do if not same(value, b[key]) then return false end end
  for key in pairs(b) do if a[key] == nil then return false end end
  return true
end

local X = "mp_f_freemode_01_x"
local tree = {
  pack = { stream = {
    [X] = {
      -- Index 1 does not exist.
      [X .. "^jbib_002_u.ydd"] = ("m"):rep(20000),
      [X .. "^jbib_000_u.ydd"] = "model",
      [X .. "^jbib_diff_000_a_uni.ytd"] = "texture",
    },
    ["v1.2"] = { ["deep"] = { ["mp_m_freemode_01_p_y^p_head_005.ydd"] = "hat" } },
    -- A folder can look like a file, and a file that is not a folder is not an error.
    ["fivem-tools.com"] = { [X .. "^lowr_000_u.ydd"] = "legs" },
    ["readme.txt"] = "text",
    ["adder.ytd"] = "a car",
  } },
  bad = { stream = {
    [X .. "^feet_000_u.ydd"] = false,
    [X .. "^feet_001_u.ydd"] = "unreadable",
    [X .. "^feet_002_u.ydd"] = "raises",
    [X .. "^feet_003_u.ydd"] = "good",
    closed = "raises",
  } },
}

local d = disk(tree)
local first = Scanner.scan(d.deps, { "pack", "bad", "missing" })
local paths = {}
for i, file in ipairs(first.files) do paths[i] = file.path end
assert(same(paths, {
  "@bad/stream/" .. X .. "^feet_003_u.ydd",
  "@pack/stream/fivem-tools.com/" .. X .. "^lowr_000_u.ydd",
  "@pack/stream/" .. X .. "/" .. X .. "^jbib_000_u.ydd",
  "@pack/stream/" .. X .. "/" .. X .. "^jbib_002_u.ydd",
  "@pack/stream/" .. X .. "/" .. X .. "^jbib_diff_000_a_uni.ytd",
  "@pack/stream/v1.2/deep/mp_m_freemode_01_p_y^p_head_005.ydd",
}), table.concat(paths, "\n"))
assert(same(first.files[4], {
  path = paths[4], resource = "pack", ped = F, collection = "x", kind = "component", slot = 11, index = 2,
  part = "model", size = 20000, fingerprint = "xxh64-3x4k:20000:" .. Wardlock.Fingerprint.xxh64(("m"):rep(12288)),
}))
assert(first.files[1].resource == "bad")
assert(first.unknown.count == 1 and same(first.unknown.examples, { "@pack/stream/adder.ytd" }))
assert(first.reused == 0)
local failed = {}
for i, err in ipairs(first.errors) do
  failed[i] = err.path
  assert(type(err.reason) == "string" and err.reason ~= "")
end
assert(same(failed, {
  "@bad/stream/closed",
  "@bad/stream/" .. X .. "^feet_000_u.ydd",
  "@bad/stream/" .. X .. "^feet_001_u.ydd",
  "@bad/stream/" .. X .. "^feet_002_u.ydd",
  "@missing/stream",
}), table.concat(failed, "\n"))
assert(d.opened == d.closed, "a file was left open")

-- The same files give the same result, also with the resources in another order.
assert(same(Scanner.scan(disk(tree).deps, { "missing", "bad", "pack" }), first))

-- Files with the same path and size are not read again.
d = disk(tree)
d.deps.known = known(first)
local second = Scanner.scan(d.deps, { "pack", "bad", "missing" })
assert(second.reused == 6 and d.reads == 1, d.reads) -- the unreadable file is tried again
assert(same(second.files, first.files) and same(second.errors, first.errors))

-- Another size, another method, or something that is not a fingerprint: read again.
for _, old in ipairs({ "xxh64-3x4k:4:0000000000000000", "xxh32-3x4k:5:0000000000000000",
  "xxh64-3x4k:5:", "xxh64-3x4k:5:000000000000000G", 7 }) do
  d = disk(tree)
  d.deps.known = known(first)
  d.deps.known[paths[3]] = old
  local again = Scanner.scan(d.deps, { "pack" })
  assert(again.reused == 4 and d.reads == 1, tostring(old))
  assert(again.files[2].fingerprint == first.files[3].fingerprint)
end

-- An error in the middle of a listing keeps the names already read.
d = disk({ pack = { stream = { ["breaks.ydd"] = "x" } } })
local broken = Scanner.scan(d.deps, { "pack" })
assert(#broken.files == 0 and #broken.errors == 1 and broken.errors[1].path == "@pack/stream")

local empty = Scanner.scan(disk({}).deps, {})
assert(#empty.files == 0 and #empty.errors == 0 and empty.unknown.count == 0)

-- It waits every 5 ms of work, also while it lists folders. One step costs 1 ms here.
local many = {}
for i = 1, 400 do many[("%s^jbib_%03d_u.ydd"):format(X, i)] = "model" end
for i = 1, 20 do many[("car%02d.ytd"):format(i)] = "car" end
d = disk({ pack = { stream = many } }, 1000000)
local result = Scanner.scan(d.deps, { "pack" })
assert(#result.files == 400 and result.unknown.count == 20 and #result.unknown.examples == 5)
for i, file in ipairs(result.files) do assert(file.index == i, "order") end
assert(d.longest == 5000000, d.longest)
assert(d.waits >= 822 // 5, d.waits)

-- In the game, waiting leaves the coroutine. It must work from every place that waits.
d = disk({ pack = { stream = many } }, 1000000)
d.deps.wait = coroutine.yield
local thread, resumes = coroutine.create(Scanner.scan), 0
local alive, value
repeat
  alive, value = coroutine.resume(thread, d.deps, { "pack" })
  assert(alive, value)
  resumes = resumes + 1
until coroutine.status(thread) == "dead"
assert(resumes > 100 and same(value, result))

-- Sorting and reused files also let the server work: here only looking at the clock costs time.
d = disk({ pack = { stream = many } })
d.deps.known = known(result)
d.deps.now = function()
  d.clock = d.clock + 1000000
  return d.clock
end
local readdir, open, listed, sorted = d.deps.readdir, d.deps.open, nil, nil
d.deps.readdir = function(path)
  local handle = readdir(path)
  handle.close = function() listed = d.waits end
  return handle
end
d.deps.open = function(...)
  sorted = sorted or d.waits
  return open(...)
end
assert(Scanner.scan(d.deps, { "pack" }).reused == 400)
assert(sorted - listed > 5, "no waits while sorting")
assert(d.waits > 100 and d.longest <= 6000000, d.longest)

-- The cache. Any encoder works; this one is enough for a flat table of strings.
local function encode(item)
  local lines = {}
  for key, text in pairs(item) do lines[#lines + 1] = ("[%q]=%q"):format(key, text) end
  return "{" .. table.concat(lines, ",") .. "}"
end
local function decode(text) return assert(load("return " .. text, "cache", "t", {}))() end
local stored = {}
local function write(file, text)
  stored[file] = text
  return true
end
local function read(file) return stored[file] end
assert(same(Scanner.load(read, decode), {}), "missing")
assert(Scanner.save(write, encode, first.files))
assert(stored["fingerprints.json"])
assert(same(Scanner.load(read, decode), known(first)))
for _, text in ipairs({ "", "{ broken", "7", "nil" }) do
  assert(same(Scanner.load(function() return text end, decode), {}), text)
end
assert(same(Scanner.load(function() error("no") end, decode), {}))
local ok, why = Scanner.save(function() return false end, encode, first.files)
assert(ok == nil and type(why) == "string")
ok, why = Scanner.save(write, function() error("cannot encode") end, first.files)
assert(ok == nil and why:find("cannot encode", 1, true))

-- Files that are not clothing are tried as folders. That also lets the server work.
local others = {}
for i = 1, 400 do others[("car%03d.yft"):format(i)] = "car" end
d = disk({ pack = { stream = others } })
local tryFolder = d.deps.readdir
d.deps.readdir = function(path)
  d.clock = d.clock + 1000000
  return tryFolder(path)
end
assert(#Scanner.scan(d.deps, { "pack" }).files == 0)
assert(d.waits >= 401 // 5 and d.longest == 5000000, d.longest)
