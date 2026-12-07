-- SPDX-License-Identifier: GPL-3.0-or-later
-- XML layer 2 tests: layout XML -> compiled form, against the vectors shared with cairn-js
-- (tests/vectors/xml/*.json). Run: cd tools/luarun && go run . ../.. tests/xml.lua   (the twin of tests/xml.mjs)
-- Vectors: (default) {name, xml, expect: CLayout}; "defs" {name, xml, expect}; "loadSource" {name, xml?, compiled?,
-- expectSource}; "error" {name, xml, expectError: {code, line?, col?}}.

local ROOT = rawget(_G, "CAIRN_ROOT") or "."
local H = dofile(ROOT .. "/tests/harness.lua")
local json = dofile(ROOT .. "/tests/json.lua")

local function host(extra)
  local h = { ui = { _raw = H.recorder("raw") }, log = H.quietLog }
  for k, v in pairs(extra or {}) do h[k] = v end
  return h
end

local cairn = H.load(host())
local dir = ROOT .. "/tests/vectors/xml"
local n = 0
local timings = {}

local function without(t, key)
  local o = {}
  for k, v in pairs(t) do if k ~= key then o[k] = v end end
  return o
end

for _, f in ipairs(json.vectorFiles(dir)) do
  local v = json.decode(json.readfile(dir .. "/" .. f))
  n = n + 1
  local kind = v.kind or "parse"
  if kind == "parse" then
    local t0 = os.clock()
    local got = cairn.layout.parseXML(v.xml)
    timings[#timings + 1] = { v.name, #v.xml, (os.clock() - t0) * 1000 }
    local ok, why = json.equal(without(got, "source"), without(v.expect, "source"))
    assert(ok, v.name .. ": compiled form differs from the reference compiler at " .. tostring(why))
    assert(cairn.layout.fnv1a(v.xml) == v.expect.sourceFnv, v.name .. ": sourceFnv")
    -- the same text through the DOM and fromDOM is the same thing
    local viaDom = cairn.layout.fromDOM(cairn.xml.parseScript(v.xml), "", cairn.layout.fnv1a(v.xml))
    local ok2, why2 = json.equal(viaDom, got)
    assert(ok2, v.name .. ": fromDOM differs at " .. tostring(why2))
    -- and in slices
    local h = cairn.layout.parseXMLChunked(v.xml, 1)
    while not h:step() do end
    local ok3, why3 = json.equal(h:result(), got)
    assert(ok3, v.name .. ": chunked differs at " .. tostring(why3))
  elseif kind == "defs" then
    local got = cairn.layout.parseWidgetDefsXML(v.xml)
    local ok, why = json.equal(without(got, "source"), without(v.expect, "source"))
    assert(ok, v.name .. ": widget definitions differ from the reference compiler at " .. tostring(why))
  elseif kind == "catalogue" or kind == "gmcp" then
    local got = kind == "gmcp" and cairn.layout.parseGmcpXML(v.xml, { compiledNames = true }) or cairn.layout.parseCatalogueXML(v.xml)
    local ok, why = json.equal(without(got, "source"), without(v.expect, "source"))
    assert(ok, v.name .. ": compiled form differs at " .. tostring(why))
  elseif kind == "loadSource" then
    local l = cairn.layout.loadSource({ xml = v.xml, compiled = v.compiled }, {})
    assert(l.source == v.expectSource, v.name .. ": source " .. tostring(l.source))
    if v.expectId ~= nil then assert(l.id == v.expectId, v.name .. ": id") end
  elseif kind == "error" then
    local ok, e = pcall(cairn.layout.parseXML, v.xml)
    assert(not ok, v.name .. ": expected an error")
    assert(e.code == v.expectError.code, v.name .. ": code " .. tostring(e.code))
    if v.expectError.line ~= nil then assert(e.line == v.expectError.line, v.name .. ": line") end
    if v.expectError.col ~= nil then assert(e.col == v.expectError.col, v.name .. ": col") end
  end
end
print("xml: " .. n .. " vectors ok")
if rawget(_G, "TIMINGS") or (arg and arg[1] == "timings") then
  for _, t in ipairs(timings) do print(string.format("  %s: %d bytes, %.2f ms", t[1], t[2], t[3])) end
end
