-- Stores the fingerprints of the files of each garment, next to its ID. See "Table wardlock_fingerprints" in
-- docs/registry.md. No natives: the files come from Scanner.scan.
Wardlock = Wardlock or {}

local GarmentFiles = {}
Wardlock.GarmentFiles = GarmentFiles

local List, Fingerprint = Wardlock.ClothingList, Wardlock.Fingerprint
local ROWS = 500 -- garments in one query. oxmysql warns when it reads 1000 rows or more
local STEP = 250 -- files or garments in one server frame

-- The last files that were seen for each garment.
local SCHEMA = [[
CREATE TABLE IF NOT EXISTS `wardlock_fingerprints` (
  `id` INT UNSIGNED NOT NULL PRIMARY KEY,
  `model` VARCHAR(64) NOT NULL,
  `textures` VARCHAR(64) NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_bin]]

local function stepper(pause)
  local steps = 0
  return function()
    steps = steps + 1
    if pause and steps % STEP == 0 then pause() end
  end
end

local function place(ped, kind, slot, collection, index)
  return ("%s\n%s\n%d\n%s\n%d"):format(ped, kind, slot, collection, index)
end

-- Finds the files of each garment. A name that is repeated in two folders is marked, because nobody knows which file
-- the game loads. One that could not be read is marked too: it can be the one that the game loads.
local function groupFiles(scan, step)
  local groups, last = {}, {} -- and the last index of each slot
  local function add(file)
    local key = place(file.ped, file.kind, file.slot, file.collection, file.index)
    local group = groups[key] or { textures = {}, count = 0 }
    groups[key] = group
    if not file.fingerprint then
      group.unread = true
    elseif file.part == "model" then
      group.repeated = group.repeated or group.model ~= nil
      group.model = file.fingerprint
    else
      group.repeated = group.repeated or group.textures[file.texture] ~= nil
      group.textures[file.texture], group.count = file.fingerprint, group.count + 1
    end
    local slot = place(file.ped, file.kind, file.slot, file.collection, 0)
    last[slot] = math.max(last[slot] or 0, file.index)
    step()
  end
  for _, file in ipairs(scan.files) do add(file) end
  for _, err in ipairs(scan.errors) do
    if err.file then add(err.file) end
  end
  return groups, last
end

-- Returns one fingerprint for all the textures, in the order of their letters.
local function textureFingerprint(textures)
  local letters, parts = {}, {}
  for letter in pairs(textures) do letters[#letters + 1] = letter end
  table.sort(letters)
  for i, letter in ipairs(letters) do parts[i] = textures[letter] end
  return Fingerprint.METHOD .. ":" .. Fingerprint.xxh64(table.concat(parts, "\n"))
end

-- Returns the garments of a list whose files are complete: one model, and as many textures as the game has. Each one
-- is { ped, kind, slot, collection, index, model, textures }, and the last two are fingerprints. Also returns how many
-- garments have some files that are not complete, and the packs, "ped collection", with files for more garments than
-- the game has. Those were changed after the game loaded them, so their garments are not returned. `scan` is the
-- result of Scanner.scan. A file without a collection in its name does not match a garment: see docs/fingerprints.md.
-- `pause`, optional, waits for the next server frame.
function GarmentFiles.match(list, scan, pause)
  local step = stepper(pause)
  local groups, last = groupFiles(scan, step)
  local found, incomplete, changed = {}, 0, {}
  for _, ped in ipairs(List.models) do
    local data = list.peds[ped]
    for _, kind in ipairs(List.kinds) do
      for s, slot in ipairs(data[kind]) do
        for c, counts in ipairs(slot.textures) do
          local collection = data.collections[c]
          local pack, index = ped .. " " .. collection, last[place(ped, kind, s - 1, collection, 0)]
          if collection ~= "" and index and index >= #counts and not changed[pack] then
            changed[pack], changed[#changed + 1] = true, pack
          end
          for i = 1, collection ~= "" and #counts or 0 do
            local group = groups[place(ped, kind, s - 1, collection, i - 1)]
            if group and group.model and not group.repeated and not group.unread and group.count == counts[i] then
              found[#found + 1] = { ped = ped, kind = kind, slot = s - 1, collection = collection, index = i - 1,
                model = group.model, textures = textureFingerprint(group.textures) }
            elseif group then
              incomplete = incomplete + 1
            end
            step()
          end
        end
      end
    end
  end
  local garments = {}
  for _, garment in ipairs(found) do
    if not changed[garment.ped .. " " .. garment.collection] then garments[#garments + 1] = garment end
  end
  return garments, incomplete, changed
end

function GarmentFiles.setup(db)
  db.query(SCHEMA, {})
end

-- Returns the stored fingerprints by garment ID: { model, textures }.
function GarmentFiles.load(db, pause)
  local stored, last = {}, 0
  repeat
    local rows = db.query("SELECT `id`, `model`, `textures` FROM `wardlock_fingerprints` WHERE `id` > ? "
      .. "ORDER BY `id` LIMIT " .. ROWS, { last })
    for _, row in ipairs(rows) do
      stored[row.id], last = { model = row.model, textures = row.textures }, row.id
    end
    if pause then pause() end
  until #rows < ROWS
  return stored
end

-- Stores the fingerprints of the garments of `match` that are new or not the same as before. `number` is their list.
-- The garments of a paused pack have no ID there, so they keep the ones of before. Returns how many were written.
-- It stops if there is a newer list, which can have paused a pack: its own scan writes the rest.
-- Each query is complete by itself: if it stops in the middle, the next start writes the rest.
function GarmentFiles.store(db, registry, number, garments, pause)
  local stored, step, values, written = GarmentFiles.load(db, pause), stepper(pause), {}, 0
  local function write()
    if #values == 0 or registry.current ~= number then return end
    -- As text, like the garments of the registry. They are numbers, and fingerprints that wardlock calculated.
    db.update("REPLACE INTO `wardlock_fingerprints` (`id`, `model`, `textures`) VALUES "
      .. table.concat(values, ", "), {})
    written, values = written + #values, {}
  end
  for _, garment in ipairs(garments) do
    if registry.current ~= number then break end
    local id = registry:idAt(number, garment.ped, garment.kind, garment.slot, garment.collection, garment.index)
    local before = id and stored[id]
    if id and not (before and before.model == garment.model and before.textures == garment.textures) then
      values[#values + 1] = ("(%d, '%s', '%s')"):format(id, garment.model, garment.textures)
      if #values == ROWS then write() end
    end
    step()
  end
  write()
  return written
end
