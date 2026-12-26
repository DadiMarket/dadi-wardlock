-- luacheck: ignore 1
-- Runs illenium/outfits.lua inside a fake illenium-appearance, with the real converter of presets.
dofile("shared/clothing_list.lua")
dofile("shared/preset.lua")
local original = print
local F = "mp_f_freemode_01"
local clock, out, notices, handler, ready, shift, started

GetGameTimer = function() return clock end
Wait = function(time) coroutine.yield(time) end
lib = { notify = function(data) notices[#notices + 1] = data end }
AddEventHandler = function(name, fn) assert(name == "wardlock:presetsReady", name) handler = fn end

-- What crosses an export is a copy.
local function copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, item in pairs(value) do result[key] = copy(item) end
  return result
end
local folder -- the name that wardlock published, or nil if it has not started yet
GetConvar = function(name, default)
  assert(name == "wardlock_resource")
  return folder or default
end
exports = setmetatable({}, { __index = function(_, resource)
  assert(resource == (folder or "dadi-wardlock"), resource)
  return { convertPreset = function(_, preset, options)
    if not started then error("No such export convertPreset in resource dadi-wardlock") end
    local converted, problems = Wardlock.Preset.convert(copy(preset), options, {
      ready = ready,
      hasList = function(list) return list == 1 or list == 3 end,
      convert = function(list, model, _, _, number)
        if number == -1 then return { number = -1, status = "none" } end
        if number == 99 then return { number = number, status = "missing" } end
        return { number = number + shift * list + (model == F and 1000 or 0), status = "ok" }
      end,
    })
    return copy(converted), copy(problems)
  end }
end })

local function outfit(name, number, mark)
  return { name = name, wardlock = mark, grades = { 0, 1 },
    outfitData = { torso2 = { item = number, texture = 3 }, hat = { item = -1, texture = -1 } } }
end

-- Loads the script. `side` is "client" or "server".
local source
local function load(side, config)
  clock, out, notices, handler = 0, {}, {}, nil
  print = function(line) out[#out + 1] = line end
  IsDuplicityVersion = function() return side == "server" end
  source = {
    police = {
      Male = { outfit("Patrol", 10), outfit("New", 10, 3), outfit("Lost", 99), outfit("Bad mark", 10, 8) },
      Female = { outfit("Patrol", 10) },
      Other = { outfit("Unknown", 10) },
    },
    broken = "text",
  }
  Config = config or { Outfits = source, NotifyOptions = { position = "top" } }
  dofile("illenium/outfits.lua")
end

local function item(gender, i) return Config.Outfits.police[gender][i].outfitData.torso2.item end
local function check(step)
  assert(item("Male", 1) == 10 + step and item("Female", 1) == 1010 + step, "without a mark, list 1")
  assert(item("Male", 2) == 10 + step * 3, "the mark says the list")
  assert(item("Male", 3) == 99, "a garment that is not found keeps its number")
  assert(item("Male", 4) == 10, "a list that does not exist changes nothing")
  local first = Config.Outfits.police.Male[1]
  assert(first.name == "Patrol" and first.grades[2] == 1 and first.outfitData.torso2.texture == 3)
  assert(first.outfitData.hat.item == -1)
  assert(Config.Outfits.police.Other[1].outfitData.torso2.item == 10 and Config.Outfits.broken == "text")
  assert(Config.Outfits.nobody == nil)
  assert(source.police.Male[1].outfitData.torso2.item == 10, "the original is not modified")
end

-- Wardlock is ready before illenium-appearance: the numbers are there at once.
started, ready, shift = true, true, 5
load("server")
check(5)
assert(#out == 2, table.concat(out, "\n"))
assert(out[1] == "[wardlock] job outfit police / Male / Bad mark keeps its numbers: clothing list 8 does not exist",
  out[1])
assert(out[2] == "[wardlock] job outfit police / Male / Lost keeps its numbers: outfitData.torso2 99 (missing)", out[2])
-- Another list is accepted: the numbers are calculated from the original ones, not from the converted ones.
-- illenium-appearance writes in the presets it gives to the menu.
Config.Outfits.police.Male[1].gender = "Male"
shift = 7
handler()
check(7)

-- The client converts too, but does not print.
load("client")
check(7)
assert(#out == 0)

-- Until wardlock is ready, whoever reads the outfits waits and never sees an old number.
for _, case in ipairs({ "not started", "not ready" }) do
  started, ready = case ~= "not started", false
  load("client")
  local seen
  local reader = coroutine.create(function() seen = item("Male", 1) end)
  assert(coroutine.resume(reader))
  handler()
  clock = 3000
  assert(coroutine.resume(reader))
  assert(seen == nil and coroutine.status(reader) == "suspended", "it must keep waiting")
  started, ready = true, true
  handler()
  assert(coroutine.resume(reader))
  assert(seen == 17 and #notices == 0, case)
end

-- It does not wait forever: there are no outfits, and the player gets one message.
started, ready = true, false
load("client")
local finished
local reader = coroutine.create(function() finished = { Config.Outfits.police, Config.Outfits.police } end)
while coroutine.status(reader) ~= "dead" do
  assert(coroutine.resume(reader))
  clock = clock + 100
end
assert(#finished == 0 and clock >= 10000 and clock < 30000)
assert(#notices == 2 and notices[1].position == "top" and notices[1].type == "error")
-- Outside a coroutine it cannot wait, and the message is not repeated at once.
assert(Config.Outfits.police == nil and Config.Outfits.police == nil and #notices == 2)
-- The server has nobody to tell.
load("server")
assert(Config.Outfits.police == nil and #notices == 0)

-- Many problems do not fill the console.
ready = true
local many = { Outfits = { police = { Male = {} } } }
for i = 1, 25 do many.Outfits.police.Male[i] = outfit("Outfit " .. i, 99) end
load("server", many)
assert(#out == 21 and out[21] == "[wardlock] and 5 more job outfits with problems", out[#out])

-- With the outfits in the database, `Config.Outfits` is not used, so nothing is replaced.
load("server", { Outfits = many.Outfits, BossManagedOutfits = true })
assert(handler == nil and #out == 0 and Config.Outfits == many.Outfits)
-- In the wrong place, it says so.
load("server", {})
assert(#out == 1 and out[1]:find("must be after shared/config.lua", 1, true))

-- The folder of wardlock can have another name.
folder, started, ready, shift = "my-wardlock", true, true, 5
load("server")
check(5)
folder = nil

print = original
print("illenium outfits: ok")
