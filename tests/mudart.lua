-- SPDX-License-Identifier: GPL-3.0-or-later
-- The compiled-art reader against the shared vectors (tests/vectors/mudart): a document and the changes made
-- to it, and the frame that must result. Any other reader of the format can be checked against the same files.
--   cd tools/luarun && go run . ../.. tests/mudart.lua          (--write rewrites the 0.2 expected frames)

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

local rewrite = (arg and arg[1]) == "--write" or rawget(_G, "CAIRN_WRITE") ~= nil

-- JSON with sorted keys, fractions allowed.
local function pretty(v, pad)
  if v == json.null then return "null" end
  if type(v) == "number" then return string.format("%.14g", v) end
  if type(v) == "boolean" then return tostring(v) end
  if type(v) == "string" then
    return '"' .. v:gsub('[%c\\"]', function(c)
      if c == '"' or c == "\\" then return "\\" .. c end
      return string.format("\\u%04x", c:byte())
    end) .. '"'
  end
  local inner, out = pad .. " ", {}
  if #v > 0 then
    for i, x in ipairs(v) do out[i] = inner .. pretty(x, inner) end
    return "[\n" .. table.concat(out, ",\n") .. "\n" .. pad .. "]"
  end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  if #keys == 0 then return (pad:len() > 0 and "[]") or "{}" end
  table.sort(keys)
  for i, k in ipairs(keys) do out[i] = inner .. pretty(k, inner) .. ": " .. pretty(v[k], inner) end
  return "{\n" .. table.concat(out, ",\n") .. "\n" .. pad .. "}"
end

local passed, failed = 0, 0
-- index.txt holds the 0.1 cases, index-0.2.txt those of the additions.
local names = read(V .. "index.txt") .. read(V .. "index-0.2.txt") -- apart: gopher-lua cannot join them in the loop head
for name in string.gmatch(names, "%S+") do
  local case = json.decode(read(V .. name .. ".json"))
  local doc = reader.read(case.mudart)
  local frame = reader.frame(doc, case.state or {})
  if rewrite and read(V .. "index-0.2.txt"):find(name, 1, true) then
    case.expect = frame
    local f = assert(io.open(V .. name .. ".json", "wb"))
    f:write(pretty(case, "") .. "\n")
    f:close()
  end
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
