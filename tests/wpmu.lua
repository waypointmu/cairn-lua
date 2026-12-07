-- SPDX-License-Identifier: GPL-3.0-or-later
-- The WaypointMU host file over a stand-in engine that has what an installed package gets (canvas, mudart,
-- read): its files, the engine's art reader, the window rules, and what a stand-in widget is given.
--   cd tools/luarun && go run . ../.. tests/wpmu.lua

local ROOT = rawget(_G, "CAIRN_ROOT") or "."
local H = dofile(ROOT .. "/tests/harness.lua")

local passed, failed = 0, 0
local function ok(cond, what)
  if cond then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end
end

local ART = '{"format":1,"viewBox":[0,0,1,1],"layers":[]}'

local function engine(draws)
  local seen = { windows = {}, frames = 0, reports = {} }
  local raw = {
    canvas = function() return draws end,
    read = function(path) if path == "a.mudart" then return ART end return nil end,
    mudart = { frame = function(source) assert(source == ART) seen.frames = seen.frames + 1 return { viewBox = { 0, 0, 1, 1 }, layers = {}, hits = {}, boxes = {} } end },
    catalogue = function() return {} end,
    callback = function() return "cb" end,
    wm = {
      info = function()
        local list = {}
        for id, w in pairs(seen.windows) do list[#list + 1] = { id = id, mine = true, title = w.title, surface = w.surface } end
        return { windows = list, heads = {}, current = "main" }
      end,
      window = function(spec) seen.windows[spec.id] = spec return { id = spec.id, tree = spec.id } end,
      op = function(id, op, arg) if op == "title" then seen.windows[id].title = arg end end,
      patch = function() end, on = function() end,
      data = { set = function() end, get = function() return nil end },
    },
    workspace = { open = function() return "w" end, call = function() end },
  }
  _G.gnext = { package = { id = "demo/test" } }
  local cairn = H.load({ ui = { _raw = raw }, log = H.quietLog,
    gmcp = { supportReport = function(_, items) seen.reports[#seen.reports + 1] = items[1].name end } })
  return cairn, seen
end

local cairn, seen = engine(true)
ok(cairn.fs.read("a.mudart") == ART, "a package reads its own file")
ok(not pcall(cairn.fs.read, "missing"), "a missing file raises")
ok(not cairn.client.can("files") and not pcall(cairn.fs.write, "x", "y"), "reading is not having files")
local art = cairn.mudart.load("a.mudart")
local w = cairn.wm:window({ id = "w1", title = "One", surface = "fullscreen" })
art:show(w)
cairn.flush()
ok(art.compiled and seen.frames >= 2, "the engine's art reader is used")
ok(seen.windows.w1.title == "[package demo/test] One" and seen.windows.w1.surface == "float", "title says whose; no fullscreen")
w.title = "Two"
cairn.flush()
ok(seen.windows.w1.title == "[package demo/test] Two", "a new title says whose")
for i = 2, 4 do cairn.wm:window({ id = "w" .. i }) cairn.flush() end
ok(not pcall(function() cairn.wm:window({ id = "w5" }) cairn.flush() end) and not seen.windows.w5, "at most four windows")

cairn, seen = engine(false)
cairn.layout.defineWidgets('<widget-defs><widget-def id="d.emblem" fallback="label"><art src="a.mudart"/><prop name="text" default="Emblem"/></widget-def>'
  .. '<widget-def id="d.val" fallback="label"><art src="a.mudart"/></widget-def></widget-defs>')
local l = cairn.layout.loadSource({ xml = '<layout format="1" id="l" version="1"><screen id="s"><vbox><d.emblem id="e"/>'
  .. '<d.val id="v" value="{@D:v}" max="9"/><hologram id="g" fallback="gauge" range="3" value="2"/></vbox></screen></layout>' }, { fns = {} })
l:mount(cairn.wm:window({ id = "m" }))
cairn.flush()
local e, v, g = l:element("e"), l:element("v"), l:element("g")
ok(e.widget == "label" and e._props.text == "Emblem", "a stand-in gets the definition's defaults")
ok(v._bind.text == "gmcp:D.v" and v._bind.value == nil and v._props.max == nil, "value is shown as text, max left out")
ok(g._props.value == 2 and g._props.range == nil, "a prop the gauge lacks is left out")
ok(table.concat(seen.reports, ","):find("d.val max", 1, true) ~= nil, "and reported")
_G.gnext = nil

print(string.format("cairn wpmu host: %d passed, %d failed", passed, failed))
if failed > 0 then error("failures") end
