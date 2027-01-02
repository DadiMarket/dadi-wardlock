-- Says if illenium-appearance 5.x and qb-clothing can save clothes. illenium/saves.lua and qb-clothing/saves.lua ask it
-- through the export `canSave`. See "Blocking saves on 5.x" in docs/illenium-appearance.md. No natives.
local Saves = {}
Wardlock.Saves = Saves

-- Saves are blocked until something opens them, also after a restart.
local blocked = "the clothing has not been checked since wardlock started"
local paused -- nil, or { collections = { [name] = true }, players = { [id] = true } }

local function set(list)
  local result = {}
  for _, value in ipairs(list) do result[tostring(value)] = true end
  return result
end

-- Opens the saves. With paused packs, `pause` has the names of their collections, and the IDs that
-- illenium-appearance uses for the players who have garments of them: { collections = {...}, players = {...} }.
function Saves.open(pause)
  paused = pause and { collections = set(pause.collections), players = set(pause.players) }
  blocked = nil -- last, so an error above leaves them blocked
end

-- Blocks the saves. An administrator reads the reason in the console.
function Saves.close(reason)
  blocked = reason or "no reason was given"
end

-- Returns the collection of a global number, or nil if the number is not in the slot.
local function collectionOf(ped, kind, slot, number)
  local entry = ped[kind][slot + 1]
  if not entry then return nil end
  for i, textures in ipairs(entry.textures) do
    if number < #textures then return ped.collections[i] end
    number = number - #textures
  end
end

-- Only answers yes when it knows every garment and none is of a paused pack.
local function isAllowed(ped, kind, slot, number)
  if kind == "prop" and number == -1 then return true end
  if math.type(slot) ~= "integer" or math.type(number) ~= "integer" or slot < 0 or number < 0 then return false end
  local collection = collectionOf(ped, kind, slot, number)
  return collection ~= nil and not paused.collections[collection]
end

local function areAllowed(save)
  local registry = Wardlock.registry -- nil until the database has been read
  local current = registry and registry:list(registry.current)
  if not current then return false end
  local ped = current.peds[save.model]
  if not ped then return true end -- wardlock only knows the clothing of the freemode peds
  for kind, items in pairs({ component = save.components or false, prop = save.props or false }) do
    if type(items) ~= "table" then return false end
    for _, item in pairs(items) do
      if type(item) ~= "table" or not isAllowed(ped, kind, item[kind .. "_id"], item.drawable) then return false end
    end
  end
  return save.hair == nil or isAllowed(ped, "component", 2, save.hair)
end

-- `save` can have `player`, and the clothes as illenium-appearance has them: `model`, `components`, `props`, and
-- `hair`, its style. qb-clothing gives `skin` instead, with its own format, and the hash of the ped in `model`.
-- Returns if it is allowed, and a text: why not, or that some packs are paused.
function Saves.canSave(save)
  if blocked then return false, blocked end
  if not paused then return true end
  if save.player ~= nil and paused.players[tostring(save.player)] then
    return false, "the player has clothes of a paused pack"
  end
  if save.skin ~= nil then save = Wardlock.QbClothing.clothes(save.skin, save.model) end
  if save.model ~= nil and not areAllowed(save) then return false, "the clothes include a paused pack" end
  return true, "some packs are paused"
end
