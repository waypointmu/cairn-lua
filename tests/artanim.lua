-- SPDX-License-Identifier: GPL-3.0-or-later
-- Animations a script makes on compiled art (tweens of parts, definitions, chaining), and character art in a
-- terminal. First with cairn's own reader (as in Mudlet), then with a host that reads the drawing.
--   cd tools/luarun && go run . ../.. tests/artanim.lua

local ROOT = rawget(_G, "CAIRN_ROOT") or "."
local H = dofile(ROOT .. "/tests/harness.lua")

local passed, failed = 0, 0
local function ok(cond, what)
  if cond then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end
end

local ART = '{"format":1,"viewBox":[0,0,100,100],"layers":['
  .. '{"id":"a","tags":["fan"],"box":[0,0,10,10],"svg":"<rect fill=\\"{{fill}}\\"/>","slots":{"fill":"#000000"}},'
  .. '{"id":"b","tags":["fan"],"box":[20,0,10,10],"svg":"<rect/>"}],'
  .. '"animations":[{"id":"declared","target":"b","slot":"x","keys":[[0,0],[100,5]]}]}'

-- A clock the test moves.
local now, timers, serial = 0, {}, 0
local function add(ms, every, fn)
  serial = serial + 1
  timers[serial] = { at = now + ms, every = every, fn = fn }
  return serial
end
local function advance(ms)
  local upto = now + ms
  while true do
    local id, first
    for k, t in pairs(timers) do
      if t.at <= upto and (not first or t.at < first.at or (t.at == first.at and k < id)) then id, first = k, t end
    end
    if not first then break end
    now = first.at
    if first.every then first.at = first.at + first.every else timers[id] = nil end
    first.fn()
    require("cairn.core").flush()
  end
  now = upto
end

local function load(raw)
  now, timers = 0, {}
  local patches = {}
  raw.catalogue = function() return {} end
  raw.callback = function() return "cb" end
  raw.read = function() return ART end
  raw.wm = {
    info = function() return { windows = {}, heads = {}, current = "main" } end,
    window = function(spec) return { id = spec.id, tree = spec.id } end,
    op = function() end, on = function() end,
    patch = function(_, ps) for _, p in ipairs(ps) do patches[p.prop or p.op] = p.value or p end end,
    data = { set = function() end, get = function() return nil end },
  }
  _G.gnext = { package = { id = "demo/test" } }
  local host = { ui = { _raw = raw }, log = H.quietLog, gmcp = { supportReport = function() end },
    after = function(s, fn) return add(s * 1000, false, fn) end,
    timer = function(t) return add(t.every * 1000, t.every * 1000, t.fn) end,
    cancel = function(id) timers[id] = nil end }
  return H.load(host), patches
end

local function svgOf(patches, key)
  for _, l in ipairs(patches.layers or {}) do
    if l.key == key then return l.svg end
  end
  return ""
end

-- cairn's own reader (a host with a canvas and no mudart.info): frames move on its timers.
local cairn, patches = load({ canvas = function() return true end })
local win = cairn.wm:window({ id = "w", title = "W" })
local art = cairn.mudart.load("a.mudart"):show(win)
cairn.flush()
local done = 0
local h = cairn.anim.tween(art:target("a"), { x = 40, fill = "#ff0000" }, { ms = 200, ease = "linear", onDone = function() done = done + 1 end })
cairn.flush()
advance(100)
ok(svgOf(patches, "a"):find('translate%(20 0%)') and svgOf(patches, "a"):find("#800000"), "half way: " .. svgOf(patches, "a"))
advance(200)
ok(h.done and done == 1, "the tween is done once")
ok(art:parts("a").x == 40 and art:parts("a").fill == "#ff0000", "the part stays where it was moved")
ok(svgOf(patches, "a"):find('translate%(40 0%)') ~= nil, "and is drawn there")

h = art:target("a"):animate({ x = 100 }, { ms = 200, ease = "linear" })
advance(100)
local again = art:target("a"):animate({ x = 0 }, { ms = 200, ease = "linear" })
ok(h.done and not again.done and art:parts("a").x == 70, "a second tween starts from where the first was: " .. tostring(art:parts("a").x))
advance(300)
ok(art:parts("a").x == 0, "and arrives")

art:target("b"):animate({ x = 10 }, { ms = 100, loop = 1, yoyo = true, delay = 50 })
advance(40)
ok(not svgOf(patches, "b"):find("translate"), "nothing during the delay")
advance(400)
ok(art:parts("b") == nil or art:parts("b").x == nil, "a yoyo that ends where it began leaves the part alone")

art:define({ id = "slide", target = "tag:fan", slot = "x", keys = { { 0 }, { 100, 30 } } })
local order = {}
local seq = cairn.anim.sequence(
  function() order[#order + 1] = "slide" return art:run("slide") end,
  function() order[#order + 1] = "declared" return art:run("declared") end,
  function() order[#order + 1] = "tween" return art:target("a"):animate({ y = 5 }, { ms = 100 }) end)
ok(#order == 1, "a sequence starts one step at a time")
advance(150)
ok(order[2] == "declared" and not seq.done, "then the next")
advance(400)
ok(order[3] == "tween" and seq.done and art:parts("a").y == 5, "to the end")

local par = cairn.anim.parallel(art:target("a"):animate({ y = 0 }, { ms = 100 }), art:target("b"):effect("pulse", { ms = 300 }))
advance(150)
ok(not par.done, "parallel waits for the longest")
advance(300)
ok(par.done, "and is done")

local forever = art:target("a"):animate({ rotate = 360 }, { ms = 100, loop = -1 })
advance(1000)
ok(not forever.done, "one that loops for ever runs")
forever:stop()
ok(forever.done, "until stopped")

ok(not pcall(art.define, art, { id = "bad", target = "a", slot = "x", keys = {} }), "no keys is refused")
local keys = {}
for i = 1, 257 do keys[i] = { i, 1 } end
ok(not pcall(art.define, art, { id = "long", target = "a", slot = "x", keys = keys }), "257 keys are refused")
local n = 0
for i = 1, 80 do
  if pcall(art.define, art, { id = "n" .. i, target = "a", slot = "x", keys = { { 0, 1 } } }) then n = n + 1 end
end
ok(n <= 64 and n >= 60, "at most 64 animations: " .. n)
art:undefine("n1")
ok(pcall(art.define, art, { id = "n99", target = "a", slot = "x", keys = { { 0, 1 } } }), "undefine makes room")

-- A host that reads the drawing: the definitions go to it, and it is not asked once per frame.
local frames, state = 0, nil
local function engine(draws, cells)
  return {
    canvas = function() return draws end,
    mudart = {
      info = function() return { ids = { "a", "b" }, tags = { "fan" }, states = {}, animations = {}, define = true, cells = cells } end,
      frame = function(_, s)
        frames, state = frames + 1, s
        return { viewBox = { 0, 0, 100, 100 }, layers = {}, hits = {}, boxes = { a = { 0, 0, 10, 10 } },
          cells = cells and { { cols = 10, rows = 4, parts = {} } } or nil }
      end,
    },
  }
end
cairn, patches = load(engine(true))
art = cairn.mudart.load("a.mudart"):show(cairn.wm:window({ id = "w", title = "W" }))
cairn.flush()
frames = 0
h = art:target("a"):animate({ x = 40 }, { ms = 1000, ease = "outBack", delay = 100 })
cairn.flush()
local d = state.define and state.define[1]
ok(d and d.target == "a" and d.slot == "x" and d.ease == "outBack" and #d.keys == 3 and d.keys[1][2] == nil and d.keys[3][1] == 1100 and d.keys[3][2] == 40, "the host gets the definition")
ok(state.animations[1].id == d.id and state.animations[1].play ~= nil, "and is told to play it")
advance(1000)
ok(frames <= 1, "no script work per frame: " .. frames)
advance(200)
ok(h.done and art:parts("a").x == 40 and state.parts.a.x == 40, "done, and left there")

-- A terminal: compiled art is the character grids, given to the canvas.
cairn, patches = load(engine(false, { "10x4" }))
art = cairn.mudart.load("a.mudart"):show(cairn.wm:window({ id = "w", title = "W" }))
cairn.flush()
ok(art.compiled and art.widget == "canvas" and patches.layers == nil, "a terminal canvas gets no pictures")
cairn.layout.defineWidgets('<widget-defs><widget-def id="d.v" fallback="label"><art src="a.mudart"/><prop name="text" default="Plain"/></widget-def></widget-defs>')
local l = cairn.layout.loadSource({ xml = '<layout format="1" id="t" version="1"><screen id="s"><vbox><d.v id="v"/></vbox></screen></layout>' })
l:mount(cairn.wm:window({ id = "w2", title = "Two" }))
cairn.flush()
local el = l:element("v")
ok(el and el.widget == "canvas" and el.compiled and el.children[1] and el.children[1].widget == "label",
  "a widget with art is the drawing with its fallback inside")

cairn = load(engine(false, nil))
art = cairn.mudart.load("a.mudart")
ok(not art.compiled, "without grids the terminal keeps the fallback")

print(string.format("cairn art animation: %d passed, %d failed", passed, failed))
if failed > 0 then error("failed") end
