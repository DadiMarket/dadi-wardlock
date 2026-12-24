-- Decides which client is asked for the clothing list, and when a list can be used. See "Clothing list" in
-- docs/clothing-list.md. No natives: the caller gives the functions in `deps`.
local List = Wardlock.ClothingList
local Requests = {}
Requests.__index = Requests
Wardlock.ListRequests = Requests

local LIMIT = 180 -- seconds that a client has to answer
local MAX_CANDIDATES = 20
local MAX_TRIES = 3 -- for a person whose client fails or does not answer

-- deps: ask(player, token), isAdmin(player), identity(player) returns text or nil, now() in seconds,
-- previous() returns the text of the last list or nil, accept(list, text, changed), log(message).
function Requests.new(deps)
  -- running: players whose client is ready. tries: by identity, MAX_TRIES when it is not asked again.
  return setmetatable({ deps = deps, running = {}, queue = {}, tries = {}, candidates = {}, token = 0 }, Requests)
end

function Requests:next()
  while not self.waiting and not self.done and #self.queue > 0 do
    local player = table.remove(self.queue, 1)
    local identity = self.deps.identity(player)
    if identity and (self.tries[identity] or 0) < MAX_TRIES then
      self.token = self.token + 1
      self.waiting = { player = player, identity = identity, token = self.token, limit = self.deps.now() + LIMIT }
      self.deps.ask(player, self.token)
    end
  end
end

-- A client says that it can be asked. It only enters the queue once.
function Requests:ready(player)
  self.running[player] = true
  if self.done or (self.waiting and self.waiting.player == player) then return end
  for _, other in ipairs(self.queue) do
    if other == player then return end
  end
  self.queue[#self.queue + 1] = player
  self:next()
end

local function finish(self, reason, retry)
  local player, identity = self.waiting.player, self.waiting.identity
  self.deps.log(("the list of player %s was not used: %s"):format(player, reason))
  self.tries[identity] = retry and (self.tries[identity] or 0) + 1 or MAX_TRIES
  self.waiting = nil
  if retry then self.queue[#self.queue + 1] = player end
  self:next()
end

local function accept(self, list, text, changed)
  self.done, self.waiting, self.queue, self.candidates = true, nil, {}, {}
  self.deps.accept(list, text, changed)
end

local function expected(self, player, token)
  return self.waiting and self.waiting.player == player and self.waiting.token == token
end

function Requests:failed(player, token)
  if expected(self, player, token) then finish(self, "the client could not read it", true) end
end

-- A list that was not asked for is ignored.
function Requests:received(player, token, data)
  if not expected(self, player, token) then return end
  -- pcall: a function in the data arrives as a table that raises an error when it is read.
  local ok, list, reason = pcall(List.check, data)
  if not ok or not list then return finish(self, ok and reason or "it cannot be read") end

  local text = List.encode(list)
  local changed = text ~= self.deps.previous()
  if changed and not self.deps.isAdmin(player) then
    local confirmed = false
    for _, candidate in ipairs(self.candidates) do confirmed = confirmed or candidate.text == text end
    if not confirmed then
      self.candidates[#self.candidates + 1] = { player = player, list = list, text = text }
      if #self.candidates > MAX_CANDIDATES then table.remove(self.candidates, 1) end
      return finish(self, "it has changes, and another client has to send the same one")
    end
  end
  accept(self, list, text, changed)
end

function Requests:dropped(player)
  self.running[player] = nil
  for _, candidate in ipairs(self.candidates) do
    if candidate.player == player then candidate.player = nil end
  end
  for i = #self.queue, 1, -1 do
    if self.queue[i] == player then table.remove(self.queue, i) end
  end
  if self.waiting and self.waiting.player == player then
    self.waiting = nil -- it did not answer, so it can be asked again if it comes back
    self:next()
  end
end

-- The caller runs it from time to time, for clients that never answer, and for administrators who get their
-- permission after sending the list.
function Requests:tick()
  for _, candidate in ipairs(self.candidates) do
    if candidate.player and self.deps.isAdmin(candidate.player) then
      return accept(self, candidate.list, candidate.text, true)
    end
  end
  if self.waiting and self.deps.now() > self.waiting.limit then finish(self, "it took too long", true) end
end

-- An administrator starts again: the players who are ready are asked in this order. Returns how many they are.
function Requests:restart(players)
  self.done, self.waiting, self.tries, self.candidates, self.queue = false, nil, {}, {}, {}
  for _, player in ipairs(players) do
    if self.running[player] then self.queue[#self.queue + 1] = player end
  end
  local count = #self.queue
  self:next()
  return count
end
