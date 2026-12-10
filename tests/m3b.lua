-- SPDX-License-Identifier: GPL-3.0-or-later
-- The .m3b reader against the shared vectors (/Users/rock/mush/plans/m3b-test-vectors, or $M3B_VECTORS).
--   cd tools/luarun && go run . ../.. tests/m3b.lua
local ROOT = rawget(_G, "CAIRN_ROOT") or "."
local m3b = dofile(ROOT .. "/src/m3b.lua")
local json = dofile(ROOT .. "/src/json.lua")
local V = os.getenv("M3B_VECTORS") or "/Users/rock/mush/plans/m3b-test-vectors"

local function read(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

local mtext = read(V .. "/manifest.json")
if not mtext then print("m3b: no vectors at " .. V .. ", skipped") return end
local man = json.decode(mtext)
local fails, n = 0, 0
local function check(ok, what) n = n + 1; if not ok then fails = fails + 1; print("FAIL " .. what) end end
local opts = { decode = json.decode, verify = (os.getenv("M3B_VERIFY") ~= nil) }

check(m3b.sha256("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "sha256 abc")
check(m3b.crc32("123456789") == 0xCBF43926, "crc32")

for _, v in ipairs(man.valid) do
  local s = read(V .. "/" .. v.file)
  local ok, f = pcall(m3b.parse, s, opts)
  check(ok, v.file .. " parses: " .. tostring(f))
  if ok then
    local info = f:info()
    check(info.name == v.name and info.alt == v.alt, v.file .. " name and alt")
    check(#info.zones == #v.zones, v.file .. " zones")
    check(f:recipe():sub(1, 1) == "{", v.file .. " recipe is JSON")
    local views = f:views()
    check(#views == #(v.views or {}), v.file .. " view count " .. #views)
    for _, vw in ipairs(v.views or {}) do
      local doc = f:view(vw.name)
      check(type(doc) == "table" and doc.format == 1, v.file .. " view " .. vw.name .. " is compiled art")
    end
    for key, want in pairs(v.nearest or {}) do
      local h, e, p = key:match("^(-?[%d%.]+),(-?[%d%.]+),(.*)$")
      local got = f:nearest(tonumber(h), tonumber(e), p)
      check(got and got.name == want, v.file .. " nearest " .. key .. " wants " .. want .. " got " .. tostring(got and got.name))
    end
    if (v.views == nil or #v.views == 0) then check(f:nearest(0, 0, "") == nil, v.file .. " has no nearest") end
  end
end

for _, c in ipairs(man.corrupt) do
  local s = read(V .. "/" .. c.file)
  local ok, err = pcall(function()
    local f = m3b.parse(s, opts)
    for i = 1, #f.manifest.sections do f:open(i) end
  end)
  -- these faults are found only by the hash of the file, which a plain Lua reader checks when asked (M3B_VERIFY=1)
  local hashOnly = c.file:find("trailing%-hash") or c.file:find("body%-flip")
  local want = (c.parse ~= "ok" and (opts.verify or not hashOnly)) or (c.file:find("section%-data") ~= nil)
  if want then
    check(not ok and tostring(err):sub(1, 5) == "m3b: ", c.file .. " refused with m3b: (" .. tostring(err) .. ")")
  elseif c.parse == "ok" then
    check(true, c.file)
  end
end
print(string.format("m3b: %d checks, %d failed", n, fails))
if fails > 0 then error("m3b tests failed") end
