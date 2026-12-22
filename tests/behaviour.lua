-- SPDX-License-Identifier: GPL-3.0-or-later
-- Behaviour tests for the cairn library, against a recording stand-in for the WaypointMU host.
-- Mirrors tests/behaviour.mjs in cairn-js, and adds checks of the Lua-side object model.
--
-- Run from the repository root:   lua tests/behaviour.lua
-- or with the gopher-lua runner described in docs/conformance.md (it sets CAIRN_ROOT).
-- The library root is CAIRN_ROOT when set, else ".".

local ROOT = rawget(_G, "CAIRN_ROOT") or "."

-- ---------------------------------------------------------------------------------------------
-- The module searcher: `cairn` is src/init.lua, `cairn.<m>` is src/<m>.lua, and
-- `cairn.host.<h>` is hosts/cairn.<h>.lua. A host installs the same mapping (docs/porting.md).

local function searcher(name)
  local file
  if name == "cairn" then
    file = ROOT .. "/src/init.lua"
  elseif string.sub(name, 1, 11) == "cairn.host." then
    file = ROOT .. "/hosts/cairn." .. string.sub(name, 12) .. ".lua"
  elseif string.sub(name, 1, 6) == "cairn." then
    file = ROOT .. "/src/" .. string.sub(name, 7) .. ".lua"
  else
    return nil
  end
  local chunk, err = loadfile(file)
  if not chunk then return "\n\t" .. tostring(err) end
  return chunk
end

local searchers = package.searchers or package.loaders
table.insert(searchers, 1, searcher)

-- ---------------------------------------------------------------------------------------------
-- A recording host. Every call to a raw host function is logged; the responses below stand in
-- for the host's answers.

local calls = {}
local logs = {}
local dispatchFn = nil -- the UI event dispatcher cairn registered with the host

local function recorder(path, respond)
  return setmetatable({}, {
    __call = function(_, ...)
      local n = select("#", ...)
      calls[#calls + 1] = { path = path, args = { ... }, n = n }
      if respond then return respond(...) end
      return nil
    end,
  })
end

local function callsTo(path)
  local out = {}
  for _, c in ipairs(calls) do
    if c.path == path then out[#out + 1] = c end
  end
  return out
end

local function lastCall(path)
  local found = callsTo(path)
  return found[#found]
end

local function clearCalls()
  calls = {}
end

-- When true, the host's workspace call returns nothing (it did not show a prompt).
local workspaceReturnsNothing = false

local raw = {
  wm = {
    op = recorder("raw.wm.op"),
    info = recorder("raw.wm.info", function()
      return {
        windows = { { id = "w1", title = "Main", surface = "tile", z = 1, screen = "main" } },
        console = { id = "con", tree = "tcon" },
        heads = { { id = "h1", w = 80, h = 24 } },
        current = "main",
      }
    end),
    window = recorder("raw.wm.window", function() return { id = "w1", tree = "t1" } end),
    focus = recorder("raw.wm.focus"),
    frame = recorder("raw.wm.frame", function() return "tf1" end),
    tile = recorder("raw.wm.tile"),
    show = recorder("raw.wm.show"),
    screen = recorder("raw.wm.screen"),
    patch = recorder("raw.wm.patch"),
    on = recorder("raw.wm.on"),
    data = {
      get = recorder("raw.wm.data.get", function() return 42 end),
      set = recorder("raw.wm.data.set"),
    },
    theme = {
      get = recorder("raw.wm.theme.get", function()
        return { current = "lcars", state = "normal", roles = { p = "#fff" }, fonts = {}, shapes = {}, sounds = {}, states = {} }
      end),
      set = recorder("raw.wm.theme.set"),
      register = recorder("raw.wm.theme.register", function(spec) return spec.name end),
      extend = recorder("raw.wm.theme.extend", function(_, name) return name end),
      state = recorder("raw.wm.theme.state"),
    },
  },
  workspace = {
    open = recorder("raw.workspace.open", function() return "ws1" end),
    call = recorder("raw.workspace.call", function()
      if workspaceReturnsNothing then return nil end
      return true
    end),
  },
  catalogue = recorder("raw.catalogue", function()
    return { button = { "press" }, list = { "select" }, tree = { "select" }, table = { "select" } }
  end),
  -- The dispatcher is registered once and cached by cairn, so keep the function it sent.
  callback = recorder("raw.callback", function(fn)
    dispatchFn = fn
    return "cb1"
  end),
  -- No `anim` entry: wpmu has no animation, so cairn degrades.
}

if rawget(_G, "wpmu") == nil then
  wpmu = { ui = { _raw = raw } }
  wpmu.log = {
    error = function(t) logs[#logs + 1] = "error: " .. tostring(t) end,
    warn = function(t) logs[#logs + 1] = "warn: " .. tostring(t) end,
    info = function(t) logs[#logs + 1] = "info: " .. tostring(t) end,
  }
end

-- ---------------------------------------------------------------------------------------------
-- A tiny harness.

local passed, failed = 0, 0

local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
  else
    failed = failed + 1
    print("FAIL " .. name .. ": " .. tostring(err))
  end
end

local function close(a, b, eps)
  eps = eps or 1e-9
  assert(math.abs(a - b) <= eps, tostring(a) .. " != " .. tostring(b))
end

local function raisesCode(fn, code)
  local ok, e = pcall(fn)
  assert(not ok, "expected an error with code " .. code)
  assert(type(e) == "table", "expected an error table, got " .. tostring(e))
  assert(e.code == code, "expected code " .. code .. ", got " .. tostring(e.code))
end

local function has(list, pred)
  for _, v in ipairs(list) do
    if pred(v) then return true end
  end
  return false
end

-- ---------------------------------------------------------------------------------------------
-- The library.

local cairn = require("cairn")

-- --- entry and publication

test("require('cairn') returns the table", function()
  assert(type(cairn) == "table")
  assert(type(cairn.Label) == "function")
end)

test("install publishes the API on the host global", function()
  assert(wpmu.ui.Label == cairn.Label, "wpmu.ui.Label is the cairn Label")
  assert(wpmu.ui.wm == cairn.wm, "wpmu.ui.wm is the cairn wm")
end)

test("a library call reaches the host through the ABI", function()
  clearCalls()
  local _ = cairn.wm.heads
  assert(lastCall("raw.wm.info") ~= nil, "wm.heads read through abi.wm.info")
end)

-- --- easing: the spec's formulas (GMCP+ 3.2.17)

test("easing values match the spec", function()
  close(cairn.ease("outCubic", 0.5), 0.875)
  close(cairn.ease("inCubic", 0.5), 0.125)
  close(cairn.ease("inOutSine", 0.5), 0.5)
  close(cairn.ease("outBack", 1), 1)
  close(cairn.ease("linear", 0.3), 0.3)
  close(cairn.ease("smooth", 0.5), 0.5)
  close(cairn.ease("steps(4)", 0.5), 0.5)
  close(cairn.ease("cubic(0,0,1,1)", 0.5), 0.5, 1e-3)
end)

test("every named easing starts at 0 and ends at 1", function()
  for name in pairs(cairn.EASINGS) do
    close(cairn.ease(name, 0), 0)
    close(cairn.ease(name, 1), 1)
  end
end)

test("the CSS easing names of compiled art are curves, not linear", function()
  for _, name in ipairs({ "ease", "ease-in", "ease-out", "ease-in-out" }) do
    assert(cairn.ease(name, 0) == 0 and cairn.ease(name, 1) == 1, name)
  end
  assert(cairn.ease("ease-in", 0.5) < 0.4 and cairn.ease("ease-out", 0.5) > 0.6)
  assert(math.abs(cairn.ease("ease-in-out", 0.5) - 0.5) < 0.001)
end)

test("unknown easings raise UNKNOWN_EASING", function()
  raisesCode(function() cairn.ease("bogus", 0.5) end, "UNKNOWN_EASING")
  raisesCode(function() cairn.ease("steps(0)", 0.5) end, "UNKNOWN_EASING")
end)

-- --- animation: degrades to the end state when the host has no animation

local lbl = cairn.Label({ text = "a" })

test("a degraded tween is done at once and sets the end state", function()
  local h = cairn.anim.tween(lbl, { text = "b" }, { ms = 300, ease = "outBack" })
  assert(h.done == true, "done")
  assert(lbl.text == "b", "end state applied: " .. tostring(lbl.text))
end)

test("onDone on a done handle calls at once", function()
  local h = cairn.anim.tween(lbl, { text = "c" }, {})
  local fired = false
  h:onDone(function() fired = true end)
  assert(fired, "onDone fired")
end)

test("tween validation raises codes", function()
  raisesCode(function() cairn.anim.tween(lbl, {}, { ease = "nope" }) end, "UNKNOWN_EASING")
  raisesCode(function() cairn.anim.tween(lbl, {}, { ms = 9000 }) end, "LIMIT_EXCEEDED")
  raisesCode(function() cairn.anim.effect(lbl, "wobble") end, "UNKNOWN_EFFECT")
end)

test("effects degrade to done handles", function()
  assert(cairn.anim.effect(lbl, "pulse").done == true)
  assert(lbl:effect("blink", { period = 500 }).done == true)
end)

test("sequence and parallel of done handles are done", function()
  local h = cairn.anim.tween(lbl, { text = "d" }, {})
  assert(cairn.anim.sequence(h, h).done == true)
  assert(cairn.anim.parallel().done == true)
  assert(cairn.anim.parallel(h).done == true)
end)

test("the legacy four-argument animate sets the value", function()
  local t = cairn.Label({ text = "x" })
  t:animate("text", "legacy", 100, "linear")
  assert(t.text == "legacy")
end)

test("the element animate form takes (to, opts)", function()
  local t = cairn.Label({ text = "x", style = {} })
  local h = t:animate({ text = "y" }, { ms = 10 })
  assert(h.done == true and t.text == "y")
end)

test("a nil animation id from the host finishes the handle at once, without host done", function()
  local host = require("cairn.host")
  local saved = {
    available = host.anim.available,
    tween = host.anim.tween,
    effect = host.anim.effect,
    done = host.anim.done,
  }
  local doneCalls = 0
  host.anim.available = true
  host.anim.tween = function() return nil end
  host.anim.effect = function() return nil end
  host.anim.done = function() doneCalls = doneCalls + 1 end
  local ok, err = pcall(function()
    local t = cairn.Label({ text = "t" })
    local fired = 0
    local h = cairn.anim.tween(t, { text = "u" }, { onDone = function() fired = fired + 1 end })
    assert(h.done == true, "tween handle done with a nil id")
    assert(fired == 1, "tween onDone fired once")
    local e = cairn.anim.effect(t, "pulse", { onDone = function() fired = fired + 1 end })
    assert(e.done == true, "effect handle done with a nil id")
    assert(fired == 2, "effect onDone fired")
    assert(doneCalls == 0, "host done is not called with a nil id")
  end)
  host.anim.available = saved.available
  host.anim.tween = saved.tween
  host.anim.effect = saved.effect
  host.anim.done = saved.done
  assert(ok, err)
end)

test("reduced motion completes a tween or an effect at once; the host is not asked to animate", function()
  local host = require("cairn.host")
  local saved = { info = host.wm.info, available = host.anim.available, tween = host.anim.tween, effect = host.anim.effect, done = host.anim.done }
  local state = { reduced = true }
  local animCalls = 0
  host.wm.info = function() return { windows = {}, heads = {}, console = nil, current = "main", reducedMotion = state.reduced } end
  host.anim.available = true
  host.anim.tween = function() animCalls = animCalls + 1 return "t1" end
  host.anim.effect = function() animCalls = animCalls + 1 return "e1" end
  host.anim.done = function() end
  local ok, err = pcall(function()
    local el = cairn.Label({ text = "rm" })
    assert(cairn.reducedMotion() == true, "cairn.reducedMotion() reads reducedMotion from the host's info")
    local th = cairn.anim.tween(el, { text = "end" }, { ms = 300 })
    assert(th.done == true, "reduced motion completes a tween at once")
    assert(el.text == "end", "the tween's end state is set")
    assert(cairn.anim.effect(el, "pulse").done == true, "reduced motion ends an effect at once")
    assert(animCalls == 0, "the host is not asked to animate under reduced motion")
    state.reduced = false
    assert(cairn.reducedMotion() == false)
    local tw = cairn.anim.tween(el, { text = "later" }, { ms = 300 })
    assert(tw.done == false and animCalls == 1, "without reduced motion the host animates")
    host.wm.info = function() return nil end
    assert(cairn.reducedMotion() == false, "a host with no info gives false")
  end)
  host.wm.info = saved.info
  host.anim.available = saved.available
  host.anim.tween = saved.tween
  host.anim.effect = saved.effect
  assert(ok, err)
end)

test("AnimHandle is exported", function()
  assert(cairn.AnimHandle ~= nil)
end)

test("cairn.anim.stop, pause and resume act on a handle", function()
  local h = cairn.anim.tween(lbl, { text = "e" }, {})
  cairn.anim.pause(h)
  cairn.anim.resume(h)
  cairn.anim.stop(h, { finish = true })
  assert(h.done == true, "a done handle stays done")
  local live = cairn.AnimHandle.new("tween")
  local fired = false
  live:onDone(function() fired = true end)
  cairn.anim.stop(live)
  assert(fired and live.done, "stop finishes a live handle and calls onDone")
end)

-- --- the spec's core and optional widgets all exist

test("the spec's widget names exist", function()
  local names = { "Textport", "Label", "Bar", "Gauge", "Graph", "List", "Table", "Button", "Toggle", "Slider", "Log", "Joystick", "Lights", "Viewscreen", "Radar" }
  for _, n in ipairs(names) do
    assert(type(cairn[n]) == "function", n .. " exists")
  end
end)

test("the full API names exist", function()
  local names = {
    "Stack", "Grid", "Split", "Tabs", "Frame", "Console", "Label", "Gauge", "Button", "Input", "List", "Tree",
    "Table", "Map", "Radar", "Image", "Scene", "Editor", "Menubar", "Statusbar", "Elbow", "Band",
    "computed", "verb", "data", "themes", "workspace", "from", "flush", "Element", "Container", "Window",
    "Screen", "Theme", "WindowManager", "wm", "CairnError", "CairnUnsupported", "tween", "effect", "sequence",
    "parallel", "ease", "EFFECTS", "EASINGS",
  }
  for _, n in ipairs(names) do
    assert(cairn[n] ~= nil, n .. " exists")
  end
end)

-- --- the new widgets behave

test("Graph draws block characters, newest last", function()
  local g = cairn.Graph({ samples = 4, min = 0, max = 4 })
  g:push(0)
  g:push(4)
  g:push(2)
  assert(g.text == "▁█▅", "graph text: " .. tostring(g.text))
end)

test("Slider clamps and fires onChange once per change", function()
  local sl = cairn.Slider({ min = 0, max = 10, step = 2, value = 4 })
  local seen = {}
  sl:onChange(function(v) table.insert(seen, v) end)
  sl:set(100)
  assert(sl.value == 10, "slider clamps to max")
  sl:set(10)
  assert(#seen == 1 and seen[1] == 10, "change fires once per change")
end)

test("Slider value is read-only", function()
  local sl = cairn.Slider({})
  local ok = pcall(function() sl.value = 3 end)
  assert(not ok, "assigning value raises")
end)

test("Joystick clamps and rounds its readings", function()
  local j = cairn.Joystick()
  j:set(150, -30)
  assert(j.x == 100 and j.y == -30, "joystick clamps readings")
end)

test("Lights tracks named lights", function()
  local lt = cairn.Lights({ names = { "shields" } })
  lt:set("shields", true)
  assert(lt:get("shields") == true)
  assert(lt:get("warp") == false)
end)

test("no feature set is claimed yet", function()
  assert(next(cairn.features) == nil, "features is empty")
end)

-- --- elements, props and patches

test("a window opens with its spec and tree", function()
  clearCalls()
  local w = cairn.wm:window({ id = "main", title = "Main" }, cairn.Label({ text = "hi" }))
  local c = lastCall("raw.wm.window")
  assert(c ~= nil and c.args[1].title == "Main", "window spec sent")
  assert(w.windowId == "w1", "window id from the host")
  assert(w.title == "Main", "title read back from the host")
end)

test("two windows get different root ids, derived from their own ids", function()
  clearCalls()
  cairn.wm:window({ id = "alpha", title = "A" }, cairn.Label({ text = "a" }))
  local ra = lastCall("raw.wm.window").args[2].id
  cairn.wm:window({ id = "beta", title = "B" }, cairn.Label({ text = "b" }))
  local rb = lastCall("raw.wm.window").args[2].id
  assert(ra == "root:alpha", "root id from the window id: " .. ra)
  assert(rb == "root:beta", "root id from the window id: " .. rb)
  assert(ra ~= rb, "roots of two windows differ")
  clearCalls()
  cairn.wm:window({ title = "C" })
  cairn.wm:window({ title = "D" })
  local g1 = lastCall("raw.wm.window").args[2].id
  clearCalls()
  cairn.wm:window({ title = "E" })
  local g2 = lastCall("raw.wm.window").args[2].id
  assert(string.sub(g1, 1, 6) == "root:w" and string.sub(g2, 1, 6) == "root:w", "generated keys")
  assert(g1 ~= g2, "generated root ids differ")
  -- Child ids still resolve through the registry after the root id changed.
  local child = cairn.Label({ id = "status-line", text = "s" })
  cairn.wm:window({ id = "gamma", title = "G" }, child)
  assert(cairn.wm:find("status-line") == child, "a child id is found by find")
end)

test("a mounted label sends a set_prop patch", function()
  clearCalls()
  local w = cairn.wm:window({ id = "p", title = "P" }, cairn.Label({ text = "hi" }))
  local lbl2 = w.children[1]
  clearCalls()
  lbl2.text = "bye"
  local p = lastCall("raw.wm.patch")
  assert(p ~= nil, "patch sent")
  assert(p.args[1] == "t1", "patch addressed to the tree")
  local found = false
  for _, op in ipairs(p.args[2]) do
    if op.op == "set_prop" and op.prop == "text" and op.value == "bye" then found = true end
  end
  assert(found, "set_prop text=bye in the patch")
end)

test("a batch sends its changes as one patch per tree", function()
  clearCalls()
  local w = cairn.wm:window({ id = "b", title = "B" }, cairn.Label({ text = "a" }))
  local lbl2 = w.children[1]
  clearCalls()
  cairn.batch(function()
    lbl2.text = "x"
    lbl2.visible = false
  end)
  local ps = callsTo("raw.wm.patch")
  assert(#ps == 1, "one patch call, got " .. #ps)
  assert(#ps[1].args[2] == 2, "two patches in it")
end)

test("without a batch each change is its own patch", function()
  clearCalls()
  local w = cairn.wm:window({ id = "c", title = "C" }, cairn.Label({ text = "a" }))
  local lbl2 = w.children[1]
  clearCalls()
  lbl2.text = "x"
  lbl2.visible = false
  assert(#callsTo("raw.wm.patch") == 2, "two patch calls")
end)

test("visible is a layout flag", function()
  local l = cairn.Label({ text = "v" })
  l.visible = false
  assert(l.visible == false)
  assert(l._layout.hidden == true)
end)

test("a container adds strings as labels and removes children", function()
  clearCalls()
  local s = cairn.Stack({ dir = "row" })
  s:add("one", cairn.Label({ text = "two" }), false, nil)
  assert(#s.children == 2, "false and nil are skipped")
  assert(s.children[1].text == "one")
  assert(s._layout.dir == "row")
  local second = s.children[2]
  s:remove(second)
  assert(#s.children == 1)
  assert(second.parent == nil)
end)

test("container find searches below the container", function()
  local inner = cairn.Stack({})
  local target = cairn.Label({ id = "deep", text = "t" })
  inner:add(target)
  local outer = cairn.Stack({})
  outer:add(inner)
  assert(outer:find("deep") == target)
  assert(outer:find("missing") == nil)
end)

test("a computed binding sends bind and scope patches once mounted", function()
  clearCalls()
  local w = cairn.wm:window({ id = "d", title = "D" }, cairn.Label({ text = "a" }))
  local lbl2 = w.children[1]
  clearCalls()
  lbl2:bind("text", cairn.computed("hp / 2", { hp = "gmcp:Char.Vitals.hp" }))
  local p = lastCall("raw.wm.patch")
  local kinds = {}
  for _, op in ipairs(p.args[2]) do kinds[op.op] = op.value end
  assert(kinds.bind == "=hp / 2", "bind value is the expression")
  assert(type(kinds.set_prop) == "table", "scope patch present when the computed has vars")
end)

test("a verb on a list becomes a select command", function()
  local lst = cairn.List({ items = { "a", "b" }, verbFor = "look {id}" })
  local node = lst:_node()
  assert(node.on.select.command == "look {id}", "verb template on select")
end)

test("list verbFor as a function is refused", function()
  local ok, e = pcall(function() cairn.List({ verbFor = function() end }) end)
  assert(not ok and string.find(tostring(e), "verbFor") ~= nil)
end)

test("Image needs alt text", function()
  local ok = pcall(function() cairn.Image({ src = "a.png" }) end)
  assert(not ok, "Image without alt raises")
end)

-- --- events

test("a press reaches the element, then bubbles unless stopped", function()
  clearCalls()
  local stack = cairn.Stack({})
  local btn = cairn.Button({ id = "go", text = "Go" })
  stack:add(btn)
  local w = cairn.wm:window({ id = "e", title = "E" }, stack)
  local seen = {}
  btn:on("press", function(e) table.insert(seen, "button") end)
  local parent = w.children[1]
  parent:on("press", function(e) table.insert(seen, "stack") end)

  assert(dispatchFn ~= nil, "the dispatcher was registered with the host")
  dispatchFn({ tree = "t1", node = "go", name = "click", value = nil })
  assert(seen[1] == "button" and seen[2] == "stack", "bubbled: " .. table.concat(seen, ","))

  seen = {}
  btn:on("press", function(e) e:stopPropagation() end)
  dispatchFn({ tree = "t1", node = "go", name = "click" })
  assert(seen[1] == "button" and seen[2] == nil, "stopPropagation stops the bubble")
end)

test("a host click reaches click listeners and press listeners", function()
  clearCalls()
  local btn = cairn.Button({ id = "both", text = "Both" })
  cairn.wm:window({ id = "bc", title = "BC" }, btn)
  local seen = {}
  btn:on("click", function(e) seen[#seen + 1] = "click:" .. e.type end)
  btn:on("press", function(e) seen[#seen + 1] = "press:" .. e.type end)
  dispatchFn({ tree = btn._tree, node = btn.id, name = "click" })
  assert(table.concat(seen, ",") == "click:click,press:press", "got " .. table.concat(seen, ","))
end)

test("a click on a slider button changes the value", function()
  clearCalls()
  local sl = cairn.Slider({ min = 0, max = 10, step = 2, value = 4 })
  cairn.wm:window({ id = "sc", title = "SC" }, sl)
  local minus, plus = sl.children[1], sl.children[3]
  assert(minus._tree ~= nil and plus._tree ~= nil, "the buttons are mounted")
  dispatchFn({ tree = minus._tree, node = minus.id, name = "click" })
  assert(sl.value == 2, "minus click: " .. tostring(sl.value))
  dispatchFn({ tree = plus._tree, node = plus.id, name = "click" })
  dispatchFn({ tree = plus._tree, node = plus.id, name = "click" })
  assert(sl.value == 6, "two plus clicks: " .. tostring(sl.value))
end)

test("a window close event reaches its listeners and forgets the window", function()
  local w = cairn.wm:window({ id = "close", title = "X" })
  local closed = false
  w:on("close", function() closed = true end)
  cairn.wm:_wmEvent({ kind = "window", detail = "close", window = "w1" })
  assert(closed, "close event fired")
end)

-- --- from, screens, themes, data, workspaces

test("from builds a tree from a plain table", function()
  local root = cairn.from({
    stack = { dir = "row" },
    children = { { label = { text = "a" } }, { label = { text = "b" } } },
  })
  assert(#root.children == 2)
  assert(root.children[2].text == "b")
  assert(root._layout.dir == "row")
end)

test("from refuses an unknown element", function()
  local ok = pcall(function() cairn.from({ bogus = {} }) end)
  assert(not ok)
end)

test("a screen sets its frame through the host", function()
  clearCalls()
  local s = cairn.wm:screen("main")
  s.frame = cairn.Frame({}, cairn.Label({ text = "x" }))
  local c = lastCall("raw.wm.frame")
  assert(c ~= nil and c.args[1] == "main", "frame sent for screen main")
  assert(s.frame ~= nil, "frame readable")
  s.frame = nil
  assert(s.frame == nil, "frame removed")
end)

test("the theme and its state", function()
  local t = cairn.wm.theme
  assert(t.name == "lcars")
  assert(t.roles.p == "#fff")
  clearCalls()
  cairn.wm.theme.state = "red"
  assert(lastCall("raw.wm.theme.state").args[1] == "red")
end)

test("themes.register returns the registered theme", function()
  local t = cairn.themes.register({ name = "mine" })
  assert(t.name == "mine")
end)

test("package data goes through the host", function()
  clearCalls()
  cairn.data.set("ops.target", 7)
  assert(lastCall("raw.wm.data.set").args[1] == "ops.target")
  assert(cairn.data.get("ops.target") == 42)
end)

test("a workspace sends its keymap and menus to the host", function()
  clearCalls()
  local ws = cairn.workspace({
    title = "T",
    menus = { { label = "File", items = { { label = "Quit", key = "q", command = "quit" } } } },
    panes = { element = cairn.Label({ text = "p" }) },
  })
  local spec = lastCall("raw.workspace.open").args[1]
  assert(spec.keymap.q == "quit", "keymap q to quit")
  assert(spec.menus[1].items[1].cmd == "quit")
  assert(ws.tree == "ws1")
  assert(#ws.elements == 1, "the pane's element is listed")
end)

test("workspace prompt answers its callback, and cancel gives nil", function()
  clearCalls()
  local ws = cairn.workspace({ title = "P", panes = { element = cairn.Label({ text = "p" }) } })
  local got = "unset"
  ws:prompt("Name?", "x", function(v) got = v end)
  local fn = lastCall("raw.workspace.call").args[5]
  fn("typed", true)
  assert(got == "typed", "answer delivered")
  ws:prompt("Name?", "x", function(v) got = v end)
  fn = lastCall("raw.workspace.call").args[5]
  fn("", false)
  assert(got == nil, "cancelled gives nil")
end)

test("prompt settles with nil when the host returns nothing", function()
  clearCalls()
  local ws = cairn.workspace({ title = "P", panes = { element = cairn.Label({ text = "p" }) } })
  workspaceReturnsNothing = true
  local calls, got = 0, "unset"
  local ok, err = pcall(function()
    ws:prompt("Name?", "x", function(v) calls = calls + 1; got = v end)
  end)
  workspaceReturnsNothing = false
  assert(ok, err)
  assert(calls == 1 and got == nil, "settled once with nil")
end)

test("confirm settles with false when the host returns nothing", function()
  clearCalls()
  local ws = cairn.workspace({ title = "C", panes = { element = cairn.Label({ text = "c" }) } })
  workspaceReturnsNothing = true
  local calls, got = 0, "unset"
  local ok, err = pcall(function()
    ws:confirm("Sure?", function(v) calls = calls + 1; got = v end)
  end)
  workspaceReturnsNothing = false
  assert(ok, err)
  assert(calls == 1 and got == false, "settled once with false")
end)

test("errors are tables with code and message, raised with error()", function()
  local ok, e = pcall(cairn.ease, "nope", 0.5)
  assert(not ok)
  assert(e.code == "UNKNOWN_EASING")
  assert(type(e.message) == "string")
  assert(e.name == "CairnError")
end)

test("CairnUnsupported carries its name and feature", function()
  local e = cairn.CairnUnsupported("anim.progress", "animation")
  assert(e.code == "UNSUPPORTED" and e.cairnName == "anim.progress" and e.feature == "animation")
end)

test("the public widgets can be made with from-style props", function()
  local b = cairn.Button({ text = "Go", role = "alert" })
  assert(b.text == "Go")
  local t = cairn.Toggle({ text = "Log", value = true })
  assert(t:_get("state") == "down", "toggle starts down when its value is set")
end)

-- --- every factory builds, and the remaining methods run

test("every factory builds an element of its kind", function()
  local kinds = {
    { cairn.Grid({ cols = 3 }, "a", "b"), "grid" },
    { cairn.Tabs({}, cairn.Label({ text = "p" })), "tabs" },
    { cairn.Split({ dir = "column" }, "a", "b"), "split" },
    { cairn.Frame({}, "x"), "frame" },
    { cairn.Tree({ items = { "t" } }), "tree" },
    { cairn.Table({ items = { { "r" } }, columns = { "c" } }), "table" },
    { cairn.Menubar({}), "menubar" },
    { cairn.Statusbar({}), "statusbar" },
    { cairn.Editor({ value = "x" }), "editor" },
    { cairn.Scene({}), "scene" },
    { cairn.Image({ alt = "a", src = "i.png" }), "image" },
    { cairn.Viewscreen({ contacts = {} }), "table" },
    { cairn.Radar({}), "radar" },
    { cairn.Map({}), "map" },
    { cairn.Band({}), "band" },
    { cairn.Elbow({}), "elbow" },
    { cairn.Input({ placeholder = "p" }), "input" },
    { cairn.Gauge({ vertical = true }), "gauge" },
    { cairn.Bar({ value = 3 }), "gauge" },
    { cairn.Toggle({ text = "t" }), "button" },
    { cairn.Log({}), "console" },
    { cairn.Textport({}), "console" },
  }
  for i, pair in ipairs(kinds) do
    assert(pair[1].widget == pair[2], "factory " .. i .. " is a " .. pair[2] .. ", got " .. tostring(pair[1].widget))
  end
end)

test("a gauge keeps its numeric min and max as widget props", function()
  local g = cairn.Gauge({ value = 3, min = 0, max = 100 })
  assert(g._props.max == 100 and g._props.min == 0, "min and max are props, not layout")
  local l = cairn.Label({ text = "t", max = { w = 4 } })
  assert(l._layout.max_w == "4c", "a table max is layout bounds")
end)

-- Finds the first node in a patch or window spec whose props carry `name`.
local function findProp(t, name, seen)
  seen = seen or {}
  if type(t) ~= "table" or seen[t] then return nil end
  seen[t] = true
  if type(t.props) == "table" and t.props[name] ~= nil then return t.props[name] end
  for _, v in pairs(t) do
    local found = findProp(v, name, seen)
    if found ~= nil then return found end
  end
  return nil
end

test("a vertical gauge sends orientation vertical to the host", function()
  clearCalls()
  cairn.wm:window({ id = "vg", title = "VG" }, cairn.Gauge({ value = 1, vertical = true }))
  local c = lastCall("raw.wm.window")
  assert(findProp(c.args[2], "orientation") == "vertical", "orientation is vertical")
  assert(findProp(c.args[2], "orient") == nil, "the old orient name is not sent")
  local b = cairn.Bar({ value = 1 })
  assert(b._props.orientation == "horizontal", "a bar sends orientation horizontal")
end)

test("a grid counts its template columns", function()
  local g = cairn.Grid({ cols = "1fr 1fr 1fr" })
  assert(g._layout.cols == 3 and g._layout.dir == "grid")
  local g2 = cairn.Grid({})
  assert(g2._layout.cols == 2, "no cols gives two")
end)

test("layout props map to wire layout keys", function()
  local l = cairn.Label({ text = "L", size = { w = 10, h = "1fr" }, min = { w = 2 }, max = { h = 5 }, grow = 2, gap = 1, pad = "2c", order = 3, overflow = "scroll" })
  assert(l._layout.w == "10c" and l._layout.h == "1fr")
  assert(l._layout.min_w == "2c" and l._layout.max_h == "5c")
  assert(l._layout.weight == 2 and l._layout.gap == "1c" and l._layout.pad == "2c")
  assert(l._layout.order == 3 and l._layout.overflow == "scroll")
end)

test("a style with a bound value binds a style prop", function()
  clearCalls()
  local w = cairn.wm:window({ id = "s", title = "S" }, cairn.Label({ text = "x" }))
  local lbl2 = w.children[1]
  clearCalls()
  lbl2.style = { fill = "gmcp:Room.color", weight = "bold" }
  local p = lastCall("raw.wm.patch")
  local bound, styled = false, false
  for _, op in ipairs(p.args[2]) do
    if op.op == "bind" and op.prop == "fill" then bound = true end
    if op.op == "set_prop" and op.prop == "style" and op.value.weight == "bold" then styled = true end
  end
  assert(bound and styled, "fill bound and weight kept as a plain style")
end)

test("unbind and variants send patches", function()
  clearCalls()
  local w = cairn.wm:window({ id = "u", title = "U" }, cairn.Label({ text = "x" }))
  local lbl2 = w.children[1]
  lbl2:bind("text", "data:a.b")
  lbl2:unbind("text")
  lbl2:variants({ tui = { text = "t" } })
  assert(#callsTo("raw.wm.patch") == 3)
end)

test("the events of a list route to its select handler", function()
  local lst = cairn.List({ items = { "a" }, item = "name", title = "Things" })
  cairn.wm:window({ id = "ls", title = "L" }, lst) -- mounted, so events reach it
  local seen = nil
  lst:on("select", function(e) seen = e.item end)
  dispatchFn({ tree = "t1", node = lst.id, name = "select", value = "a" })
  assert(seen == "a", "select event carries the item")
end)

test("a pick carries its contact", function()
  local r = cairn.Radar({ id = "rad" })
  cairn.wm:window({ id = "rw", title = "R" }, r)
  local got = nil
  r:on("pick", function(e) got = e.contact end)
  dispatchFn({ tree = "t1", node = "rad", name = "pick", value = { id = 9 } })
  assert(got and got.id == 9, "pick carries the contact")
end)

test("console append keeps the newest max lines", function()
  local c = cairn.Console({ max = 2 })
  c:append("one")
  c:append("two")
  c:append(3)
  assert(#c._lines == 2 and c._lines[1] == "two" and c._lines[2] == "3")
  c:clear()
  assert(#c._lines == 0)
end)

test("the slider and lights and joystick patch their text", function()
  clearCalls()
  local w = cairn.wm:window({ id = "sj", title = "SJ" }, cairn.Slider({ value = 1 }), cairn.Joystick(), cairn.Lights({ names = { "a" } }))
  local sl, jy, lt = w.children[1], w.children[2], w.children[3]
  assert(sl.children[2].text == "1", "the slider label shows its value")
  sl:set(5)
  assert(sl.children[2].text == "5")
  jy:set(10, -10)
  assert(jy.text == "X   10  Y  -10", "joystick text: " .. tostring(jy.text))
  lt:set("a", true)
  assert(string.find(lt.text, "● a") ~= nil)
end)

test("a container clear removes every child", function()
  local s = cairn.Stack({})
  s:add("a", "b")
  s:clear()
  assert(#s.children == 0)
end)

test("dispose unmounts and forgets an element", function()
  local w = cairn.wm:window({ id = "dz", title = "DZ" }, cairn.Label({ id = "gone", text = "x" }))
  local lbl2 = w.children[1]
  lbl2:dispose()
  assert(cairn.wm:find("gone") == nil)
  assert(#w.children == 0)
end)

test("off removes a listener", function()
  local b = cairn.Button({ id = "off" })
  local n = 0
  local f = function() n = n + 1 end
  b:on("press", f)
  b:off("press", f)
  b:_emit({ type = "press" })
  assert(n == 0)
end)

test("the window manager reads heads, current and finds windows", function()
  assert(cairn.wm.heads[1].id == "h1")
  assert(cairn.wm.current.name == "main")
  assert(cairn.wm:find("console") ~= nil)
end)

test("screens take a build function once and tile windows", function()
  local built = 0
  local s = cairn.wm:screen("built", function() built = built + 1 end)
  cairn.wm:screen("built", function() built = built + 1 end)
  assert(built == 1, "build runs once")
  clearCalls()
  local w = cairn.wm:window({ id = "t", title = "T" })
  s:tile("row", w)
  assert(lastCall("raw.wm.tile").args[2] == "row")
  cairn.wm:show(s)
  assert(lastCall("raw.wm.show").args[1] == "built")
end)

test("setTheme accepts a theme or a name, and extend makes a theme", function()
  clearCalls()
  cairn.wm:setTheme("plain")
  assert(lastCall("raw.wm.theme.set").args[1] == "plain")
  cairn.wm:setTheme(cairn.themes.lcars)
  assert(lastCall("raw.wm.theme.set").args[1] == "lcars")
  local t = cairn.themes.lcars:extend({ name = "lcars-red" })
  assert(t.name == "lcars-red")
end)

test("a workspace status, title, enable, focus and close reach the host", function()
  clearCalls()
  local ws = cairn.workspace({ title = "W", status = { { id = "hp", text = "HP" } }, panes = { id = "root", children = { { id = "left", size = "20c", element = cairn.Label({ id = "lb" }) } } } })
  assert(lastCall("raw.workspace.open").args[1].status[1].id == "hp")
  ws:status("hp", "9")
  ws.title = "New"
  ws:enable("quit", false)
  ws:focus("left")
  ws:close()
  local ops = {}
  for _, c in ipairs(callsTo("raw.workspace.call")) do ops[#ops + 1] = c.args[2] end
  assert(table.concat(ops, ",") == "status,title,enable,focus,close", table.concat(ops, ","))
end)

test("a workspace status bar element supplies its segments", function()
  local bar = cairn.Statusbar({ { id = "x", text = "X" } })
  bar._props.segments = { { id = "x", text = "X" } }
  clearCalls()
  cairn.workspace({ title = "B", status = bar, panes = { element = cairn.Label({}) } })
  assert(lastCall("raw.workspace.open").args[1].status[1].text == "X")
end)

test("a window float, dock and focus reach the host", function()
  clearCalls()
  local w = cairn.wm:window({ id = "fl", title = "F" })
  w:float({ x = 3, y = "2c" })
  w:dockTo("left")
  w:focus()
  w:raise()
  w:minimise()
  w:restore()
  w:maximise()
  local floated = false
  for _, c in ipairs(callsTo("raw.wm.op")) do
    if c.args[2] == "float" and c.args[3].x == "3c" and c.args[3].y == "2c" then floated = true end
  end
  assert(floated, "float sends the position as wire lengths")
  assert(#callsTo("raw.wm.op") == 6, "six window operations")
  assert(#callsTo("raw.wm.focus") == 1)
end)

test("the element verb template runs on click for buttons", function()
  local b = cairn.Button({ id = "vb", verb = cairn.verb("go {to}", { to = "north" }) })
  local node = b:_node()
  assert(node.on.click.command == "go {to}" and node.on.click.args.to == "north")
end)

test("the Element base fallback props, data and computed var scopes", function()
  local l = cairn.Label({ text = "x" })
  local ps = l:_apply("tooltip", "hint")
  assert(ps[1].prop == "tip" and ps[1].value == "hint")
  local ps2 = l:_apply("variants", { tui = { color = "red" } })
  assert(ps2[1].value.tui.color == "red")
  local ps3 = l:_apply("verb", cairn.verb("look"))
  assert(l._on.click.command == "look" and #ps3 == 0)
end)

test("requiresEngine states the engine the library needs, as in cairn-js", function()
  assert(cairn.requiresEngine == ">=0.1.0-beta9")
end)

print(string.format("cairn lua behaviour: %d passed, %d failed", passed, failed))
if failed > 0 then error(tostring(failed) .. " behaviour test(s) failed") end
