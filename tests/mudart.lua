-- SPDX-License-Identifier: GPL-3.0-or-later
-- The compiled-art reader against the shared vectors (tests/vectors/mudart): a document and the changes made
-- to it, and the frame that must result. Any other reader of the format can be checked against the same files.
--   cd tools/luarun && go run . ../.. tests/mudart.lua          (--write rewrites the expected frames)

local ROOT = rawget(_G, "CAIRN_ROOT") or "."
local reader = dofile(ROOT .. "/src/mudart.lua") -- on its own: it needs nothing else of cairn
local json = dofile(ROOT .. "/src/json.lua")
local V = ROOT .. "/tests/vectors/mudart/"

local function read(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("*a")
  f:close()
  return s
end

local function same(a, b, path)
  if type(a) == "number" and type(b) == "number" then
    if math.abs(a - b) < 1e-6 then return true end
    return false, path .. ": " .. a .. " is not " .. b
  end
  if type(a) ~= "table" or type(b) ~= "table" then
    if a == b then return true end
    return false, path .. ": " .. tostring(a) .. " is not " .. tostring(b)
  end
  for k in pairs(a) do
    local ok, why = same(a[k], b[k], path .. "." .. tostring(k))
    if not ok then return false, why end
  end
  for k in pairs(b) do
    if a[k] == nil then return false, path .. "." .. tostring(k) .. " is missing" end
  end
  return true
end

local passed, failed = 0, 0
for name in read(V .. "index.txt"):gmatch("%S+") do
  local case = json.decode(read(V .. name .. ".json"))
  local frame = reader.frame(reader.read(case.mudart), case.state or {})
  local good, why = same(frame, case.expect or {}, name)
  if good then passed = passed + 1 else failed = failed + 1 print("FAIL " .. tostring(why)) end
end
-- The hand-made bridge fixture reads and draws, and bad documents are refused.
local bridge = reader.read(read(V .. "bridge.mudart"), json.decode)
local frame = reader.frame(bridge, {})
if #frame.layers > 20 and frame.boxes.textport then passed = passed + 1 else failed = failed + 1 print("FAIL bridge") end
for _, bad in ipairs({ "nonsense", "{}", '{"format":2}', '{"format":1,"viewBox":[0,0,0,0],"layers":[]}',
  '{"format":1,"viewBox":[0,0,1,1],"layers":[{"id":null,"svg":"x"}]}',
  '{"format":1,"viewBox":[0,0,1,1],"layers":[{"id":"a","box":[0,0,1,1]}]}',
  '{"format":1,"viewBox":[0,0,1,1],"layers":[{"id":"a","box":[0,0,1,1],"svg":"","parent":"b"},{"id":"b","box":[0,0,1,1],"svg":"","parent":"a"}]}' }) do
  if pcall(reader.read, bad, json.decode) then failed = failed + 1 print("FAIL accepted " .. bad) else passed = passed + 1 end
end
print(string.format("cairn mudart: %d passed, %d failed", passed, failed))
if failed > 0 then error("failures") end
