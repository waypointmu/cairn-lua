-- SPDX-License-Identifier: GPL-3.0-or-later
-- mesh_raster: draws a baked model mesh (the m3b "mesh" section, level 0) with flat shading, for a script with no
-- engine and no WebGL. Plain Lua 5.1, no other part of cairn. It is the flat-min picture of the Go depth-buffer
-- renderer (waypointmu ui/mud3d zbuf.go): face normals, no outline, no creases; glows drawn as the Go code draws them.
--
-- Input (all 1-based Lua arrays of numbers, colours as {r,g,b} 0..255):
--   vertices  x1,y1,z1, x2,y2,z2, ...          model units
--   triangles a1,b1,c1, ...                    vertex indexes, 0-based (as the mesh gives them)
--   normals   nx1,ny1,nz1, ...                 one face normal per triangle (the polygon's; flat shading)
--   slots     s1, s2, ...                      colour slot per triangle, 0-based
--   ramps     ramps[slot] = { highlight, mid, shadow, line }
--   glows     { { at = {x,y,z}, r = radius, colour = {r,g,b}, dir = {x,y,z} }, ... }   (colour already resolved)
-- Options: W, H (pixels), heading, elevation (degrees), radius (default: the largest vertex distance from the origin).
-- Output: { w, h, rgba } where rgba is a flat array of 4*W*H bytes, top row first, straight alpha.
--
-- The camera is the old one (NoFit): the origin in the middle, scale 0.46 * min(W, H*4/3) / radius. Fitting of
-- framing (waypointmu zfit.go) is not here: the reference pictures are the old camera.

local M = {}

local sin, cos, sqrt, floor, min, max, abs = math.sin, math.cos, math.sqrt, math.floor, math.min, math.max, math.abs
local PI = math.pi

--- The camera for a heading and elevation: right, up, dir (towards the viewer), the light and the scale of a W x H picture.
function M.camera(W, H, heading, elevation, radius)
  local a, e = heading * PI / 180, elevation * PI / 180
  local ca, sa, ce, se = cos(a), sin(a), cos(e), sin(e)
  local right = { sa, -ca, 0 }
  local up = { -se * ca, -se * sa, ce }
  local dir = { ce * ca, ce * sa, se }
  local light = { -0.42 * right[1] + 0.6 * up[1] + 0.68 * dir[1], -0.42 * right[2] + 0.6 * up[2] + 0.68 * dir[2],
    -0.42 * right[3] + 0.6 * up[3] + 0.68 * dir[3] }
  local ll = sqrt(light[1] * light[1] + light[2] * light[2] + light[3] * light[3])
  light = { light[1] / ll, light[2] / ll, light[3] / ll }
  local s = 0.46 * min(W, H * 4 / 3) / radius
  return { right = right, up = up, dir = dir, light = light, s = s, cx = W / 2, cy = H / 2 }
end

-- The 17 band colours of a slot's ramp: step 0..16, t = clamp(0.5 + (step-8)/16, 0, 1); below t 0.5 the shadow
-- and the mid colour, above it the mid and the highlight (zbuf.go buildTables and rampPoint).
local function bands(ramp)
  local out = {}
  for step = 0, 16 do
    local t = max(0, math.min(1, 0.5 + (step - 8) / 16))
    local a, b, k
    if t < 0.5 then a, b, k = ramp[3], ramp[2], t * 2 else a, b, k = ramp[2], ramp[1], (t - 0.5) * 2 end
    out[step] = { a[1] + (b[1] - a[1]) * k, a[2] + (b[2] - a[2]) * k, a[3] + (b[3] - a[3]) * k }
  end
  return out
end

local function clamp8(v) return max(0, min(255, floor(v + 0.5))) end

--- Draws the mesh. Returns the picture.
function M.render(mesh, opt)
  local W, H = opt.W, opt.H
  local V, T = mesh.vertices, mesh.triangles
  local radius = opt.radius
  if not radius then
    radius = 1e-3
    for i = 1, #V, 3 do
      local d = sqrt(V[i] * V[i] + V[i + 1] * V[i + 1] + V[i + 2] * V[i + 2])
      if d > radius then radius = d end
    end
  end
  local cam = M.camera(W, H, opt.heading, opt.elevation, radius)
  local right, up, dir, light, s, cx, cy = cam.right, cam.up, cam.dir, cam.light, cam.s, cam.cx, cam.cy

  -- project the vertices: screen x, screen y and depth (bigger is nearer)
  local nv = math.floor(#V / 3)
  local sx, sy, sz = {}, {}, {}
  for v = 0, nv - 1 do
    local x, y, z = V[3 * v + 1], V[3 * v + 2], V[3 * v + 3]
    sx[v] = cx + s * (right[1] * x + right[2] * y + right[3] * z)
    sy[v] = cy - s * (up[1] * x + up[2] * y + up[3] * z)
    sz[v] = dir[1] * x + dir[2] * y + dir[3] * z
  end

  -- the colour of each triangle is fixed by its face normal and slot
  local bandsOf = {}
  local N = mesh.normals
  local nt = math.floor(#T / 3)
  local zb, col = {}, {}
  local n = W * H
  for i = 1, n do zb[i], col[i] = -1e30, nil end

  for t = 0, nt - 1 do
    local nx, ny, nz = N[3 * t + 1], N[3 * t + 2], N[3 * t + 3]
    if nx * dir[1] + ny * dir[2] + nz * dir[3] > 0.0005 then -- front faces only
      local a, b, c = T[3 * t + 1], T[3 * t + 2], T[3 * t + 3]
      local x0, y0, x1, y1, x2, y2 = sx[a], sy[a], sx[b], sy[b], sx[c], sy[c]
      local area = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
      if abs(area) >= 1e-6 then
        local slot = mesh.slots[t + 1]
        local bs = bandsOf[slot]
        if not bs then bs = bands(mesh.ramps[slot]); bandsOf[slot] = bs end
        local nl = (nx * light[1] + ny * light[2] + nz * light[3]) / sqrt(nx * nx + ny * ny + nz * nz + 1e-12)
        local band = max(0, min(16, floor((nl - 0.66) * 12.8 + 0.5) + 8))
        local cc = bs[band]
        local colour = { clamp8(cc[1]), clamp8(cc[2]), clamp8(cc[3]) }

        local z0, z1, z2 = sz[a], sz[b], sz[c]
        local minx = max(0, floor(min(x0, x1, x2)))
        local maxx = min(W - 1, math.ceil(max(x0, x1, x2)))
        local miny = max(0, floor(min(y0, y1, y2)))
        local maxy = min(H - 1, math.ceil(max(y0, y1, y2)))
        local inv = 1 / area
        -- barycentric weights of the pixel centre (px, py): w0, w1 and w2 = 1 - w0 - w1
        for y = miny, maxy do
          local py = y + 0.5
          local row = y * W
          for x = minx, maxx do
            local px = x + 0.5
            local w0 = ((x2 - x1) * (py - y1) - (y2 - y1) * (px - x1)) * inv
            local w1 = ((x0 - x2) * (py - y2) - (y0 - y2) * (px - x2)) * inv
            local w2 = 1 - w0 - w1
            if w0 >= -1e-4 and w1 >= -1e-4 and w2 >= -1e-4 then
              local z = w0 * z0 + w1 * z1 + w2 * z2
              local i = row + x + 1
              if z > zb[i] then
                zb[i] = z
                col[i] = colour
              end
            end
          end
        end
      end
    end
  end

  -- to bytes: covered pixels are opaque
  local rgba = {}
  for i = 1, n do
    local c = col[i]
    local o = 4 * (i - 1)
    if c then
      rgba[o + 1], rgba[o + 2], rgba[o + 3], rgba[o + 4] = c[1], c[2], c[3], 255
    else
      rgba[o + 1], rgba[o + 2], rgba[o + 3], rgba[o + 4] = 0, 0, 0, 0
    end
  end

  -- glows: over the picture, unless they face away or lie behind a surface (zbuf.go glows)
  for _, g in ipairs(mesh.glows or {}) do
    local gd = g.dir
    if gd[1] * dir[1] + gd[2] * dir[2] + gd[3] * dir[3] >= -0.3 then
      local at = g.at
      local x = cx + s * (right[1] * at[1] + right[2] * at[2] + right[3] * at[3])
      local y = cy - s * (up[1] * at[1] + up[2] * at[2] + up[3] * at[3])
      local z = dir[1] * at[1] + dir[2] * at[2] + dir[3] * at[3]
      local bx, by = floor(x), floor(y)
      if bx >= 0 and by >= 0 and bx < W and by < H and not (zb[by * W + bx + 1] > z + radius * 0.02) then
        local rad = max(1.5, g.r * s * 0.9)
        local c = g.colour
        for yy = floor(y - rad), floor(y + rad) do
          for xx = floor(x - rad), floor(x + rad) do
            if xx >= 0 and yy >= 0 and xx < W and yy < H then
              local dx, dy = xx + 0.5 - x, yy + 0.5 - y
              local d = sqrt(dx * dx + dy * dy) / rad
              if d < 1 then
                local r, gg, b, a
                if d < 0.28 then
                  local k = d / 0.28
                  r = 255 + (c[1] - 255) * k
                  gg = 255 + (c[2] - 255) * k
                  b = 255 + (c[3] - 255) * k
                  a = 1 - 0.05 * k
                else
                  r, gg, b = c[1], c[2], c[3]
                  a = 0.95 * (1 - (d - 0.28) / 0.72)
                end
                if a > 0 then
                  a = min(a, 1)
                  local o = 4 * (yy * W + xx)
                  local under = rgba[o + 4] / 255 * (1 - a)
                  local out = a + under
                  if out > 0 then
                    rgba[o + 1] = clamp8((r * a + rgba[o + 1] * under) / out)
                    rgba[o + 2] = clamp8((gg * a + rgba[o + 2] * under) / out)
                    rgba[o + 3] = clamp8((b * a + rgba[o + 3] * under) / out)
                  end
                  rgba[o + 4] = min(255, floor(out * 255 + 0.5))
                end
              end
            end
          end
        end
      end
    end
  end
  return { w = W, h = H, rgba = rgba }
end

return M
