-- Shows the answers of the commands, and their suggestions in the chat. See docs/commands.md.
-- It only uses the events of the FiveM chat, which other chats also have. Without a chat, they do nothing.
local CHAT_LINES = 10 -- a longer answer is only complete in the console
local CHAT_START = 5000 -- milliseconds that a chat that started has to load its page

local commands = {} -- the suggestions, empty for a player without permission

RegisterNetEvent("wardlock:client:reply", function(text)
  if type(text) ~= "string" then return end
  print("[wardlock] " .. text)
  local lines = {}
  for line in text:gmatch("[^\n]+") do lines[#lines + 1] = line end
  if #lines > CHAT_LINES then
    lines[CHAT_LINES] = ("%d more lines in the console (F8)"):format(#lines - CHAT_LINES + 1)
  end
  -- Some chats write the text as HTML, and the names of the packs come from outside.
  local short = table.concat(lines, "\n", 1, math.min(#lines, CHAT_LINES)):gsub("[<>]", "")
  TriggerEvent("chat:addMessage", { color = { 255, 170, 0 }, multiline = true, args = { "wardlock", short } })
end)

local function suggest()
  for _, command in ipairs(commands) do
    TriggerEvent("chat:addSuggestion", "/" .. command.name, command.help, command.params)
  end
end

RegisterNetEvent("wardlock:client:commands", function(allowed)
  if type(allowed) ~= "table" then return end
  local now = {}
  for _, command in ipairs(allowed) do now[command.name] = true end
  for _, command in ipairs(commands) do
    if not now[command.name] then TriggerEvent("chat:removeSuggestion", "/" .. command.name) end
  end
  commands = allowed
  suggest()
end)

-- The chat forgets the suggestions when it restarts.
local waiting = false
AddEventHandler("onClientResourceStart", function()
  if waiting or #commands == 0 then return end
  waiting = true
  SetTimeout(CHAT_START, function()
    waiting = false
    suggest()
  end)
end)

AddEventHandler("onResourceStop", function(name)
  if name ~= GetCurrentResourceName() then return end
  for _, command in ipairs(commands) do TriggerEvent("chat:removeSuggestion", "/" .. command.name) end
end)
