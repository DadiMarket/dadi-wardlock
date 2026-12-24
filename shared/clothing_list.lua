Wardlock = Wardlock or {}

-- The clothing list has the same form on the client and on the server:
--   { build = 3407, peds = { [model] = { collections = { "", ... }, component = slots, prop = slots } } }
-- `collections` is in the order of the game. `slots` has one entry for each slot, starting with slot 0:
--   { total = garments in the slot, textures = { [collection] = { textures of each garment, ... }, ... } }
-- The global number of a garment is not sent: it is its position when all the collections are counted in order.
Wardlock.ClothingList = {
  models = { "mp_m_freemode_01", "mp_f_freemode_01" },
  slots = { component = 12, prop = 13 },
  kinds = { "component", "prop" }, -- always in this order
}
