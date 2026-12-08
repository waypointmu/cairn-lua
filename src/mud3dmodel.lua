-- SPDX-License-Identifier: GPL-3.0-or-later
-- mud3dmodel: reads a .mud3d model (experimental; not part of any package standard) into flat arrays.
--
-- A model file is untrusted input. Everything in it is checked and bounded here, nothing in it is run, and the only
-- text from it that reaches a drawing is a colour that matched #rrggbb. The result is never written to again.
-- Pure: it needs cairn.json and the standard string and math libraries.

local json = require("cairn.json")

local M = {}

local byte, find, format = string.byte, string.find, string.format
local floor, sqrt, abs, max, min = math.floor, math.sqrt, math.abs, math.max, math.min

--- The largest model this reader takes.
M.LIMITS = {
  bytes = 1048576, vertices = 20000, normals = 12000, faces = 12000, corners = 100000, sides = 64,
  nodes = 24000, parts = 512, glows = 512, slots = 64, palettes = 16, name = 64,
}
local L = M.LIMITS

--- A content hash: two 31-bit polynomial hashes over three bytes at a time, and the length. It tells models apart
--- for the cache; it is not a security check.
--- @param s string The bytes.
--- @return string Such as "1a2b3c4d5e6f7081-195313".
function M.hash(s)
  local a, b, n = 7, 11, #s
  for i = 1, n, 12 do
    local c1, c2, c3, c4, c5, c6, c7, c8, c9, c10, c11, c12 = byte(s, i, i + 11)
    local w = c1 * 65536 + (c2 or 0) * 256 + (c3 or 0)
    a, b = (a * 1000003 + w) % 2147483647, (b * 65599 + w) % 2147483629
    w = (c4 or 0) * 65536 + (c5 or 0) * 256 + (c6 or 0)
    a, b = (a * 1000003 + w) % 2147483647, (b * 65599 + w) % 2147483629
    w = (c7 or 0) * 65536 + (c8 or 0) * 256 + (c9 or 0)
    a, b = (a * 1000003 + w) % 2147483647, (b * 65599 + w) % 2147483629
    w = (c10 or 0) * 65536 + (c11 or 0) * 256 + (c12 or 0)
    a, b = (a * 1000003 + w) % 2147483647, (b * 65599 + w) % 2147483629
  end
  return format("%08x%08x-%d", a, b, n)
end

local function bad(what) error("mud3d: " .. what, 0) end

local function number(v, low, high, what)
  if type(v) ~= "number" or not (v >= low and v <= high) then bad(what) end
  return v
end

local function integer(v, low, high, what)
  if type(v) ~= "number" or not (v >= low and v <= high) or v ~= floor(v) then bad(what) end
  return v
end

local function list(v, low, high, what)
  if type(v) ~= "table" then bad(what) end
  local n = #v
  if n < low or n > high or (n == 0 and next(v) ~= nil) then bad(what) end
  return n
end

local function isColour(c) return type(c) == "string" and find(c, "^#%x%x%x%x%x%x$") ~= nil end
local function isName(k) return type(k) == "string" and #k <= L.name and find(k, "^[a-z_][a-z0-9_]*$") ~= nil end

local function ramp(v)
  if type(v) ~= "table" or #v < 3 or #v > 4 then return nil end
  for i = 1, #v do
    if not isColour(v[i]) then return nil end
  end
  local r = {}
  for i = 1, 3 do
    r[i] = { tonumber(v[i]:sub(2, 3), 16), tonumber(v[i]:sub(4, 5), 16), tonumber(v[i]:sub(6, 7), 16) }
  end
  r.rim = (v[4] or v[1]):lower()
  return r
end

local function glowColour(c)
  if isColour(c) then return c:lower() end
  if type(c) == "string" and c:sub(1, 1) == "@" and isName(c:sub(2)) then return c end
  return nil
end

--- Reads and checks a model a little at a time. The text is read as JSON in steps and then checked and laid out
--- in flat arrays, also in steps, so that a large file never holds the client for long. (Coroutines cannot be
--- used for this: on WaypointMU one cannot be carried from one timer to the next.)
--- @param text string The file's content.
--- @return function `step(units)` does about `units` items of work and returns true and the model when done, else
--- false. It raises a string starting "mud3d:" for anything that is not a model within the limits.
function M.reading(text)
  if type(text) ~= "string" or #text > L.bytes then bad("the file is too large") end
  local tasks = {}
  local function once(fn) tasks[#tasks + 1] = { fn = fn } end
  local function each(count, fn) tasks[#tasks + 1] = { count = count, fn = fn } end

  local order = {}
  local decode = json.steps(text, order)
  local d, q, m
  local nv, nn, nf, nt, nparts, nglows
  local vx, vy, vz, normals = {}, {}, {}, {}
  local mx, my, mz = 0, 0, 0
  local slotNames, slots, palettes, paletteNames = nil, {}, {}, {}
  local partZone, zones, zoneAt = {}, {}, {}
  local glowRadius, glowColours = {}, {}
  local fzone, fslot, fn, fk, fat, farea = {}, {}, {}, {}, {}, {}
  local corner, code, used = {}, {}, 0
  local first, count, plane, front, back = {}, {}, {}, {}, {}
  local waiting, face = {}, 0

  once(function()
    if type(d) ~= "table" or d.mud3d ~= 1 then bad("not a version 1 model") end
    q = number(d.q, 1, 10000, "bad q")
    m = { name = "model", faction = nil }
    if type(d.name) == "string" then m.name = d.name:sub(1, L.name) end
    m.title = m.name
    if type(d.title) == "string" then m.title = d.title:sub(1, 200) end
    nv = list(d.v, 3, 3 * L.vertices, "bad vertices")
    if nv % 3 ~= 0 then bad("bad vertices") end
    nv = nv / 3
  end)
  each(function() return nv end, function(i)
    local x = integer(d.v[3 * i - 2], -1e7, 1e7, "bad vertex") / q
    local y = integer(d.v[3 * i - 1], -1e7, 1e7, "bad vertex") / q
    local z = integer(d.v[3 * i], -1e7, 1e7, "bad vertex") / q
    vx[i], vy[i], vz[i] = x, y, z
    mx, my, mz = max(mx, abs(x)), max(my, abs(y)), max(mz, abs(z))
  end)
  once(function()
    nn = list(d.n, 3, 3 * L.normals, "bad normals")
    if nn % 3 ~= 0 then bad("bad normals") end
    nn = nn / 3
  end)
  each(function() return 3 * nn end, function(i) normals[i] = integer(d.n[i], -2000, 2000, "bad normal") / 1000 end)

  once(function()
    slotNames = type(d.slots) == "table" and order[d.slots] or nil
    if not slotNames or #slotNames == 0 or #slotNames > L.slots then bad("bad slots") end
    for i, name in ipairs(slotNames) do
      slots[i] = isName(name) and ramp(d.slots[name]) or nil
      if not slots[i] then bad("bad slot") end
    end

    if d.palettes ~= nil then
      if type(d.palettes) ~= "table" or #(order[d.palettes] or {}) > L.palettes or d.palettes[1] ~= nil then bad("bad palettes") end
      for _, id in ipairs(order[d.palettes] or {}) do
        local from = d.palettes[id]
        if not isName(id) or type(from) ~= "table" or #(order[from] or {}) > L.slots then bad("bad palette") end
        local out = {}
        for _, k in ipairs(order[from] or {}) do
          local v = from[k]
          local value = ramp(v) or glowColour(v)
          if not isName(k) or not value then bad("bad palette entry") end
          out[k] = value
        end
        palettes[id] = out
        paletteNames[#paletteNames + 1] = id
      end
    end
    table.sort(paletteNames)
    if type(d.faction) == "string" and palettes[d.faction] then m.faction = d.faction end

    nparts = list(d.parts, 1, L.parts, "bad parts")
    for i = 1, nparts do
      local p = d.parts[i]
      local zone = type(p) == "table" and p[2] or nil
      if type(zone) ~= "string" or #zone > L.name or not find(zone, "^[A-Za-z0-9_%.%-]+$") then bad("bad part") end
      if not zoneAt[zone] then
        zoneAt[zone] = true
        zones[#zones + 1] = zone
      end
      partZone[i] = zone
    end
    table.sort(zones)

    nglows = 0
    if d.glows ~= nil then nglows = list(d.glows, 0, L.glows, "bad glows") end
    for i = 1, nglows do
      local g = d.glows[i]
      if type(g) ~= "table" then bad("bad glow") end
      glowRadius[i] = number(g[1], 0, 10000, "bad glow")
      glowColours[i] = glowColour(g[2])
      if not glowColours[i] then bad("bad glow") end
    end
    nf = list(d.f, 1, L.faces, "bad faces")
  end)

  -- Faces: part, colour slot (or glow), normal, number of corners; then where its corners start in `corner` and
  -- `code`. `area` is its size in model units, for skipping what is too small to see.
  each(function() return nf end, function(i)
    local f = d.f[i]
    if type(f) ~= "table" or #f < 5 then bad("bad face") end
    local part = integer(f[1], 0, nparts - 1, "face part out of range")
    local normal = integer(f[3], 0, nn - 1, "face normal out of range")
    local k = integer(f[4], 0, L.sides, "bad face size")
    fzone[i], fn[i], fk[i], fat[i], farea[i] = partZone[part + 1], normal * 3, k, used, 0
    if k == 0 then
      fslot[i] = integer(f[2], 0, nglows - 1, "glow out of range") + 1
      if #f ~= 5 then bad("bad glow face") end
      corner[used + 1] = integer(f[5], 0, nv - 1, "vertex out of range") + 1
      code[used + 1] = 0
      used = used + 1
    else
      -- The builder leaves a few faces of one or two corners (slivers); they are taken and draw as nothing much.
      if #f ~= 4 + 2 * k then bad("bad face length") end
      fslot[i] = integer(f[2], 0, #slots - 1, "slot out of range") + 1
      if used + k > L.corners then bad("too many corners") end
      for j = 1, k do
        corner[used + j] = integer(f[4 + j], 0, nv - 1, "vertex out of range") + 1
        local c = integer(f[4 + k + j], -(nn + 9), nn, "edge code out of range")
        code[used + j] = c
      end
      local ax, ay, az = 0, 0, 0
      for j = 1, k do
        local a, b = corner[used + j], corner[used + j % k + 1]
        ax = ax + (vy[a] - vy[b]) * (vz[a] + vz[b])
        ay = ay + (vz[a] - vz[b]) * (vx[a] + vx[b])
        az = az + (vx[a] - vx[b]) * (vy[a] + vy[b])
      end
      farea[i] = sqrt(ax * ax + ay * ay + az * az) / 2
      used = used + k
    end
  end)

  -- The BSP tree, from its preorder form. 0 in front or back is "no child".
  once(function()
    nt = list(d.bsp, 2, 2 * L.nodes, "bad bsp")
    if nt % 2 ~= 0 then bad("bad bsp") end
    nt = nt / 2
  end)
  each(function() return nt end, function(i)
    if i > 1 then
      local slot = table.remove(waiting)
      if not slot then bad("bad bsp") end
      if slot > 0 then front[slot] = i else back[-slot] = i end
    end
    local items = integer(d.bsp[2 * i - 1], -nn, nf, "bad bsp node")
    local children = integer(d.bsp[2 * i], 0, 3, "bad bsp node")
    first[i], count[i], plane[i], front[i], back[i] = face + 1, max(0, items), -1, 0, 0
    face = face + count[i]
    if face > nf then bad("bsp does not match the faces") end
    if items < 0 then
      plane[i] = (-items - 1) * 3
    elseif children > 0 and count[i] > 0 and fk[first[i]] > 0 then
      plane[i] = fn[first[i]]
    end
    if children >= 2 then waiting[#waiting + 1] = -i end
    if children % 2 == 1 then waiting[#waiting + 1] = i end
  end)
  once(function()
    if face ~= nf or #waiting > 0 then bad("bsp does not match the faces") end

    local radius = 0
    if d.radius ~= nil then radius = number(d.radius, 0, 1e7, "bad radius") end
    if radius == 0 then radius = sqrt(mx * mx + my * my + mz * mz) end
    if radius == 0 then radius = 1 end
    m.radius = radius
    -- Long flat ships may use a wide frame's width; round or tall things must fit its height.
    m.aspect = 1
    if not (min(mx, my) > 0.75 * radius or mz > 0.5 * radius) then
      m.aspect = min(1.5, max(1, radius / max(min(mx, my), mz * 1.3, 1)))
    end
    m.lineWidth = 0.8
    if d.line_width ~= nil then m.lineWidth = number(d.line_width, 0, 10, "bad line_width") end
    if m.lineWidth == 0 then m.lineWidth = 0.8 end
    if d.halo ~= nil then
      if type(d.halo) ~= "table" or not isColour(d.halo[2]) then bad("bad halo") end
      m.halo = { number(d.halo[1], 0, 1e7, "bad halo"), d.halo[2]:lower() }
    end
    m.view = { 35, 28 }
    if type(d.view) == "table" and type(d.view[1]) == "number" and type(d.view[2]) == "number" then
      m.view = { number(d.view[1], -360, 360, "bad view"), number(d.view[2], -90, 90, "bad view") }
    end

    m.vx, m.vy, m.vz, m.normals = vx, vy, vz, normals
    m.slotNames, m.slots, m.palettes, m.paletteNames, m.zones = slotNames, slots, palettes, paletteNames, zones
    m.glowRadius, m.glowColours = glowRadius, glowColours
    m.faces, m.fzone, m.fslot, m.fn, m.fk, m.fat, m.farea, m.corner, m.code = nf, fzone, fslot, fn, fk, fat, farea, corner, code
    m.first, m.count, m.plane, m.front, m.back = first, count, plane, front, back
    m.vertices = nv
  end)

  local at, i, read = 1, 0, false
  return function(units)
    if not read then
      local ok, finished, value = pcall(decode, units)
      if not ok then bad("not JSON") end
      if finished then
        d, read = value, true
      end
      return false
    end
    while units > 0 do
      local task = tasks[at]
      if not task then return true, m end
      if task.count then
        local n = task.count()
        while units > 0 and i < n do
          i = i + 1
          units = units - 1
          task.fn(i)
        end
        if i >= n then
          at, i = at + 1, 0
        end
      else
        task.fn()
        units = units - 1
        at = at + 1
      end
    end
    if not tasks[at] then return true, m end
    return false
  end
end

--- Reads and checks a model in one go.
--- @param text string The file's content.
--- @return table The model: flat geometry arrays, colours, zones and the BSP tree.
--- @raise A string starting "mud3d:" for anything that is not a model within the limits.
function M.parse(text)
  local step = M.reading(text)
  while true do
    local done, m = step(100000)
    if done then return m end
  end
end

return M
