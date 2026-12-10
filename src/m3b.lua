-- SPDX-License-Identifier: GPL-3.0-or-later
-- m3b: reads the 3D model container (<name>.m3b, gmcpkg mud3de/M3B.md): the recipe, baked views, a thumbnail, maps.
--
-- Self-contained, plain Lua 5.1: it needs no other part of cairn and no bit library. It draws nothing. A client
-- without 3D asks for the view nearest a heading and elevation and gives its art to mudart; with no view it
-- shows `alt` and the thumbnail. The recipe is returned as it is, for a client that can draw it.
--
-- What it checks: the header, the manifest's CRC-32, every section's bounds, codec and size, the limits. What
-- it does not check unless asked (`verify = true`): the SHA-256 of the file and of each section. Plain Lua has no
-- fast bit operations, so hashing costs seconds for a large file; a host that installed the file from a signed
-- package has checked it already. Every refusal is an error string starting "m3b: ".
-- Unknown manifest fields and unknown kinds of section are ignored (the format will grow).

local M = {}

M.VERSION = 1
--- Limits, as the reference reader's.
M.MAX_BYTES, M.MAX_MANIFEST, M.MAX_SECTIONS, M.MAX_SECTION = 16 * 1048576, 256 * 1024, 256, 8 * 1048576
M.MAX_VIEWS, M.MAX_MAPS = 64, 64

local HEADER = 20 -- magic 8, version 2, flags 2, manifest length 4, manifest CRC-32 4
local MAGIC = "\137M3E\r\n\26\n"

local floor, byte, char, sub = math.floor, string.byte, string.char, string.sub
local unpack = table.unpack or unpack

local function fail(why) error("m3b: " .. why, 0) end

-- 32-bit logic -----------------------------------------------------------------------------------------------
-- Native operators or a library when there are some; else tables of 8-bit results.

local xor32, and32

do
  local native
  local lib = rawget(_G, "bit32")
  if lib and lib.bxor then
    native = { function(a, b) return lib.bxor(a, b) end, function(a, b) return lib.band(a, b) end }
  else
    local ok, bit = pcall(require, "bit")
    if ok and type(bit) == "table" and bit.bxor then
      native = {
        function(a, b) return bit.bxor(a, b) % 4294967296 end,
        function(a, b) return bit.band(a, b) % 4294967296 end,
      }
    end
  end
  if native then
    xor32, and32 = native[1], native[2]
  else
    local X, A
    local function build()
      X, A = {}, {}
      local nx, na = {}, {}
      for a = 0, 15 do
        for b = 0, 15 do
          local x, n, p, aa, bb = 0, 0, 1, a, b
          for _ = 1, 4 do
            local ba, bb2 = aa % 2, bb % 2
            if ba ~= bb2 then x = x + p end
            if ba == 1 and bb2 == 1 then n = n + p end
            aa, bb, p = (aa - ba) / 2, (bb - bb2) / 2, p * 2
          end
          nx[a * 16 + b], na[a * 16 + b] = x, n
        end
      end
      for a = 0, 255 do
        local ah, al = floor(a / 16), a % 16
        for b = 0, 255 do
          local bh, bl = floor(b / 16), b % 16
          X[a * 256 + b] = nx[ah * 16 + bh] * 16 + nx[al * 16 + bl]
          A[a * 256 + b] = na[ah * 16 + bh] * 16 + na[al * 16 + bl]
        end
      end
    end
    local function op(T)
      return function(a, b)
        if not X then build() end
        local t = T == "x" and X or A
        local a0, b0 = a % 256, b % 256
        a, b = (a - a0) / 256, (b - b0) / 256
        local a1, b1 = a % 256, b % 256
        a, b = (a - a1) / 256, (b - b1) / 256
        local a2, b2 = a % 256, b % 256
        local a3, b3 = (a - a2) / 256, (b - b2) / 256
        return t[a0 * 256 + b0] + 256 * t[a1 * 256 + b1] + 65536 * t[a2 * 256 + b2] + 16777216 * t[a3 * 256 + b3]
      end
    end
    xor32, and32 = op("x"), op("a")
  end
end

-- CRC-32 (IEEE) ---------------------------------------------------------------------------------------------
local crcTable
local function crc32(s)
  if not crcTable then
    crcTable = {}
    for i = 0, 255 do
      local c = i
      for _ = 1, 8 do
        if c % 2 == 1 then c = xor32(floor(c / 2), 0xEDB88320) else c = floor(c / 2) end
      end
      crcTable[i] = c
    end
  end
  local crc = 0xFFFFFFFF
  for i = 1, #s do
    crc = xor32(crcTable[xor32(crc % 256, byte(s, i))], floor(crc / 256))
  end
  return xor32(crc, 0xFFFFFFFF)
end
M.crc32 = crc32

-- SHA-256 -------------------------------------------------------------------------------------------------
local K = {
  0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
  0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
  0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
  0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
  0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
  0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
  0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
  0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
}

local function rotr(x, n) return floor(x / 2 ^ n) + (x % 2 ^ n) * 2 ^ (32 - n) end

--- The SHA-256 of a string as 64 lower-case hex digits.
function M.sha256(s)
  local h = { 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 }
  local n = #s
  local pad = "\128" .. string.rep("\0", (55 - n) % 64)
  local bits = n * 8
  local len = {}
  for i = 8, 1, -1 do len[i] = char(bits % 256); bits = floor(bits / 256) end
  s = s .. pad .. table.concat(len)
  local w = {}
  for blk = 1, #s, 64 do
    for i = 0, 15 do
      local a, b, c, d = byte(s, blk + 4 * i, blk + 4 * i + 3)
      w[i] = ((a * 256 + b) * 256 + c) * 256 + d
    end
    for i = 16, 63 do
      local x, y = w[i - 15], w[i - 2]
      local s0 = xor32(xor32(rotr(x, 7), rotr(x, 18)), floor(x / 8))
      local s1 = xor32(xor32(rotr(y, 17), rotr(y, 19)), floor(y / 1024))
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) % 4294967296
    end
    local a, b, c, d, e, f, g, hh = h[1], h[2], h[3], h[4], h[5], h[6], h[7], h[8]
    for i = 0, 63 do
      local S1 = xor32(xor32(rotr(e, 6), rotr(e, 11)), rotr(e, 25))
      local ch = xor32(g, and32(e, xor32(f, g)))
      local t1 = (hh + S1 + ch + K[i + 1] + w[i]) % 4294967296
      local S0 = xor32(xor32(rotr(a, 2), rotr(a, 13)), rotr(a, 22))
      local maj = xor32(and32(a, b), and32(c, xor32(a, b)))
      local t2 = (S0 + maj) % 4294967296
      hh, g, f, e, d, c, b, a = g, f, e, (d + t1) % 4294967296, c, b, a, (t1 + t2) % 4294967296
    end
    h[1], h[2], h[3], h[4] = (h[1] + a) % 4294967296, (h[2] + b) % 4294967296, (h[3] + c) % 4294967296, (h[4] + d) % 4294967296
    h[5], h[6], h[7], h[8] = (h[5] + e) % 4294967296, (h[6] + f) % 4294967296, (h[7] + g) % 4294967296, (h[8] + hh) % 4294967296
  end
  local out = {}
  for i = 1, 8 do out[i] = string.format("%08x", h[i]) end
  return table.concat(out)
end

-- inflate (RFC 1950 and 1951) -------------------------------------------------------------------------------
local P2 = {}
for i = 0, 32 do P2[i] = 2 ^ i end

local LBASE = { 3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258 }
local LEXT = { 0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0 }
local DBASE = { 1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577 }
local DEXT = { 0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13 }
local ORDER = { 16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15 }

local function bits(st, n)
  local v, c = st.buf, st.cnt
  while c < n do
    local b = byte(st.s, st.pos)
    if not b then fail("a compressed section ends too soon") end
    st.pos = st.pos + 1
    v = v + b * P2[c]
    c = c + 8
  end
  local m = P2[n]
  local r = v % m
  st.buf, st.cnt = (v - r) / m, c - n
  return r
end

-- A canonical Huffman code from the lengths of its symbols (puff's way).
local function huffman(lengths, n)
  local count, offs, symbol = {}, {}, {}
  for l = 0, 15 do count[l] = 0 end
  for i = 0, n - 1 do count[lengths[i]] = count[lengths[i]] + 1 end
  local left = 1
  for l = 1, 15 do
    left = left * 2 - count[l]
    if left < 0 then fail("a compressed section has a bad code") end
  end
  offs[1] = 0
  for l = 1, 14 do offs[l + 1] = offs[l] + count[l] end
  for i = 0, n - 1 do
    local l = lengths[i]
    if l ~= 0 then symbol[offs[l]] = i; offs[l] = offs[l] + 1 end
  end
  return { count = count, symbol = symbol }
end

local function decode(st, h)
  local code, first, index = 0, 0, 0
  for l = 1, 15 do
    code = code + bits(st, 1)
    local count = h.count[l]
    if code - count < first then return h.symbol[index + (code - first)] end
    index, first = index + count, (first + count) * 2
    code = code * 2
  end
  fail("a compressed section has a bad code")
end

local fixedL, fixedD
local function fixed()
  if not fixedL then
    local l = {}
    for i = 0, 143 do l[i] = 8 end
    for i = 144, 255 do l[i] = 9 end
    for i = 256, 279 do l[i] = 7 end
    for i = 280, 287 do l[i] = 8 end
    fixedL = huffman(l, 288)
    local d = {}
    for i = 0, 29 do d[i] = 5 end
    fixedD = huffman(d, 30)
  end
  return fixedL, fixedD
end

local function codes(st, out, lc, dc, max)
  local n = #out
  while true do
    local sym = decode(st, lc)
    if sym < 256 then
      n = n + 1
      if n > max then fail("a compressed section is longer than it says") end
      out[n] = sym
    elseif sym == 256 then
      return
    else
      sym = sym - 257
      if sym > 28 then fail("a compressed section has a bad length") end
      local len = LBASE[sym + 1] + bits(st, LEXT[sym + 1])
      local ds = decode(st, dc)
      if ds > 29 then fail("a compressed section has a bad distance") end
      local dist = DBASE[ds + 1] + bits(st, DEXT[ds + 1])
      if dist > n then fail("a compressed section reaches back too far") end
      if n + len > max then fail("a compressed section is longer than it says") end
      for i = 1, len do out[n + i] = out[n + i - dist] end
      n = n + len
    end
  end
end

--- Inflates zlib data. `max` is the size it may not pass. Raises "m3b: ..." for bad data.
function M.inflate(s, max)
  max = max or M.MAX_SECTION
  local b1, b2 = byte(s, 1, 2)
  if not b2 or b1 % 16 ~= 8 or (b1 * 256 + b2) % 31 ~= 0 or b2 >= 32 and floor(b2 / 32) % 2 == 1 then
    fail("a compressed section is not zlib data")
  end
  local st, out = { s = s, pos = 3, buf = 0, cnt = 0 }, {}
  repeat
    local last, kind = bits(st, 1), bits(st, 2)
    if kind == 0 then
      st.buf, st.cnt = 0, 0
      local a, b, c, d = byte(s, st.pos, st.pos + 3)
      if not d or a + b * 256 ~= 65535 - (c + d * 256) then fail("a compressed section has a bad stored block") end
      local len = a + b * 256
      st.pos = st.pos + 4
      if st.pos + len - 1 > #s then fail("a compressed section ends too soon") end
      if #out + len > max then fail("a compressed section is longer than it says") end
      local n = #out
      for i = 1, len do out[n + i] = byte(s, st.pos + i - 1) end
      st.pos = st.pos + len
    elseif kind == 1 then
      local lc, dc = fixed()
      codes(st, out, lc, dc, max)
    elseif kind == 2 then
      local nlen, ndist, ncode = bits(st, 5) + 257, bits(st, 5) + 1, bits(st, 4) + 4
      if nlen > 286 or ndist > 30 then fail("a compressed section has a bad table") end
      local lengths = {}
      for i = 0, 18 do lengths[i] = 0 end
      for i = 1, ncode do lengths[ORDER[i]] = bits(st, 3) end
      local lencode = huffman(lengths, 19)
      local index = 0
      lengths = {}
      while index < nlen + ndist do
        local sym = decode(st, lencode)
        if sym < 16 then
          lengths[index] = sym
          index = index + 1
        else
          local len, rep = 0, 0
          if sym == 16 then
            if index == 0 then fail("a compressed section has a bad table") end
            len, rep = lengths[index - 1], 3 + bits(st, 2)
          elseif sym == 17 then
            rep = 3 + bits(st, 3)
          else
            rep = 11 + bits(st, 7)
          end
          if index + rep > nlen + ndist then fail("a compressed section has a bad table") end
          for _ = 1, rep do lengths[index] = len; index = index + 1 end
        end
      end
      if lengths[256] == 0 then fail("a compressed section has a bad table") end
      local ll, dl = {}, {}
      for i = 0, nlen - 1 do ll[i] = lengths[i] end
      for i = 0, ndist - 1 do dl[i] = lengths[nlen + i] end
      codes(st, out, huffman(ll, nlen), huffman(dl, ndist), max)
    else
      fail("a compressed section has a bad block")
    end
  until last == 1
  local parts = {}
  for i = 1, #out, 4096 do parts[#parts + 1] = char(unpack(out, i, math.min(i + 4095, #out))) end
  return table.concat(parts)
end

-- The container -----------------------------------------------------------------------------------------------
local function u16(s, i) local a, b = byte(s, i, i + 1); return a + b * 256 end
local function u32(s, i) local a, b, c, d = byte(s, i, i + 3); return ((d * 256 + c) * 256 + b) * 256 + a end

local File = {}
File.__index = File

--- True when `s` starts as a .m3b does.
function M.is_container(s) return type(s) == "string" and sub(s, 1, 8) == MAGIC end

--- Reads a container.
--- @param s string The file's bytes.
--- @param opts table|nil `decode` (reads JSON text; default cairn's json.lua beside this file), `verify`
---   (check the SHA-256 of the file now and of each section when opened; slow in plain Lua).
--- @return table The file. @raise A string starting "m3b: " for anything that is not a good .m3b.
function M.parse(s, opts)
  opts = opts or {}
  if type(s) ~= "string" then fail("not a .m3b file") end
  if #s > M.MAX_BYTES then fail("the file is " .. #s .. " bytes; the limit is " .. M.MAX_BYTES) end
  if #s < HEADER + 32 or sub(s, 1, 8) ~= MAGIC then fail("not a .m3b file") end
  local version, flags = u16(s, 9), u16(s, 11)
  if version ~= M.VERSION then fail("version " .. version .. "; this reader knows version " .. M.VERSION) end
  if flags ~= 0 then fail(string.format("flags %#x are not known", flags)) end
  local mlen = u32(s, 13)
  if mlen <= 0 or mlen > M.MAX_MANIFEST or HEADER + mlen + 32 > #s then fail("the manifest is " .. mlen .. " bytes") end
  if opts.verify and M.sha256(sub(s, 1, #s - 32)) ~= (sub(s, #s - 31):gsub(".", function(c) return string.format("%02x", byte(c)) end)) then
    fail("the file is damaged (its hash does not match)")
  end
  local mb = sub(s, HEADER + 1, HEADER + mlen)
  if u32(s, 17) ~= crc32(mb) then fail("the manifest is damaged") end
  local decodeJSON = opts.decode
  if not decodeJSON then
    local ok, json = pcall(require, "json")
    if not ok then fail("no JSON reader was given") end
    decodeJSON = json.decode
  end
  local ok, man = pcall(decodeJSON, mb)
  if not ok or type(man) ~= "table" then fail("the manifest is not JSON") end
  if man.format ~= "m3b" or man.version ~= M.VERSION then
    fail("the manifest says " .. string.format("%q", tostring(man.format)) .. " version " .. tostring(man.version))
  end
  local list = man.sections
  if type(list) ~= "table" or #list == 0 or #list > M.MAX_SECTIONS then
    fail((type(list) == "table" and #list or 0) .. " sections")
  end
  local blob = #s - 32 - HEADER - mlen
  local recipes, views, maps = 0, 0, 0
  for i, sec in ipairs(list) do
    if type(sec) ~= "table" or type(sec.offset) ~= "number" or type(sec.length) ~= "number" or sec.offset < 0 or sec.length < 0 then
      fail("section " .. (i - 1) .. " is not described")
    end
    if sec.offset + sec.length > blob then
      fail("section " .. (i - 1) .. " (" .. tostring(sec.kind) .. " " .. string.format("%q", tostring(sec.name)) .. ") reaches past the end of the file")
    end
    if (sec.raw or 0) > M.MAX_SECTION then fail("section " .. (i - 1) .. " is " .. sec.raw .. " bytes; the limit is " .. M.MAX_SECTION) end
    if sec.codec ~= nil and sec.codec ~= "" and sec.codec ~= "zlib" then
      fail("section " .. (i - 1) .. ": codec " .. string.format("%q", tostring(sec.codec)) .. " is not known")
    end
    if sec.kind == "recipe" then recipes = recipes + 1
    elseif sec.kind == "view" then
      views = views + 1
      -- an angle of 0 may be left out of the manifest
      if sec.heading == nil then sec.heading = 0 end
      if sec.elevation == nil then sec.elevation = 0 end
      if type(sec.heading) ~= "number" or type(sec.elevation) ~= "number" then fail("view " .. string.format("%q", tostring(sec.name)) .. " has no angle") end
    elseif sec.kind == "map" then maps = maps + 1 end
  end
  if recipes ~= 1 then fail("a file holds one recipe, not " .. recipes) end
  if views > M.MAX_VIEWS or maps > M.MAX_MAPS then fail(views .. " views and " .. maps .. " maps") end
  return setmetatable({ manifest = man, size = #s, verify = opts.verify and true or false, decodeJSON = decodeJSON,
    _data = sub(s, HEADER + mlen + 1, #s - 32) }, File)
end

local function find(self, kind, name)
  for i, sec in ipairs(self.manifest.sections) do
    if sec.kind == kind and (name == nil or name == "" or sec.name == name) then return i end
  end
end

--- Opens section i (counted from 1): its bytes, decompressed.
function File:open(i)
  local sec = self.manifest.sections[i]
  if not sec then fail("no section " .. tostring(i)) end
  local raw = sub(self._data, sec.offset + 1, sec.offset + sec.length)
  local out = raw
  if sec.codec == "zlib" then out = M.inflate(raw, sec.raw or M.MAX_SECTION) end
  if sec.raw and #out ~= sec.raw then fail("section " .. (i - 1) .. " is " .. #out .. " bytes, not the " .. sec.raw .. " it says") end
  if self.verify and sec.sha256 and M.sha256(out) ~= sec.sha256 then
    fail("section " .. (i - 1) .. " (" .. tostring(sec.kind) .. " " .. string.format("%q", tostring(sec.name)) .. ") is damaged")
  end
  return out
end

--- The recipe (.mud3de text), for a client that can draw it.
function File:recipe() return self:open(find(self, "recipe")) end

--- The thumbnail PNG's bytes, or nil.
function File:thumbnail()
  local i = find(self, "thumbnail")
  return i and self:open(i) or nil
end

--- The baked views, in the file's order: tables of name, heading, elevation, palette, width, height, locked.
function File:views()
  local out = {}
  for i, sec in ipairs(self.manifest.sections) do
    if sec.kind == "view" then
      out[#out + 1] = { name = sec.name, heading = sec.heading, elevation = sec.elevation, palette = sec.palette or "",
        width = sec.width, height = sec.height, locked = sec.locked and true or false, index = i }
    end
  end
  return out
end

--- The drawing of the view called `name`: its compiled art as a table (mudart.read takes it).
function File:view(name)
  local i = find(self, "view", name)
  if not i then fail("no view " .. string.format("%q", tostring(name))) end
  local ok, doc = pcall(self.decodeJSON, self:open(i))
  if not ok then fail("view " .. string.format("%q", tostring(name)) .. " is not JSON") end
  return doc
end

--- The bytes of the map the recipe names by path.
function File:map(path)
  local i = find(self, "map", path)
  if not i then fail("no map " .. string.format("%q", tostring(path))) end
  return self:open(i)
end

--- The view closest to a heading and elevation (degrees), preferring the palette asked for ("" is the model's own).
--- The first of equal ones wins. Returns nil when the file has no view.
function File:nearest(heading, elevation, palette)
  palette = palette or ""
  local best, bestd
  for _, v in ipairs(self:views()) do
    local d = math.abs(((v.heading - heading) % 360 + 180) % 360 - 180) -- the angular distance, 0 to 180
    local dist = math.sqrt(d * d + (v.elevation - elevation) ^ 2) + (v.palette == palette and 0 or 1000)
    if not bestd or dist < bestd then best, bestd = v, dist end
  end
  return best
end

--- What a client can show from this file, best first: { "views" = n, "recipe" = true, "thumbnail" = bool, "alt" = text }.
function File:info()
  local m = self.manifest
  return { name = m.name, title = m.title, kind = m.kind, alt = m.alt, zones = m.zones or {}, palettes = m.palettes or {},
    views = #self:views(), thumbnail = find(self, "thumbnail") ~= nil, size_m = m.size_m, view = m.view }
end

return M
