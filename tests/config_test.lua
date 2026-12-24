dofile("shared/config.lua")
local check = Wardlock.checkConfig

local function same(got, want)
  assert(#got == #want, ("expected %d errors, got %d: %s"):format(#want, #got, table.concat(got, " | ")))
  for i = 1, #want do
    assert(got[i] == want[i], ("expected '%s', got '%s'"):format(want[i], got[i]))
  end
end

same(check({ Debug = false, ClothingResource = "illenium-appearance" }), {})
same(check({ Debug = true, ClothingResource = "my-clothing" }), {})
same(check(nil), { "Config must be a table" })
same(check("x"), { "Config must be a table" })
same(check({}), {
  "Config.Debug must be true or false",
  "Config.ClothingResource must be the name of a resource",
})
same(check({ Debug = false }), {
  "Config.ClothingResource must be the name of a resource",
})
same(check({ Debug = true, ClothingResource = "" }), {
  "Config.ClothingResource must be the name of a resource",
})
same(check({ Debug = true, ClothingResource = 42 }), {
  "Config.ClothingResource must be the name of a resource",
})
same(check({ Debug = "yes", ClothingResource = "illenium-appearance" }), {
  "Config.Debug must be true or false",
})
same(check({ Debug = true, ClothingResource = "illenium-appearance", Zeta = 1, Alpha = 2 }), {
  "Config.Alpha is not a known option",
  "Config.Zeta is not a known option",
})
same(check({ Debug = false, ClothingResource = "", Other = 1 }), {
  "Config.ClothingResource must be the name of a resource",
  "Config.Other is not a known option",
})
same(check({ Debug = "yes", ClothingResource = "", Zeta = 1, Alpha = 2 }), {
  "Config.Debug must be true or false",
  "Config.ClothingResource must be the name of a resource",
  "Config.Alpha is not a known option",
  "Config.Zeta is not a known option",
})

dofile("config.lua")
same(check(Config), {})
