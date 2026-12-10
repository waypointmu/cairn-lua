-- SPDX-License-Identifier: GPL-3.0-or-later
-- The .m3b reader against the shared vectors (/Users/rock/mush/plans/m3b-test-vectors, or $M3B_VECTORS): the
-- container rules (versions, features, skipped sections), the plans for five clients, the mesh decoder, the refusals.
--   cd tools/luarun && go run . ../.. tests/m3b.lua        (M3B_VERIFY=1 also checks every SHA-256: slow in plain Lua)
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
local verify = os.getenv("M3B_VERIFY") ~= nil
local opts = { decode = json.decode, verify = verify }

local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function b64(s)
  local out, bits, acc = {}, 0, 0
  for c in s:gmatch("[^=]") do
    acc = acc * 64 + (B64:find(c, 1, true) - 1)
    bits = bits + 6
    if bits >= 8 then
      bits = bits - 8
      local d = 2 ^ bits
      out[#out + 1] = math.floor(acc / d) % 256
      acc = acc % d
    end
  end
  return out
end

check(m3b.sha256("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "sha256 abc")
check(m3b.crc32("123456789") == 0xCBF43926, "crc32")

local CLIENTS = {
  ["our-client"] = { recipe3d = true, recipe_level = 3, mesh = true, mesh_level = 3, views = true, text = true },
  ["js-with-webgl"] = { mesh = true, mesh_level = 3, views = true, text = true },
  ["js-no-webgl"] = { mesh = true, mesh_level = 0, views = true, text = true },
  ["vector-art"] = { views = true, text = true },
  ["text-only"] = { text = true },
}

local function samePlan(got, want)
  if got.kind ~= want.kind or #got.ways ~= #want.ways or #got.unusable ~= #want.unusable then return false end
  for i, w in ipairs(want.ways) do
    local g = got.ways[i]
    if g.style ~= w.style or g.version ~= w.version or g.level ~= w.level or (g.count or 0) ~= (w.count or 0) then return false end
  end
  for i, u in ipairs(want.unusable) do
    local g = got.unusable[i]
    if g.style ~= u.style or g.feature ~= u.feature then return false end
  end
  return true
end

for _, v in ipairs(man.valid) do
  local s = read(V .. "/" .. v.file)
  local ok, f = pcall(m3b.parse, s, opts)
  check(ok, v.file .. " parses: " .. tostring(f))
  if ok then
    local info = f:info()
    check(info.name == v.name and info.alt == v.alt and info.kind == v.kind, v.file .. " name, kind and alt")
    check(#info.zones == #v.zones, v.file .. " zones")
    check(info.minor == v.minor and f.flags == v.flags, v.file .. " minor and flags")
    local okc, err = pcall(f.check, f)
    check(okc, v.file .. " check: " .. tostring(err))
    -- sections skipped as not understood
    local skipped = {}
    for i in pairs(f:skipped_sections()) do skipped[f.manifest.sections[i].name] = true end
    local nskip = 0
    for _, name in ipairs(v.skipped_sections) do
      nskip = nskip + 1
      check(skipped[name], v.file .. " skips " .. name)
    end
    local got = 0
    for _ in pairs(skipped) do got = got + 1 end
    check(got == nskip, v.file .. " skips " .. nskip .. " sections, not " .. got)
    -- views
    check(#f:views() == #v.views, v.file .. " view count " .. #f:views())
    for _, vw in ipairs(v.views) do
      local doc = f:view(vw.name)
      check(type(doc) == "table" and doc.format == 1, v.file .. " view " .. vw.name .. " is compiled art")
    end
    for key, want in pairs(v.nearest or {}) do
      local h, e, p = key:match("^(-?[%d%.]+),(-?[%d%.]+),(.*)$")
      local near = f:nearest(tonumber(h), tonumber(e), p)
      check(near and near.name == want, v.file .. " nearest " .. key .. " wants " .. want .. " got " .. tostring(near and near.name))
    end
    if #v.views == 0 then check(f:nearest(0, 0, "") == nil, v.file .. " has no nearest") end
    -- the plans for five clients, from the parsed file and from the header alone
    for name, want in pairs(v.plans) do
      local plan = f:plan(CLIENTS[name])
      check(samePlan(plan, want), v.file .. " plan for " .. name .. ": " .. json.encode(plan))
      local a, b, c, d = s:byte(13, 16)
      local mlen = a + b * 256 + c * 65536 + d * 16777216
      local head = m3b.plan_from_header(s:sub(1, 20 + mlen), CLIENTS[name], opts) -- the header and the manifest alone
      check(samePlan(head, want), v.file .. " plan from the header for " .. name)
    end
    -- the mesh
    for _, want in ipairs(v.meshes) do
      local mesh = f:mesh(want.info.level)
      check(mesh ~= nil, v.file .. " has a mesh of level " .. want.info.level)
      if mesh then
        check(mesh.vertices == want.decoded_vertices and mesh.triangles == want.decoded_triangles, v.file .. " mesh counts")
        local posOK = true
        for i = 1, 3 do
          for a = 1, 3 do
            if math.abs(mesh.positions[3 * (i - 1) + a] - want.first_positions[i][a]) > 2e-4 then posOK = false end
          end
        end
        check(posOK, v.file .. " mesh first positions")
        local idxOK = true
        for i = 1, 9 do if mesh.indices[i] ~= want.first_indices[i] then idxOK = false end end
        check(idxOK, v.file .. " mesh first indices")
        local sl, zo = b64(want.first_slots), b64(want.first_zones)
        local szOK = true
        for i = 1, #sl do if mesh.slot[i] ~= sl[i] then szOK = false end end
        for i = 1, #zo do if mesh.zone[i] ~= zo[i] then szOK = false end end
        check(szOK, v.file .. " mesh first slots and zones")
        check(mesh.glows[1] and mesh.glows[1].colour == want.first_glow_colour, v.file .. " mesh first light")
        check((mesh.normals ~= nil) == want.info.normals, v.file .. " mesh normals present only when stored")
      end
    end
    if #v.meshes == 0 then check(f:mesh() == nil, v.file .. " has no mesh") end
  end
end

-- what a library with no native ABI would show
local function open(name) return m3b.parse(read(V .. "/" .. name), opts) end
do
  local a = open("solid-intrepid.m3b"):capabilities()
  check(a and a.backend == "mesh" and a.max_level == 0 and a.angles == "any", "intrepid: the library draws the mesh at any angle")
  local b = open("solid-intrepid-nomesh.m3b"):capabilities()
  check(b and b.backend == "views" and b.angles == "baked", "no mesh: the nearest baked view")
  local c = open("planet-class-m.m3b"):capabilities()
  check(c and c.backend == "text", "a planet has only alt text and the thumbnail here")
  local d = open("mesh-only-intrepid.m3b")
  check(not pcall(d.recipe, d), "mesh-only: there is no recipe to open")
  check(d:capabilities().backend == "mesh", "mesh-only: the mesh")
end

-- refusals
local HASH_ONLY = { ["corrupt-trailing-hash.m3b"] = true, ["corrupt-body-flip.m3b"] = true }
local words = function(msg) return (msg:match("^m3b: (%S+ %S+)")) end
for _, c in ipairs(man.corrupt) do
  local s = read(V .. "/" .. c.file)
  local ok, f = pcall(m3b.parse, s, opts)
  if c.parse ~= "ok" then
    if HASH_ONLY[c.file] and not verify then
      check(true, c.file)
    else
      check(not ok and tostring(f):sub(1, 5) == "m3b: ", c.file .. " refused with m3b: (" .. tostring(f) .. ")")
      if not ok and c.file:find("^future") then
        check(words(tostring(f)) == words(c.parse), c.file .. " refused as: " .. tostring(f))
      end
    end
  else
    check(ok, c.file .. " is read: " .. tostring(f))
    if ok then
      local okc, err = pcall(f.check, f)
      if c.check == "ok" then
        check(okc, c.file .. " checks ok")
      else
        check(not okc and tostring(err):sub(1, 5) == "m3b: ", c.file .. " check refuses with m3b: (" .. tostring(err) .. ")")
      end
    end
  end
end

-- a feature the file requires shuts every picture, and text remains; a header flag or major is refused up front
do
  local req = read(V .. "/future-required-feature.m3b")
  local plan, err = m3b.plan_from_header(req, CLIENTS["our-client"], opts)
  check(err == nil and #plan.ways == 1 and plan.ways[1].style == "text", "an unknown required feature leaves text only")
  local u
  for _, r in ipairs(plan.unusable) do if r.style == "recipe" then u = r end end
  check(u and u.feature == "future.thing" and u.since == "m3b 1.2", "the reason names the feature and when it came")
  check(not pcall(m3b.plan_from_header, read(V .. "/future-required-flag.m3b"), CLIENTS["our-client"], opts), "an unknown required flag is refused")
  check(not pcall(m3b.plan_from_header, read(V .. "/future-major-2.m3b"), CLIENTS["our-client"], opts), "major 2 is refused")
  local p2, e2 = m3b.plan_from_header(read(V .. "/solid-intrepid.m3b"), {}, opts)
  check(#p2.ways == 0 and e2 and e2:sub(1, 5) == "m3b: ", "a client that can do nothing gets an error and the plan")
end

print(string.format("m3b: %d checks, %d failed", n, fails))
if fails > 0 then error("m3b tests failed") end
