-- SPDX-License-Identifier: GPL-3.0-or-later
-- A small JSON decoder and canonical encoder for the tests only (the library has its own, src/json.lua).
-- null decodes to nil, so a key whose value is null is absent, as it is in the Lua form of a compiled layout.
-- Arrays are 1-based sequences; objects are tables with string keys.

local M = {}

-- The key order of every object decoded, as a weak side table: order[obj] = { key, ... } (a Lua table has none).
M.order = setmetatable({}, { __mode = "k" })

-- table.concat that survives gopher-lua's register limit: long lists are joined in slices of 200.
local function concatAll(t)
  while #t > 200 do
    local nxt = {}
    for i = 1, #t, 200 do nxt[#nxt + 1] = table.concat(t, "", i, math.min(i + 199, #t)) end
    t = nxt
  end
  return table.concat(t)
end

local function utf8char(cp)
  if cp < 0x80 then return string.char(cp) end
  if cp < 0x800 then return string.char(0xC0 + math.floor(cp / 64), 0x80 + cp % 64) end
  if cp < 0x10000 then
    return string.char(0xE0 + math.floor(cp / 4096), 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
  end
  return string.char(0xF0 + math.floor(cp / 262144), 0x80 + math.floor(cp / 4096) % 64, 0x80 + math.floor(cp / 64) % 64, 0x80 + cp % 64)
end

function M.decode(s)
  local i = 1
  local function ws()
    i = string.find(s, "[^ \t\r\n]", i) or (#s + 1)
  end
  local value
  local function str()
    local out = {}
    i = i + 1
    while true do
      local j = string.find(s, '["\\]', i)
      if not j then error("json: unterminated string") end
      out[#out + 1] = string.sub(s, i, j - 1)
      local c = string.sub(s, j, j)
      if c == '"' then
        i = j + 1
        return concatAll(out)
      end
      local e = string.sub(s, j + 1, j + 1)
      i = j + 2
      if e == "n" then out[#out + 1] = "\n"
      elseif e == "t" then out[#out + 1] = "\t"
      elseif e == "r" then out[#out + 1] = "\r"
      elseif e == "b" then out[#out + 1] = "\b"
      elseif e == "f" then out[#out + 1] = "\f"
      elseif e == "u" then
        local cp = tonumber(string.sub(s, i, i + 3), 16)
        i = i + 4
        if cp >= 0xD800 and cp <= 0xDBFF and string.sub(s, i, i + 1) == "\\u" then
          local lo = tonumber(string.sub(s, i + 2, i + 5), 16)
          cp = 0x10000 + (cp - 0xD800) * 1024 + (lo - 0xDC00)
          i = i + 6
        end
        out[#out + 1] = utf8char(cp)
      else out[#out + 1] = e end
    end
  end
  function value()
    ws()
    local c = string.sub(s, i, i)
    if c == "{" then
      local o = {}
      local keys = {}
      M.order[o] = keys
      i = i + 1
      ws()
      if string.sub(s, i, i) == "}" then i = i + 1 return o end
      while true do
        ws()
        local k = str()
        ws()
        i = i + 1 -- :
        keys[#keys + 1] = k
        o[k] = value()
        ws()
        local d = string.sub(s, i, i)
        i = i + 1
        if d == "}" then return o end
      end
    elseif c == "[" then
      local a = {}
      local n = 0
      i = i + 1
      ws()
      if string.sub(s, i, i) == "]" then i = i + 1 return a end
      while true do
        n = n + 1
        a[n] = value()
        ws()
        local d = string.sub(s, i, i)
        i = i + 1
        if d == "]" then return a end
      end
    elseif c == '"' then
      return str()
    elseif string.sub(s, i, i + 3) == "true" then i = i + 4 return true
    elseif string.sub(s, i, i + 4) == "false" then i = i + 5 return false
    elseif string.sub(s, i, i + 3) == "null" then i = i + 4 return nil
    else
      local num = string.match(s, "^-?%d+%.?%d*[eE]?[+-]?%d*", i)
      if not num or num == "" then error("json: bad value at " .. i) end
      i = i + #num
      return tonumber(num)
    end
  end
  local v = value()
  return v
end

-- Canonical text of a value (sorted keys), for messages and comparisons.
function M.encode(v)
  local t = type(v)
  if t == "table" then
    local isArr = #v > 0 and next(v, #v) == nil
    if next(v) == nil then return "{}" end
    local parts = {}
    if isArr then
      for _, x in ipairs(v) do parts[#parts + 1] = M.encode(x) end
      return "[" .. table.concat(parts, ",") .. "]"
    end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    for _, k in ipairs(keys) do
      local x = v[k]
      if x == nil then x = v[tonumber(k)] end
      parts[#parts + 1] = string.format("%q", k) .. ":" .. M.encode(x)
    end
    return "{" .. table.concat(parts, ",") .. "}"
  elseif t == "string" then
    return string.format("%q", v)
  end
  return tostring(v)
end

-- Deep equality; returns true, or false and a path to the first difference.
function M.equal(a, b, path)
  path = path or "$"
  if type(a) ~= type(b) then return false, path .. ": " .. type(a) .. " vs " .. type(b) end
  if type(a) ~= "table" then
    if a == b then return true end
    return false, path .. ": " .. tostring(a) .. " vs " .. tostring(b)
  end
  for k, v in pairs(a) do
    local ok, why = M.equal(v, b[k], path .. "." .. tostring(k))
    if not ok then return false, why end
  end
  for k in pairs(b) do
    if a[k] == nil then return false, path .. "." .. tostring(k) .. ": missing on the left" end
  end
  return true
end

function M.readfile(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("*a")
  f:close()
  return s
end

-- The sorted list of *.json files of a directory, by running `ls` is not portable; the vector sets
-- ship an index file (index.txt, one name per line) written by tools/sync_vectors.sh.
function M.vectorFiles(dir)
  local out = {}
  for line in string.gmatch(M.readfile(dir .. "/index.txt"), "[^\r\n]+") do out[#out + 1] = line end
  return out
end

return M
