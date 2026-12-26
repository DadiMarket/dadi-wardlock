-- Compares a pack between two clothing lists, and explains what changed. Pure logic. See docs/registry.md.
-- A pack is one collection of one ped.
Wardlock = Wardlock or {}

local Packs = {}
Wardlock.Packs = Packs

local List = Wardlock.ClothingList

-- Returns the position of a collection in the list of a ped, or nil.
function Packs.find(list, ped, collection)
  for c, name in ipairs(list.peds[ped].collections) do
    if name == collection then return c end
  end
end

-- Returns the slots that are not the same, in order: { kind, slot, before, after, index, old, new }. `before` and
-- `after` are how many garments there are. `index` is the first garment that is in both with another number of
-- textures, `old` and `new`, or nil if there is none. An empty result means that nothing changed, as far as the
-- list can tell. The collection has to be in both lists.
function Packs.differences(before, after, ped, collection)
  local result, b, a = {}, Packs.find(before, ped, collection), Packs.find(after, ped, collection)
  for _, kind in ipairs(List.kinds) do
    for s, slot in ipairs(before.peds[ped][kind]) do
      local old, new = slot.textures[b], after.peds[ped][kind][s].textures[a]
      local difference = { kind = kind, slot = s - 1, before = #old, after = #new }
      for i = 1, math.min(#old, #new) do
        if old[i] ~= new[i] then
          difference.index, difference.old, difference.new = i - 1, old[i], new[i]
          break
        end
      end
      if difference.index or #old ~= #new then result[#result + 1] = difference end
    end
  end
  return result
end

function Packs.name(ped, collection)
  return ("%s %s"):format(ped, collection == "" and "(base game)" or collection)
end

-- The base game has an empty name, which cannot be written in a command.
Packs.BASE_GAME = "base_game"
Packs.PEDS = { male = "mp_m_freemode_01", female = "mp_f_freemode_01" }

function Packs.confirmCommand(ped, collection)
  return ("wardlock confirm %s %s"):format(ped == Packs.PEDS.male and "male" or "female",
    collection == "" and Packs.BASE_GAME or collection)
end

local function describe(difference)
  local line = ("    %s %d: %d garments before, %d now"):format(difference.kind, difference.slot, difference.before,
    difference.after)
  if difference.index then
    return line .. (". Garment %d had %d textures and now has %d, so it can be another one"):format(difference.index,
      difference.old, difference.new)
  end
  return line .. ". The ones in both have the same textures, so the change can be at the end"
end

-- Writes what an administrator has to know. changes: { removed, added, resumed }, lists of { ped, collection }, from
-- Registry:register. paused: from Registry:paused. Returns nil if there is nothing to say.
function Packs.text(changes, paused)
  local lines = {}
  local function add(line) lines[#lines + 1] = line end
  for _, pack in ipairs(changes.resumed) do
    add(Packs.name(pack.ped, pack.collection) .. ": it is as it was before, so it is not paused anymore")
  end
  for _, pack in ipairs(changes.removed) do
    add(Packs.name(pack.ped, pack.collection) .. ": it is not on the server anymore. Its saved clothes are kept")
  end
  if #changes.removed > 0 and #changes.added > 0 then
    add("  If one of these new packs is a removed one with another name, give it its old name back:")
    for _, pack in ipairs(changes.added) do add("    " .. Packs.name(pack.ped, pack.collection)) end
  end
  for _, pack in ipairs(paused) do
    add(("%s: PAUSED since list %d, because it changed inside. Compared with list %d:"):format(
      Packs.name(pack.ped, pack.collection), pack.first, pack.known))
    if not pack.differences then add("    it is not on the server now") end
    for _, difference in ipairs(pack.differences or {}) do add(describe(difference)) end
    if pack.differences then add("    To confirm it: " .. Packs.confirmCommand(pack.ped, pack.collection)) end
  end
  if #paused > 0 then
    add("The saved clothes of a paused pack are not corrected. The other packs are not affected.")
    add("Confirm it only if every garment that was there is still in its position, for example if the new ones are "
      .. "at the end. If not, put back the previous version of the pack.")
    add("Two garments with the same number of textures that swap their positions cannot be detected.")
  end
  return #lines > 0 and table.concat(lines, "\n") or nil
end
