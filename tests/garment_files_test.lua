dofile("shared/clothing_list.lua")
for _, name in ipairs({ "clothing_list", "packs", "registry", "fingerprint", "scanner", "garment_files" }) do
  dofile("server/" .. name .. ".lua")
end
local Files, Scanner, List = Wardlock.GarmentFiles, Wardlock.Scanner, Wardlock.ClothingList
local sample = dofile("tests/sample_list.lua")
local M, F = "mp_m_freemode_01", "mp_f_freemode_01"

local function same(got, want, name)
  assert(got == want, ("%s: got %s, want %s"):format(name or "value", tostring(got), tostring(want)))
end

-- `my_pack` has these textures for each male jacket, one hat with two, and the same jackets for the other ped.
local list = sample()
for _, ped in pairs(list.peds) do
  ped.component[12] = { total = 9, textures = { { 4, 1 }, { 2, 1, 1, 1, 1, 1, 1 } } }
  ped.prop[1] = { total = 1, textures = { {}, { 2 } } }
end
list = assert(List.check(list))

-- The files as Scanner.scan returns them. Each name is { name, content }.
local function scan(names)
  local files = {}
  for i, item in ipairs(names) do
    files[i] = assert(Scanner.parseName(item[1]), item[1])
    files[i].fingerprint = "xxh64-3x4k:9:" .. Wardlock.Fingerprint.xxh64(item[2])
  end
  return { files = files, errors = {} }
end
local function model(index, content) return { ("%s_my_pack^jbib_%03d_u.ydd"):format(M, index), content } end
local function texture(index, letter, content)
  return { ("%s_my_pack^jbib_diff_%03d_%s_uni.ytd"):format(M, index, letter), content }
end
local names = {
  texture(0, "b", "blue"), model(0, "coat"), texture(0, "a", "red"), -- complete, in any order
  model(1, "shirt"), -- without its texture
  texture(2, "a", "x"), -- without its model
  model(3, "vest"), texture(3, "a", "y"), texture(3, "b", "z"), -- more textures than the game has
  model(4, "a"), model(4, "b"), texture(4, "a", "t"), -- a model in two resources
  model(5, "c"), texture(5, "a", "t"), texture(5, "a", "u"), -- a texture in two resources
  { M .. "^jbib_000_u.ydd", "e" }, { M .. "^jbib_diff_000_a_uni.ytd", "t" }, -- without a collection
  { F .. "_p_my_pack^p_head_000.ydd", "cap" }, { F .. "_p_my_pack^p_head_diff_000_a.ytd", "1" },
  { F .. "_p_my_pack^p_head_diff_000_b.ytd", "2" },
}
local garments, incomplete = Files.match(list, scan(names))
same(#garments, 2, "garments with all their files")
same(incomplete, 5, "garments without all their files")
local coat, cap = garments[1], garments[2]
local function where(garment)
  return ("%s %s %d %s %d"):format(garment.ped, garment.kind, garment.slot, garment.collection, garment.index)
end
same(where(coat), M .. " component 11 my_pack 0")
same(where(cap), F .. " prop 0 my_pack 0")
same(coat.model, "xxh64-3x4k:9:" .. Wardlock.Fingerprint.xxh64("coat"))
assert(#coat.textures <= 64 and coat.textures:find("^xxh64%-3x4k:%x+$"), coat.textures)

-- The textures count with their order: two that swap are not the same garment.
local function textures(a, b)
  return Files.match(list, scan({ model(0, "coat"), texture(0, "a", a), texture(0, "b", b) }))[1].textures
end
same(textures("red", "blue"), coat.textures, "the order of the files does not matter")
assert(textures("blue", "red") ~= coat.textures and textures("red", "green") ~= coat.textures)

-- The files were changed while the server runs: the game has 7 jackets, and there are files for 8.
local newer = scan(names)
newer.files[#newer.files + 1] = scan({ model(7, "new") }).files[1]
local others, _, changed = Files.match(list, newer)
same(#others, 1, "the other packs")
same(others[1].ped, F, "the other ped is another pack")
same(table.concat(changed, ","), M .. " my_pack")
same(#select(3, Files.match(list, scan(names))), 0, "no pack has more files than the game")

-- The second copy of the model cannot be read, and the game could load that one.
local unread = scan(names)
unread.errors[1] = { path = "@b/stream/x", reason = "denied", file = Scanner.parseName(model(0, "coat")[1]) }
unread.errors[2] = { path = "@b/stream", reason = "denied" }
local readable, partial = Files.match(list, unread)
same(#readable, 1, "the garments without a file that cannot be read")
same(readable[1].ped, F)
same(partial, 6, "the one that cannot be read is not complete")

-- No query has more than 500 garments.
local queries, garment = {}, garments[1]
local db = { query = function() return {} end, update = function(sql)
  queries[#queries + 1] = select(2, sql:gsub("%(%d+, '", ""))
end }
local number, all = 0, {}
for i = 1, 1201 do all[i] = garment end
local registry = { current = 1, idAt = function()
  number = number + 1
  return number
end }
same(Files.store(db, registry, 1, all), 1201)
same(table.concat(queries, " "), "500 500 201", "garments in each query")

-- A newer list while it waits: nothing more is written, because that list can have paused the pack.
queries = {}
local empty = db.query
db.query = function(...)
  registry.current = 2
  return empty(...)
end
same(Files.store(db, registry, 1, all), 0, "a newer list while it reads")
registry.current, db.query = 1, empty
local update = db.update
db.update = function(sql)
  update(sql)
  registry.current = 2
end
same(Files.store(db, registry, 1, all), 500, "a newer list between two queries")
same(#queries, 1)

-- It lets the server work.
local many, pauses = {}, 0
for i = 0, 999 do many[i + 1] = model(i, "x") end
Files.match(list, scan(many), function() pauses = pauses + 1 end)
assert(pauses >= 4, pauses)
print("garment_files: ok")
