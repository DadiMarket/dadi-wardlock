dofile("shared/clothing_list.lua")
dofile("server/clothing_list.lua")
dofile("server/list_requests.lua")
local sample = dofile("tests/sample_list.lua")

local function other(name)
  local list = sample()
  list.peds.mp_m_freemode_01.collections[2] = name or "other_pack"
  return list
end
local function same(got, want) assert(got == want, ("got %s, want %s"):format(tostring(got), tostring(want))) end

local function new(previous)
  local t = { asked = {}, accepted = {}, admins = {}, ids = {}, clock = 0 }
  t.requests = Wardlock.ListRequests.new({
    ask = function(player, token) t.asked[#t.asked + 1] = { player = player, token = token } end,
    isAdmin = function(player) return t.admins[player] == true end,
    identity = function(player)
      if t.ids[player] == false then return nil end
      return t.ids[player] or ("license:" .. player)
    end,
    now = function() return t.clock end,
    previous = function() return previous end,
    accept = function(_, text, changed) t.accepted[#t.accepted + 1] = { text = text, changed = changed } end,
    log = function() end,
  })
  function t.answer(list)
    local last = t.asked[#t.asked]
    t.requests:received(last.player, last.token, list)
  end
  return t
end
local known = Wardlock.ClothingList.encode(Wardlock.ClothingList.check(sample()))

-- Without changes, the first client is enough.
local t = new(known)
t.requests:ready(1)
t.requests:ready(2)
same(#t.asked, 1)
t.answer(sample())
same(#t.accepted, 1)
same(t.accepted[1].changed, false)
t.requests:ready(3)
same(#t.asked, 1)

-- With changes, a second client has to send the same list.
t = new(known)
t.requests:ready(1)
t.answer(other())
same(#t.accepted, 0)
t.requests:ready(1) -- the same client is not asked again
same(#t.asked, 1)
t.requests:ready(2)
t.answer(other())
same(#t.accepted, 1)
same(t.accepted[1].changed, true)

-- The first list ever is also confirmed.
t = new(nil)
t.requests:ready(1)
t.answer(sample())
same(#t.accepted, 0)

-- The same person with another player number does not confirm its own list.
t = new(known)
t.ids[1], t.ids[2] = "license:x", "license:x"
t.requests:ready(1)
t.answer(other())
t.requests:ready(2)
same(#t.asked, 1)

-- An administrator is enough.
t = new(known)
t.admins[1] = true
t.requests:ready(1)
t.answer(other())
same(#t.accepted, 1)

-- A false list does not stop the good one: two clients agree later.
t = new(known)
for player, name in ipairs({ "false_pack", "good", "good" }) do
  t.requests:ready(player)
  t.answer(other(name))
end
same(#t.accepted, 1)
assert(t.accepted[1].text:find("good", 1, true))

-- Lists that were not asked for are ignored: another player, an old token, or nobody waiting.
t = new(known)
t.requests:received(1, 1, sample())
t.requests:ready(1)
t.requests:received(2, 1, sample())
t.requests:received(1, 99, sample())
t.requests:received(1, nil, sample())
t.requests:failed(2, 1)
same(#t.accepted, 0)
t.requests:ready(2)
same(#t.asked, 1)
t.answer(sample())
same(#t.accepted, 1)
t.answer(other()) -- already answered
same(#t.accepted, 1)

-- A wrong list, a client that fails, one that leaves and one that never answers: the next one is asked.
t = new(known)
for player = 1, 5 do t.requests:ready(player) end
t.requests:ready(5) -- it is already in the queue
t.answer({})
same(t.asked[2].player, 2)
t.requests:failed(2, 2)
same(t.asked[3].player, 3)
t.requests:dropped(4)
t.requests:dropped(3)
same(t.asked[4].player, 5)
t.clock = 180
t.requests:tick()
t.requests:ready(6)
same(#t.asked, 4)
t.clock = 181
t.requests:tick()
same(t.asked[5].player, 2) -- the one that failed is tried again
t.requests:dropped(2)
same(t.asked[6].player, 6)
same(#t.accepted, 0)

-- A client without a license is not asked.
t = new(known)
t.ids[1] = false
t.requests:ready(1)
t.requests:ready(2)
same(t.asked[1].player, 2)

-- An administrator can start again, and the answer to the old request is ignored.
t = new(known)
t.requests:ready(1)
t.requests:restart({ 1, 2 })
same(#t.asked, 2)
t.requests:received(1, 1, sample())
same(#t.accepted, 0)
t.answer(sample())
same(#t.accepted, 1)
t.requests:restart({ 1 })
t.answer(sample())
same(#t.accepted, 2)

-- A new start only asks players whose client is running. The others enter the queue when they are ready.
t = new(known)
same(t.requests:restart({ 1, 2 }), 0)
same(#t.asked, 0)
t.requests:ready(2)
same(t.asked[1].player, 2)
t.answer(sample())
same(t.requests:restart({ 1, 2 }), 1)
same(t.asked[2].player, 2)
t.requests:ready(1)
t.requests:failed(2, 2)
same(t.asked[3].player, 1)
t.requests:dropped(2) -- it is not running any more
same(t.requests:restart({ 2, 1 }), 1)
same(t.asked[4].player, 1)

-- A failure or no answer is tried up to three times for each person, after the players who are waiting.
t = new(known)
t.requests:ready(1)
t.requests:ready(2)
t.requests:failed(1, 1)
same(t.asked[2].player, 2)
t.clock = 181
t.requests:tick()
same(t.asked[3].player, 1)
t.requests:dropped(1) -- leaving does not count, and coming back does not start the count again
same(t.asked[4].player, 2)
t.requests:failed(2, 4)
same(t.asked[5].player, 2)
t.requests:failed(2, 5)
same(#t.asked, 5)
t.ids[7] = "license:2"
t.requests:ready(7)
same(#t.asked, 5)
t.requests:ready(1)
t.answer(sample())
same(#t.accepted, 1)

-- The permission of an administrator can arrive after the list.
t = new(known)
t.requests:ready(1)
t.answer(other())
t.requests:tick()
same(#t.accepted, 0)
t.admins[1] = true
t.requests:ready(2)
t.requests:tick()
same(#t.accepted, 1)
assert(t.accepted[1].text:find("other_pack", 1, true) and t.accepted[1].changed)
t.answer(sample()) -- the request to the other player is over
same(#t.accepted, 1)

-- But not when that player has left: the number can be of another person.
t = new(known)
t.requests:ready(1)
t.answer(other())
t.requests:dropped(1)
t.admins[1] = true
t.requests:tick()
same(#t.accepted, 0)

-- FiveM turns a function into a table that raises an error when it is read. It is a wrong list.
local fake = setmetatable({}, { __index = function() error("cannot index a funcref") end })
for _, edit in ipairs({
  function() return fake end,
  function(l) l.peds.mp_m_freemode_01 = fake end,
  function(l) l.peds.mp_m_freemode_01.component[1] = fake end,
}) do
  t = new(known)
  t.requests:ready(1)
  t.requests:ready(2)
  local list = sample()
  t.answer(edit(list) or list)
  same(t.asked[2].player, 2)
  t.requests:ready(1) -- it is not tried again
  t.answer(sample())
  same(#t.accepted, 1)
end
