dofile("shared/config.lua")
local check = Wardlock.checkConfig

local function same(got, want)
  assert(#got == #want, ("expected %d errors, got %d: %s"):format(#want, #got, table.concat(got, " | ")))
  for i = 1, #want do
    assert(got[i] == want[i], ("expected '%s', got '%s'"):format(want[i], got[i]))
  end
end

same(check({ Debug = false }), {})
same(check({ Debug = true }), {})
same(check(nil), { "Config must be a table" })
same(check("x"), { "Config must be a table" })
same(check({}), { "Config.Debug must be true or false" })
same(check({ Debug = "yes" }), { "Config.Debug must be true or false" })
same(check({ Debug = true, Zeta = 1, Alpha = 2 }), {
  "Config.Alpha is not a known option",
  "Config.Zeta is not a known option",
})
same(check({ Other = 1 }), { "Config.Debug must be true or false", "Config.Other is not a known option" })

dofile("config.lua")
same(check(Config), {})
