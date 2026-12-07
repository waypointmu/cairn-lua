-- SPDX-License-Identifier: GPL-3.0-or-later
-- cairn.expr against the rules of the WaypointMU engine's ui/expr.go.
local ROOT = rawget(_G, "CAIRN_ROOT") or "."
dofile(ROOT .. "/tests/harness.lua").installSearcher()
local expr = require("cairn.expr")
local names = { hp = 25, max = 200, ship = { hull = "73", name = "Nova" }, empty = "", on = true }
local passed, failed = 0, 0
local function check(src, want)
  local got = expr.eval(src, names)
  if got == want then passed = passed + 1 else
    failed = failed + 1
    print("FAIL " .. src .. " = " .. tostring(got) .. ", want " .. tostring(want))
  end
end
check("1 + 2 * 3", 7)
check("(1 + 2) * 3", 9)
check("hp / max", 0.125)
check("pct(hp, max)", 13)
check("hp > 20 && hp < 30", true)
check("hp > 100 ? 'hi' : 'lo'", "lo")
check("ship.name + ' ' + ship.hull", "Nova 73")
check("ship.hull + 0", "730")
check("ship.hull - 3", 70)
check("min(4, hp, 9)", 4)
check("max(4, hp, 9)", 25)
check("round(2.345, 1)", 2.3)
check("floor(-1.5)", -2)
check("upper(ship.name)", "NOVA")
check("len(ship.name)", 4)
check("fmt(hp / 3, 2)", "8.33")
check("fmt(2.5)", "3")
check("fmt(empty)", "")
check("si(6400000000, 'W')", "6.4 GW")
check("si(150, 'W')", "150 W")
check("si(999.96, 'W')", "1 kW")
check("si(999999.96, 'W')", "1 MW")
check("si(999.94, 'W')", "999.9 W")
check("si(2000)", "2 k")
check("has(empty)", false)
check("coalesce(empty, nothing, ship.name)", "Nova")
check("!on", false)
check("-hp", -25)
check("1 / 0", nil)
check("nothing + 1", nil)
check("'a' < 'b'", true)
check("hp == 25", true)
check("hp == '25'", true)
for _, bad in ipairs({ "os.exit()", "1 +", "foo(1)", "'x", "hp ; 1", "a = 1" }) do
  if pcall(expr.compile, bad) then
    failed = failed + 1
    print("FAIL accepted " .. bad)
  else
    passed = passed + 1
  end
end
print(string.format("cairn expr: %d passed, %d failed", passed, failed))
if failed > 0 then error("expr tests failed", 0) end
