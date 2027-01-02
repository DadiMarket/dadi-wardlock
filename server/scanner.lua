-- Lists the models and textures of the clothing packs and calculates their fingerprints.
-- It uses no natives: files, clock and waiting come from outside, so the tests run with plain Lua.
Wardlock = Wardlock or {}

local Scanner = {}
Wardlock.Scanner = Scanner

local STEP = 5000000 -- 5 ms in nanoseconds: the longest time without letting the server work
local EXAMPLES = 5
-- The results, in the folder of wardlock. It is a cache: without it, the next scan reads everything again.
local CACHE = "fingerprints.json"

-- The slot numbers that the natives use.
local COMPONENTS = {
  head = 0, berd = 1, hair = 2, uppr = 3, lowr = 4, hand = 5,
  feet = 6, teef = 7, accs = 8, task = 9, decl = 10, jbib = 11,
}
local PROPS = {
  p_head = 0, p_eyes = 1, p_ears = 2, p_mouth = 3, p_lhand = 4, p_rhand = 5,
  p_lwrist = 6, p_rwrist = 7, p_hip = 8, p_lfoot = 9, p_rfoot = 10,
}

local function extension(name)
  return (name:match("%.(%a%w*)$") or ""):lower()
end

-- Returns what the name of a model or texture says, or nil if it does not follow the pattern:
--   <ped>[_<collection>]^<slot>_<index>_<u|r>.ydd
--   <ped>[_<collection>]^<slot>_diff_<index>_<texture>_<suffix>.ytd
--   <ped>_p[_<collection>]^p_<slot>_<index>.ydd
--   <ped>_p[_<collection>]^p_<slot>_diff_<index>_<texture>.ytd
-- The index is the one written in the name. Whether the natives use the same number is a separate question.
function Scanner.parseName(filename)
  local ped, rest, garment = filename:match("^(mp_[mf]_freemode_01)([^%^]*)%^([^%.]+)%.%a+$")
  if not ped then return nil end
  garment = garment:lower()
  local prop = garment:sub(1, 2) == "p_"
  if prop then
    if rest:sub(1, 2) ~= "_p" then return nil end
    rest = rest:sub(3)
  end
  local collection = rest == "" and "" or rest:match("^_(.+)$")

  local kind = extension(filename)
  local short, index, texture
  if kind == "ydd" then
    short, index = garment:match(prop and "^(p_%l+)_(%d+)$" or "^(%l+)_(%d+)_[ur]$")
  elseif kind == "ytd" then
    short, index, texture = garment:match(prop and "^(p_%l+)_diff_(%d+)_(%l)$" or "^(%l+)_diff_(%d+)_(%l)_%l+$")
  end
  local slot = short and (prop and PROPS or COMPONENTS)[short]
  if not collection or not slot then return nil end
  return {
    ped = ped, collection = collection, kind = prop and "prop" or "component", slot = slot,
    index = tonumber(index), part = texture and "texture" or "model", texture = texture,
  }
end

-- Returns a function that lets the server work if the last wait was STEP ago.
local function pauser(deps)
  local since = deps.now()
  return function()
    if deps.now() - since >= STEP then
      deps.wait()
      since = deps.now()
    end
  end
end

-- Sorts by path. table.sort cannot wait in the middle, and a server can have 30,000 files.
local function sortByPath(list, pause)
  local width, count = 1, #list
  while width < count do
    local sorted = {}
    for start = 1, count, 2 * width do
      local a, b = start, start + width
      local endA, endB = math.min(b, count + 1), math.min(b + width, count + 1)
      for i = start, endB - 1 do
        if a < endA and (b >= endB or list[a].path <= list[b].path) then
          sorted[i], a = list[a], a + 1
        else
          sorted[i], b = list[b], b + 1
        end
        if i % 64 == 0 then pause() end
      end
    end
    list, width = sorted, 2 * width
  end
  return list
end

-- Adds to `found` the models and textures of a folder and its subfolders. With `maybe`, the path can also be a file.
local function list(deps, resource, folder, found, errors, pause, maybe)
  local ok, handle, reason = pcall(deps.readdir, folder)
  if not ok or not handle then
    if maybe then return end
    errors[#errors + 1] = { path = folder, reason = tostring(ok and reason or handle or "cannot list the folder") }
    return
  end
  local folders = {}
  ok, reason = pcall(function()
    for name in handle:lines() do
      local kind = extension(name)
      if kind == "ydd" or kind == "ytd" then
        found[#found + 1] = { path = folder .. "/" .. name, name = name, resource = resource }
      elseif name ~= "." and name ~= ".." then
        -- A folder can have a dot in its name, like `pack.final`.
        folders[#folders + 1] = { path = folder .. "/" .. name, maybe = kind ~= "" }
      end
      pause()
    end
  end)
  handle:close()
  if not ok then errors[#errors + 1] = { path = folder, reason = tostring(reason) } end
  for _, item in ipairs(folders) do
    list(deps, resource, item.path, found, errors, pause, item.maybe)
    pause()
  end
end

-- Returns the fingerprint, the size and if it was reused, or nil and the reason.
local function read(deps, path, old)
  local opened, handle, reason = pcall(deps.open, path, "rb")
  if not opened or not handle then return nil, tostring(opened and reason or handle or "cannot open the file") end
  local ok, fingerprint, size, reused = pcall(function()
    local length = handle:seek("end")
    -- The fingerprint starts with the method and the size.
    local start = ("%s:%s:"):format(Wardlock.Fingerprint.METHOD, length)
    if length and type(old) == "string" and old:sub(1, #start) == start
      and old:find("^%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x$", #start + 1) then
      return old, length, true
    end
    return Wardlock.Fingerprint.ofFile(handle)
  end)
  handle:close()
  if not ok then return nil, tostring(fingerprint) end
  return fingerprint, size, reused
end

-- Scans the `stream` folder of each resource. It must run in a thread, because it waits.
-- deps: readdir(path) and open(path, mode), like the ones in `io`; now(), in nanoseconds; wait();
--   known, optional: the result of Scanner.load.
-- Returns files and errors, sorted by path; unknown, the models and textures whose name is not the one of a
-- garment, which are not read; and reused, how many files kept their fingerprint.
function Scanner.scan(deps, resources)
  local pause, known = pauser(deps), deps.known or {}
  local found, errors, files = {}, {}, {}
  local unknown, reused = { count = 0, examples = {} }, 0
  for _, resource in ipairs(resources) do
    list(deps, resource, "@" .. resource .. "/stream", found, errors, pause)
  end

  for _, item in ipairs(sortByPath(found, pause)) do
    local file = Scanner.parseName(item.name)
    if not file then
      unknown.count = unknown.count + 1
      if unknown.count <= EXAMPLES then unknown.examples[unknown.count] = item.path end
    else
      local fingerprint, size, old = read(deps, item.path, known[item.path])
      if fingerprint then
        file.path, file.resource, file.size, file.fingerprint = item.path, item.resource, size, fingerprint
        files[#files + 1] = file
        if old then reused = reused + 1 end
      else
        errors[#errors + 1] = { path = item.path, reason = size, file = file }
      end
    end
    pause()
  end
  return { files = files, errors = sortByPath(errors, pause), unknown = unknown, reused = reused }
end

-- Returns the stored fingerprints by path. A missing or broken cache is an empty one.
-- read(name) returns the text of a file, or nil; decode(text) returns a table.
function Scanner.load(readFile, decode)
  local ok, stored = pcall(function() return decode(readFile(CACHE)) end)
  return ok and type(stored) == "table" and stored or {}
end

-- Stores the fingerprints of scan().files. Returns true, or nil and the reason.
-- write(name, text) returns false or nil if it fails; encode(table) returns the text.
function Scanner.save(writeFile, encode, files)
  local stored = {}
  for _, file in ipairs(files) do stored[file.path] = file.fingerprint end
  local ok, written = pcall(function() return writeFile(CACHE, encode(stored)) end)
  if ok and written then return true end
  return nil, ok and "cannot write " .. CACHE or tostring(written)
end
