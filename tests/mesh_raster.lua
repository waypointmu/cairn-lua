-- SPDX-License-Identifier: GPL-3.0-or-later
-- mesh_raster against the golden flat-min pictures (mud3de-golden-vectors, romulan-scout level 0, three-quarter).
--   cd tools/luarun && GOWORK=off go run . ../.. tests/mesh_raster.lua
-- Metric (the golden README): silhouette IoU >= 0.97 and mean colour difference <= 10 on covered pixels.
local ROOT = rawget(_G, "CAIRN_ROOT") or "."
local R = dofile(ROOT .. "/src/mesh_raster.lua")
local m3b = dofile(ROOT .. "/src/m3b.lua")
local json = dofile(ROOT .. "/src/json.lua")
local G = os.getenv("GOLDEN") or "/Users/rock/mush/plans/mud3de-golden-vectors"

local function read(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

local function be32(s, i)
  local a, b, c, d = string.byte(s, i, i + 3)
  return ((a * 256 + b) * 256 + c) * 256 + d
end

-- PNG, 8-bit RGBA, not interlaced: returns { w, h, rgba } (flat bytes, top row first)
local function decodePNG(s)
  assert(s:sub(1, 8) == "\137PNG\r\n\26\n", "not a PNG")
  local pos, w, h, idat = 9, nil, nil, {}
  while pos < #s do
    local len = be32(s, pos)
    local typ = s:sub(pos + 4, pos + 7)
    local data = s:sub(pos + 8, pos + 7 + len)
    if typ == "IHDR" then
      w, h = be32(data, 1), be32(data, 5)
      assert(string.byte(data, 9) == 8 and string.byte(data, 10) == 6, "need 8-bit RGBA")
    elseif typ == "IDAT" then
      idat[#idat + 1] = data
    end
    pos = pos + 12 + len
  end
  local raw = m3b.inflate(table.concat(idat), 16777216)
  local stride = w * 4
  local out, prev = {}, {}
  for y = 0, h - 1 do
    local f = string.byte(raw, y * (stride + 1) + 1)
    local base = y * (stride + 1) + 1
    local cur = {}
    for x = 1, stride do
      local v = string.byte(raw, base + x)
      local a = x > 4 and cur[x - 4] or 0
      local b = prev[x] or 0
      local c = x > 4 and (prev[x - 4] or 0) or 0
      if f == 1 then v = v + a
      elseif f == 2 then v = v + b
      elseif f == 3 then v = v + floor((a + b) / 2)
      elseif f == 4 then
        local p = a + b - c
        local pa, pb, pc = math.abs(p - a), math.abs(p - b), math.abs(p - c)
        local pr = (pa <= pb and pa <= pc) and a or (pb <= pc and b or c)
        v = v + pr
      end
      v = v % 256
      cur[x] = v
      out[#out + 1] = v
    end
    prev = cur
  end
  return { w = w, h = h, rgba = out }
end

local function hex(c)
  local r, g, b = tonumber(c:sub(2, 3), 16), tonumber(c:sub(4, 5), 16), tonumber(c:sub(6, 7), 16)
  return { r, g, b }
end

-- The golden triangles of a ship at level 0, in the mesh form the rasteriser takes.
local function goldenMesh(name)
  local d = json.decode(read(G .. "/json/" .. name .. ".lod0.json"))
  local e = json.decode(read(G .. "/expected.json"))
  local pal = json.decode(read(G .. "/palettes/palettes.json"))
  local mesh = { vertices = {}, triangles = {}, normals = {}, slots = {}, ramps = {}, glows = {} }
  for _, v in ipairs(d.vertices) do
    mesh.vertices[#mesh.vertices + 1] = v[1]
    mesh.vertices[#mesh.vertices + 1] = v[2]
    mesh.vertices[#mesh.vertices + 1] = v[3]
  end
  for t, tri in ipairs(d.triangles) do
    for k = 1, 3 do mesh.triangles[#mesh.triangles + 1] = tri[k] end
    local poly = d.polygons[d.triangle_polygon[t] + 1]
    for k = 1, 3 do mesh.normals[#mesh.normals + 1] = poly.n[k] end
    mesh.slots[#mesh.slots + 1] = poly.slot
  end
  for _, sl in ipairs(d.slots) do
    local r = {}
    for k = 1, 4 do r[k] = hex(sl.ramp[k]) end
    mesh.ramps[sl.index] = r
  end
  local vael = pal.vael
  for _, g in ipairs(e.ships[name].levels[1].glows or e.ships[name].levels[0].glows or {}) do
    local col = g.colour
    if col:sub(1, 1) == "@" then col = vael[col:sub(2)] end
    mesh.glows[#mesh.glows + 1] = { at = g.at, r = g.radius, dir = g.dir, colour = hex(col) }
  end
  return mesh
end

local function score(ours, ref)
  local both, either, diff, n = 0, 0, 0, 0
  for i = 0, ours.w * ours.h - 1 do
    local a, b = ours.rgba[4 * i + 4] > 0, ref.rgba[4 * i + 4] > 0
    if a and b then
      both = both + 1
      for k = 1, 3 do diff = diff + math.abs(ours.rgba[4 * i + k] - ref.rgba[4 * i + k]) end
      n = n + 3
    end
    if a or b then either = either + 1 end
  end
  return both / math.max(1, either), n > 0 and diff / n or 0, either
end

local fails, checks = 0, 0
local function check(ok, what) checks = checks + 1; if not ok then fails = fails + 1; print("FAIL " .. what) end end

local mesh = goldenMesh("romulan-scout")
local ref = decodePNG(read(G .. "/renders/romulan-scout/lod0/three-quarter.flat-min.png"))
check(ref.w == 96 and ref.h == 72, "reference size")

local t0 = os.clock()
local ours = R.render(mesh, { W = 96, H = 72, heading = 38, elevation = 22 })
local secs = os.clock() - t0
local iou, meanDiff, covered = score(ours, ref)
print(string.format("romulan-scout lod0 three-quarter flat-min: IoU %.4f, mean colour diff %.2f, covered %d, %.2f s", iou, meanDiff, covered, secs))
check(iou >= 0.97, "silhouette IoU " .. iou)
check(meanDiff <= 10, "mean colour diff " .. meanDiff)

-- the base picture: smooth corner normals, the outline and the creases (zbuf.go), against three-quarter.base.png.
-- The golden corner normals are per corner (polygon f owns the corners first .. first+count-1); a polygon's corners
-- list vertex ids, so the normal of a fan corner is at the running corner count.
local function goldenBase(name)
  local mesh = goldenMesh(name)
  local d = json.decode(read(G .. "/json/" .. name .. ".lod0.json"))
  mesh.cornerNormals, mesh.polygon, mesh.group, mesh.creaseCos = {}, {}, {}, {}
  local t, first = 0, 0
  for pi, poly in ipairs(d.polygons) do
    local cs = poly.corners
    local crease = d.parts[poly.part + 1].crease_cos
    for j = 1, #cs - 2 do
      for _, k in ipairs({ 0, j, j + 1 }) do
        local cn = d.corner_normals[first + k + 1]
        for c = 1, 3 do mesh.cornerNormals[#mesh.cornerNormals + 1] = cn[c] end
      end
      t = t + 1
      mesh.polygon[t], mesh.group[t], mesh.creaseCos[t] = pi, poly.grp, crease
    end
    first = first + #cs
  end
  return mesh
end

do
  local bm = goldenBase("romulan-scout")
  local bref = decodePNG(read(G .. "/renders/romulan-scout/lod0/three-quarter.base.png"))
  local bours = R.render(bm, { W = 96, H = 72, heading = 38, elevation = 22, shading = "smooth", outline = true, creases = true })
  local bi, bd, bc = score(bours, bref)
  print(string.format("romulan-scout lod0 three-quarter base: IoU %.4f, mean colour diff %.2f, covered %d", bi, bd, bc))
  check(bi >= 0.97, "base silhouette IoU " .. bi)
  check(bd <= 10, "base mean colour diff " .. bd)
end

-- the camera: the origin is the middle of the picture, the scale is 0.46 * min(W, H*4/3) / radius
local cam = R.camera(96, 72, 38, 22, 2)
check(math.abs(cam.s - 0.46 * math.min(96, 72 * 4 / 3) / 2) < 1e-9 and cam.cx == 48 and cam.cy == 36, "camera")

-- negative control (CONTROL=1): nearby poses must score worse than the right one
if os.getenv("CONTROL") then
  for _, h in ipairs({ 36, 40, 45 }) do
    local o = R.render(mesh, { W = 96, H = 72, heading = h, elevation = 22 })
    local i2, d2 = score(o, ref)
    print(string.format("control heading %d: IoU %.4f, colour diff %.2f", h, i2, d2))
  end
end

-- the shipped path: an .m3b's level 0 mesh (quantised positions, per-vertex slot and zone) drawn with flat shading
do
  local bytes = read("/Users/rock/mush/plans/m3b-test-vectors/solid-intrepid.m3b")
  if bytes then
    local f = m3b.parse(bytes, { decode = json.decode })
    local mr = f:mesh(0)
    local names = f.manifest.slots
    local m = { vertices = {}, triangles = {}, normals = {}, slots = {}, ramps = {}, glows = {} }
    for i = 1, #mr.positions do m.vertices[i] = mr.positions[i] end
    local ownRamps = mr.ramps[""] or {}
    for s = 0, #names - 1 do
      local r = ownRamps[names[s + 1]]
      if r then m.ramps[s] = r end
    end
    local P = mr.positions
    local I = mr.indices
    for t = 0, math.floor(#I / 3) - 1 do
      local a, b, c = I[3 * t + 1], I[3 * t + 2], I[3 * t + 3]
      m.triangles[3 * t + 1], m.triangles[3 * t + 2], m.triangles[3 * t + 3] = a, b, c
      local ax, ay, az = P[3 * a + 1], P[3 * a + 2], P[3 * a + 3]
      local ux, uy, uz = P[3 * b + 1] - ax, P[3 * b + 2] - ay, P[3 * b + 3] - az
      local vx, vy, vz = P[3 * c + 1] - ax, P[3 * c + 2] - ay, P[3 * c + 3] - az
      local nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
      m.normals[3 * t + 1], m.normals[3 * t + 2], m.normals[3 * t + 3] = nx, ny, nz
      m.slots[t + 1] = mr.slot[a + 1]
    end
    local own = mr.colours[""] or {}
    for _, g in ipairs(mr.glows) do
      local col = g.colour
      if col:sub(1, 1) == "@" then col = own[col:sub(2)] or { 159, 216, 255 } else col = hex(col) end
      m.glows[#m.glows + 1] = { at = g.at, r = g.r, dir = g.dir, colour = col }
    end
    local img = R.render(m, { W = 96, H = 72, heading = 38, elevation = 22 })
    local covered = 0
    for i = 0, 96 * 72 - 1 do if img.rgba[4 * i + 4] > 0 then covered = covered + 1 end end
    print(string.format("shipped path, intrepid level 0 three-quarter: %d covered pixels, %d glows", covered, #m.glows))
    check(covered > 500, "the shipped mesh draws the ship")
    check(#m.glows == 7, "seven lights")
  else
    print("shipped path skipped: no solid-intrepid.m3b")
  end
end
print(string.format("checks %d, failed %d", checks, fails))
if fails > 0 then error("mesh_raster tests failed") end
