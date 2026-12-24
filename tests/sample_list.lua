-- A valid clothing list with two collections. Returns a new one each time.
return function()
  local list = { build = 3407, peds = {} }
  for _, model in ipairs({ "mp_m_freemode_01", "mp_f_freemode_01" }) do
    local ped = { collections = { "", "my_pack" }, component = {}, prop = {} }
    for i = 1, 12 do ped.component[i] = { total = 3, textures = { { 4, 1 }, { 2 } } } end
    for i = 1, 13 do ped.prop[i] = { total = 0, textures = { {}, {} } } end
    list.peds[model] = ped
  end
  return list
end
