-- SPDX-License-Identifier: GPL-3.0-or-later
-- The standalone camera and magnification maths (src/mud3dcamera.lua) against the engine's vectors:
-- tests/vectors/camera/camera_vectors.json (ui/mud3d/testdata at 8994969) and magnify_vectors.json (at 183888a).
-- Tolerance: 1e-9 relative (or absolute 1e-9 near zero). Lua is double precision, so no looser bound is needed.
--   cd tools/luarun && GOWORK=off go run . <repo root> tests/camera.lua

local ROOT = rawget(_G, "CAMERA_ROOT") or rawget(_G, "CAIRN_ROOT") or "."
local cam = dofile(ROOT .. "/src/mud3dcamera.lua")
local json = dofile(ROOT .. "/src/json.lua")
local V = ROOT .. "/tests/vectors/camera/"

local function read(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("*a")
  f:close()
  return s
end

local TOL = 1e-9
local n, fails = 0, 0
local function check(ok, what)
  n = n + 1
  if not ok then
    fails = fails + 1
    print("FAIL " .. what)
  end
end

local function near(a, b)
  if a == nil or b == nil then return a == b end
  return math.abs(a - b) <= TOL * math.max(1, math.abs(b))
end

-- camera_for against the 28 rows
local rows = json.decode(read(V .. "camera_vectors.json"))
check(#rows == 28, "28 camera rows in the file (" .. #rows .. ")")
for i, r in ipairs(rows) do
  local own = { bearing = r.own[1], mark = r.own[2], roll = r.own[3] }
  local target = { bearing = r.target[1], mark = r.target[2], size_m = r.target[3] }
  local v = cam.camera_for(r.mode, own, target)
  local label = "camera_for " .. i .. " " .. r.mode
  if not r.ok then
    check(v == nil, label .. ": free keeps the orbit")
  else
    check(v ~= nil, label .. ": a view")
    if v then
      check(near(v.bearing, r.view[1]), label .. " bearing " .. tostring(v.bearing) .. " vs " .. r.view[1])
      check(near(v.mark, r.view[2]), label .. " mark " .. tostring(v.mark) .. " vs " .. r.view[2])
      check(near(v.roll, r.view[3]), label .. " roll")
      check(near(v.frame_m, r.view[4]), label .. " frame_m")
      check(near(v.fov_h, r.view[5]), label .. " fov_h")
    end
  end
end

-- magnify: MagFov, AutoMag (the engine's steps), ApparentPx (null is math.huge)
local mag = json.decode(read(V .. "magnify_vectors.json"))
for _, c in ipairs(mag.mag_fov) do
  check(near(cam.mag_fov(c.base, c.mag), c.fov), "mag_fov " .. c.base .. " " .. c.mag)
end
for i, c in ipairs(mag.auto_mag) do
  check(cam.auto_mag(c.size, c.distance, c.want, nil, c.current) == c.mag,
    "auto_mag " .. i .. " (size " .. c.size .. ", distance " .. c.distance .. ", current " .. c.current .. ")")
end
for i, c in ipairs(mag.apparent_px) do
  local got = cam.apparent_px(c.w, c.size, c.distance, c.fov)
  if c.px == nil then
    check(got == math.huge, "apparent_px " .. i .. " is math.huge where the file has null")
  else
    check(near(got, c.px), "apparent_px " .. i)
  end
end

-- the switch: when the engine answers, its answer is used and nothing else is called
local asked = {}
cam.bind({ mag_fov = function(b, m) asked[#asked + 1] = "mag_fov"; return 42 end })
check(cam.bound() and cam.mag_fov(90, 2) == 42 and asked[1] == "mag_fov", "bound: the engine answers")
cam.bind(nil)
check(not cam.bound() and near(cam.mag_fov(90, 2), 53.13010235415598), "unbound: the local formula answers")
-- a source given as a function is asked at each call
local current = nil
cam.bind(function() return current end)
check(not cam.bound(), "a function source with nothing yet is unbound")
current = { mag_fov = function() return 7 end }
check(cam.bound() and cam.mag_fov(90, 2) == 7, "a function source answers once it has a table")
cam.bind(nil)

print(string.format("camera: %d checks, %d failed", n, fails))
if fails > 0 then error("camera tests failed") end
