-- SPDX-License-Identifier: GPL-3.0-or-later
-- XML layer 1 tests: text -> neutral DOM, against the shared vectors (tests/vectors/xml-dom/*.json).
-- Run: cd tools/luarun && go run . ../.. tests/xmldom.lua      (the twin of cairn-js tests/xmldom.mjs)
-- {name, xml, expect: DOM} | {name, xml, expectOk} | {name, xml, expectError: {code, line, col}}

local ROOT = rawget(_G, "CAIRN_ROOT") or "."
package.path = ROOT .. "/tests/?.lua;" .. package.path
local H = dofile(ROOT .. "/tests/harness.lua")
local json = dofile(ROOT .. "/tests/json.lua")

local function mk(parse)
  local host = { ui = { _raw = H.recorder("raw") }, log = H.quietLog }
  if parse then host.xml = { parse = parse } end
  return H.load(host)
end

local cairn = mk()
local dir = ROOT .. "/tests/vectors/xml-dom"
local n = 0
for _, f in ipairs(json.vectorFiles(dir)) do
  local v = json.decode(json.readfile(dir .. "/" .. f))
  n = n + 1
  if v.expectError then
    local ok, e = pcall(cairn.xml.parse, v.xml)
    assert(not ok, v.name .. ": expected an error")
    assert(e.code == v.expectError.code, v.name .. ": code " .. tostring(e.code))
    assert(e.line == v.expectError.line, v.name .. ": line " .. tostring(e.line) .. " (" .. tostring(e.message) .. ")")
    assert(e.col == v.expectError.col, v.name .. ": col " .. tostring(e.col) .. " (" .. tostring(e.message) .. ")")
  elseif v.expectOk then
    cairn.xml.parse(v.xml)
  else
    local got = cairn.xml.parse(v.xml)
    local ok, why = json.equal(got, v.expect)
    assert(ok, v.name .. ": DOM differs at " .. tostring(why))
  end
end
print("xml-dom: " .. n .. " vectors ok")

-- A host that provides its own parser (abi.xml.parse) is used, and its failures are BAD_XML.
do
  local dom = { name = "from-host", attrs = {}, attrOrder = {}, children = {}, text = "", line = 1, col = 1 }
  local ok = mk(function() return dom end)
  assert(ok.xml.parse("<ignored/>") == dom, "the host's parser is used")
  assert(ok.xml.parseScript("<a/>").name == "a", "the portable scanner stays available")
  local bad = mk(function() error({ message = "host says no", line = 7, col = 9 }) end)
  local okc, e = pcall(bad.xml.parse, "<a/>")
  assert(not okc and e.code == "BAD_XML" and e.line == 7 and e.col == 9, "a host failure is BAD_XML with its position")
  local odd = mk(function() return { tag = "a" } end)
  local okd, e2 = pcall(odd.xml.parse, "<a/>")
  assert(not okd and e2.code == "BAD_XML", "an unknown shape is BAD_XML")
  -- cairn.xml.useNative installs a parser too, and removing it restores the scanner
  local c = mk()
  c.xml.useNative(function() return dom end)
  assert(c.xml.parse("<x/>") == dom, "useNative takes over")
  c.xml.useNative(nil)
  assert(c.xml.parse("<x/>").name == "x", "without it the scanner reads")
  print("xml-dom: host parser adapter ok")
end
