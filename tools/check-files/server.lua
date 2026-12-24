-- luacheck: ignore 113 143
-- luacheck: globals CheckFiles
local KINDS = { ydd = true, ytd = true, ymt = true, meta = true }
local ORDER = { "ydd", "ytd", "ymt", "meta" }
local STEP = 5000000 -- 5 ms in nanoseconds: the longest time without letting the server work

local function say(message, ...) print("[check-files] " .. message:format(...)) end

-- Adds to `found` the clothing files of a folder and its subfolders.
local function list(folder, found)
  local ok, handle = pcall(io.readdir, folder)
  if not ok or not handle then
    say("cannot list %s: %s", folder, tostring(handle))
    return
  end
  for name in handle:lines() do
    local kind = CheckFiles.kind(name)
    if KINDS[kind] then
      found[#found + 1] = { path = folder .. "/" .. name, kind = kind }
    elseif kind == "" and name ~= "." and name ~= ".." then
      list(folder .. "/" .. name, found)
    end
  end
  handle:close()
end

-- Opens a file and returns the fingerprint and the size, or nil and the reason.
-- The third value is true when the file starts with RSC7.
local function read(path)
  local handle, reason = io.open(path, "rb")
  if not handle then return nil, tostring(reason), false end
  local open = handle:read(4) == "RSC7"
  local fingerprint, size = CheckFiles.fingerprint(handle)
  handle:close()
  return fingerprint, size, open
end

-- Calls work(file) for each file, and waits every STEP. Returns working and total time in ms.
local function each(files, work)
  local start, working = os.nanotime(), 0
  local since = start
  for _, file in ipairs(files) do
    work(file)
    local now = os.nanotime()
    if now - since >= STEP then
      working = working + now - since
      Wait(0)
      since = os.nanotime()
    end
  end
  local now = os.nanotime()
  return (working + now - since) / 1e6, (now - start) / 1e6
end

local function speed(bytes, time)
  if time == 0 then return 0 end
  return bytes / 1048576 / (time / 1e9)
end

-- Reads the first 20 models or textures in full. Returns how many, and the MB/s of reading and of XXH64.
local function fullRead(files)
  local count, bytes, reading, hashing = 0, 0, 0, 0
  for _, file in ipairs(files) do
    local wanted = file.fingerprint and (file.kind == "ydd" or file.kind == "ytd")
    local handle = wanted and count < 20 and io.open(file.path, "rb")
    if handle then
      local start = os.nanotime()
      local data = handle:read("a") or ""
      local middle = os.nanotime()
      CheckFiles.xxh64(data)
      hashing = hashing + os.nanotime() - middle
      reading = reading + middle - start
      handle:close()
      count, bytes = count + 1, bytes + #data
      Wait(0)
    end
  end
  return count, speed(bytes, reading), speed(bytes, hashing)
end

-- Prints a title and up to `limit` lines.
local function sayList(title, lines, limit)
  say("%s", title)
  for i = 1, math.min(limit, #lines) do say("  %s", lines[i]) end
end

local function report(name, files, time, changed)
  local count, open, examples, errors, bytes = {}, {}, {}, {}, 0
  for _, kind in ipairs(ORDER) do count[kind], open[kind], examples[kind] = 0, 0, {} end
  for _, file in ipairs(files) do
    count[file.kind] = count[file.kind] + 1
    if file.open then open[file.kind] = open[file.kind] + 1 end
    if #examples[file.kind] < 10 then table.insert(examples[file.kind], file.path) end
    if file.error then errors[#errors + 1] = file.path .. ": " .. file.error end
    bytes = bytes + (file.size or 0)
  end
  say("%s: %d ydd, %d ytd, %d ymt, %d meta, %.1f MB",
    name, count.ydd, count.ytd, count.ymt, count.meta, bytes / 1048576)
  sayList("read errors: " .. #errors, errors, 5)
  say("not encrypted (RSC7): %d of %d ydd, %d of %d ytd", open.ydd, count.ydd, open.ytd, count.ytd)
  say("fingerprints: %.1f ms working, %.1f ms in total", time.working, time.total)
  say("changed in the second pass: %d", changed)
  say("full read of %d files: reading %.0f MB/s, XXH64 %.0f MB/s", fullRead(files))
  local groups = CheckFiles.duplicates(files)
  for i, group in ipairs(groups) do groups[i] = table.concat(group, ", ") end
  sayList(("same fingerprint: %d groups"):format(#groups), groups, 5)
  for _, kind in ipairs(ORDER) do
    for _, path in ipairs(examples[kind]) do say("  example: %s", path) end
  end
end

local function save(name, files)
  local lines = {}
  for i, file in ipairs(files) do
    lines[i] = table.concat({
      file.path, file.size or "-", file.fingerprint or ("error: " .. file.error), file.open and "RSC7" or "-",
    }, "\t") .. "\n"
  end
  local target = "results-" .. name .. ".txt"
  local saved = SaveResourceFile(GetCurrentResourceName(), target, table.concat(lines), -1)
  say(saved and "saved %s" or "could not save %s", target)
end

local function check(name)
  if (GetResourcePath(name) or "") == "" then
    say("%s: resource not found", name)
    return
  end
  local files = {}
  list("@" .. name .. "/stream", files)
  if #files == 0 then
    say("%s: no clothing files", name)
    return
  end
  table.sort(files, function(a, b) return a.path < b.path end)

  local time = {}
  time.working, time.total = each(files, function(file)
    local fingerprint, result, open = read(file.path)
    file.fingerprint, file.open = fingerprint, open
    if fingerprint then file.size = result else file.error = result end
  end)
  local changed = 0
  each(files, function(file)
    if read(file.path) ~= file.fingerprint then changed = changed + 1 end
  end)
  report(name, files, time, changed)
  save(name, files)
end

local running = false
RegisterCommand("wardlock_check_files", function(source, args)
  if source ~= 0 then return end
  if #args == 0 then
    say("usage: wardlock_check_files <resource> [<resource>...]")
  elseif running then
    say("a check is already running")
  else
    running = true
    CreateThread(function()
      local ok, message = pcall(function()
        for _, name in ipairs(args) do check(name) end
      end)
      running = false
      if not ok then say("error: %s", tostring(message)) end
    end)
  end
end, true)
