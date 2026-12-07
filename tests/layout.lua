-- SPDX-License-Identifier: GPL-3.0-or-later
-- cairn.layout tests: the shared vectors (tests/vectors/layout/*.json) and the builder calls.
-- Run: cd tools/luarun && GOWORK=off go run . ../.. tests/layout.lua   (the twin of tests/layout.mjs)
-- A vector is a compiled layout, a recording host (`host.expr`: the function names of its expression language), steps, and the exact normalised log of host calls that must
-- result. The harness here is the Lua port of tests/layout_harness.mjs: the same rules, steps and log ops.

local ROOT = rawget(_G, "CAIRN_ROOT") or "."
local H = dofile(ROOT .. "/tests/harness.lua")
local json = dofile(ROOT .. "/tests/json.lua")

local function sortedKeys(t)
  local ks = {}
  for k in pairs(t) do ks[#ks + 1] = k end
  table.sort(ks)
  return ks
end

local function deepcopy(v)
  if type(v) ~= "table" then return v end
  local o = {}
  for k, x in pairs(v) do o[k] = deepcopy(x) end
  return o
end

-- ---- rules: stand in for script functions ----
local RULES = { "const", "get", "arg", "eq", "concat", "upper", "obj", "not" }
local function isArr(t) return #t > 0 and next(t, #t) == nil end

local lookup -- set after the library loads (cairn.layout.lookup, which counts array indexes from 0)

local function str(v)
  if type(v) == "number" then return string.format("%.14g", v) end
  return tostring(v)
end

local function evalRule(r, data, arg)
  if type(r) ~= "table" or isArr(r) then return r end
  local k
  for _, x in ipairs(RULES) do
    if r[x] ~= nil then k = x break end
  end
  if not k then return r end
  local function ev(x) return evalRule(x, data, arg) end
  if k == "const" then return r.const end
  if k == "get" then
    local i = string.find(r.get, ":", 1, true)
    return lookup(data[string.sub(r.get, 1, i - 1)], string.sub(r.get, i + 1))
  end
  if k == "arg" then return lookup(arg, r.arg) end
  if k == "eq" then return json.encode(ev(r.eq[1])) == json.encode(ev(r.eq[2])) end
  if k == "concat" then
    local out = {}
    for i, x in ipairs(r.concat) do
      local v = ev(x)
      out[i] = (v == nil) and "" or str(v)
    end
    return table.concat(out)
  end
  if k == "upper" then
    local v = ev(r.upper)
    return string.upper(v == nil and "" or str(v))
  end
  if k == "not" then return not ev(r["not"]) end
  if k == "obj" then
    local o = {}
    for key, x in pairs(r.obj) do o[key] = ev(x) end
    return o
  end
end

local function toFns(rules)
  local out = {}
  for name, r in pairs(rules or {}) do out[name] = function(data, arg) return evalRule(r, data, arg) end end
  return out
end

-- ---- normalised host calls ----
local function normNode(n)
  local o = { id = n.id, widget = n.widget }
  if n.props and next(n.props) ~= nil then o.props = n.props end
  if n.bind and next(n.bind) ~= nil then o.bind = n.bind end
  if n.layout and next(n.layout) ~= nil then o.layout = n.layout end
  o.on = sortedKeys(n.on or {})
  if n.children and #n.children > 0 then
    o.children = {}
    for i, c in ipairs(n.children) do o.children[i] = normNode(c) end
  end
  return o
end

local function normPatch(p)
  if p.sub then
    local o = {}
    for k, v in pairs(p) do o[k] = v end
    o.sub = normNode(p.sub)
    return o
  end
  return p
end

local function runVector(v)
  local log = {}
  local dispatch = nil
  local animN = 0
  local wire = deepcopy(v.data or {})
  local function put(op, rest)
    local e = { op = op }
    for k, x in pairs(rest or {}) do e[k] = deepcopy(x) end
    log[#log + 1] = e
  end
  local raw = {
    callback = function(fn) dispatch = fn return "cb1" end,
    catalogue = function()
      return { button = { "click" }, list = { "select" }, table = { "select" }, console = { "select" }, label = { "show", "hide", "change" }, art = { "hit" }, stack = {} }
    end,
    wm = {
      window = function(_, node) put("window", { node = normNode(node) }) return { id = "w1", tree = "t1" } end,
      patch = function(_, patches)
        local out = {}
        for i, p in ipairs(patches) do out[i] = normPatch(p) end
        put("patch", { patches = out })
      end,
      data = { set = function(path, value) put("data.set", { path = path, value = value }) end, get = function() return nil end },
      theme = { state = function(name) put("theme.state", { name = name }) end },
      op = function() end, focus = function() end, frame = function() return "tf1" end, tile = function() end, show = function() end, screen = function() end, on = function() end,
      info = function() return { windows = {}, heads = {}, current = "main", reducedMotion = false } end,
    },
  }
  if v.host and v.host.anim then
    raw.anim = {
      tween = function() return "a0" end, pause = function() end, resume = function() end, done = function() end,
      effect = function(target, name, opts) put("anim.effect", { target = target, name = name, opts = opts }) animN = animN + 1 return "a" .. animN end,
      stop = function(id) put("anim.stop", { id = id }) end,
    }
  end
  if v.host and v.host.expr then raw.expr = { functions = v.host.expr } end
  if v.host and v.host.strict then raw.canvas = function() return false end end
  local ui = { _raw = raw }
  if v.host and v.host.art then
    ui.art = {
      part = function(id, ref, attrs) put("art.part", { id = id, ref = ref, attrs = attrs }) end,
      ["repeat"] = function(id, ref, rows) put("art.repeat", { id = id, ref = ref, rows = rows }) end,
      hit = function(id, ref, opts) put("art.hit", { id = id, ref = ref, opts = opts }) end,
      effect = function(id, ref, name, opts) put("art.effect", { id = id, ref = ref, name = name, opts = opts }) animN = animN + 1 return "e" .. animN end,
      stop = function(id) put("art.stop", { id = id }) end,
    }
  end
  local cairn = H.load({ ui = ui, log = H.quietLog, gmcp = { supportReport = function(pkg, items) put("report", { pkg = pkg, items = items }) end } })
  lookup = cairn.layout.lookup
  for _, d in ipairs(v.defs or {}) do cairn.layout.defineWidget(d) end
  local views, nviews = {}, 0
  for k, x in pairs(v.views or {}) do views[k] = { layout = x.layout, fns = toFns(x.fns) } nviews = nviews + 1 end
  local opts = {
    data = function(pkg) return wire[pkg] end,
    fns = toFns(v.fns),
    send = function(verb, args) put("send", { verb = verb, args = args }) end,
    onShow = function(view) put("show", { view = view }) end,
    views = nviews > 0 and views or nil,
    viewOrder = v.views and json.order[v.views] or nil,
    recolour = v.recolour,
    themeState = v.themeState,
  }
  local layout
  cairn.batch(function()
    layout = cairn.layout.load(v.layout, opts)
    cairn.wm:window({ id = "main" }, layout.root)
  end)
  cairn.flush()
  for i, s in ipairs(v.steps or {}) do
    put("step", { n = i })
    cairn.batch(function()
      if s.data then
        for _, k in ipairs(sortedKeys(s.data)) do wire[k] = deepcopy(s.data[k]) end
        layout:refresh()
      end
      if s.ui then for _, k in ipairs(sortedKeys(s.ui)) do cairn.layout.ui.set(k, s.ui[k]) end end
      if s.publish then for _, k in ipairs(sortedKeys(s.publish)) do cairn.layout.publish(k, s.publish[k]) end end
      if s.event then dispatch({ tree = "t1", node = s.event.node, name = s.event.name, value = s.event.value }) end
      if s.hit then
        local h = s.hit
        if v.host and v.host.art then
          dispatch({ tree = "t1", node = h.node, name = "hit", value = { ref = h.ref, key = h.key, x = h.x, y = h.y, ["repeat"] = h["repeat"], value = h.value } })
        else
          local colon = string.find(h.node, ":", 1, true) or 0
          layout:element(string.sub(h.node, colon + 1)):fire(h.ref, { x = h.x, y = h.y })
        end
      end
      if s.show then layout:show(s.show) end
      if s.refresh then layout:refresh() end
    end)
    cairn.flush()
  end
  return log
end

local dir = ROOT .. "/tests/vectors/layout"
local n = 0
local only = rawget(_G, "ONLY")
for _, f in ipairs(json.vectorFiles(dir)) do
  local v = json.decode(json.readfile(dir .. "/" .. f))
  if not only or v.name == only then
    local ok, got = xpcall(function() return runVector(v) end, function(e) return tostring(e) .. "\n" .. debug.traceback() end)
    if not ok then error(v.name .. ": " .. tostring(got), 0) end
    local same, why = json.equal(got, v.expect)
    if not same then
      print("GOT:  " .. json.encode(got))
      print("WANT: " .. json.encode(v.expect))
      error(v.name .. ": the host-call log differs at " .. tostring(why), 0)
    end
    n = n + 1
  end
end
print("layout: " .. n .. " vectors ok")

-- ---- the builder calls, on a fresh instance with a native-art host ----
local alog = {}
local function native(extraRaw)
  local raw = {
    callback = function() return "cb" end,
    catalogue = function() return { art = { "hit" } } end,
    wm = {
      window = function() return { id = "w", tree = "t" } end, patch = function() end,
      data = { set = function() end, get = function() end }, theme = { state = function() end },
      info = function() return { windows = {}, heads = {}, current = "main" } end,
      op = function() end, focus = function() end, frame = function() end, tile = function() end, show = function() end, screen = function() end, on = function() end,
    },
  }
  for k, x in pairs(extraRaw or {}) do raw[k] = x end
  return {
    ui = {
      _raw = raw,
      art = {
        part = function(...) alog[#alog + 1] = { "part", ... } end,
        ["repeat"] = function(...) alog[#alog + 1] = { "repeat", ... } end,
        hit = function(...) alog[#alog + 1] = { "hit", ... } end,
        effect = function() return "e1" end,
        stop = function() end,
      },
    },
    log = H.quietLog,
    gmcp = { supportReport = function() end },
  }
end
local c = H.load(native())
local L = c.layout
local function throwsCode(fn, code, what)
  local ok, e = pcall(fn)
  assert(not ok, what .. ": expected an error")
  assert(type(e) == "table" and e.code == code, what .. ": expected " .. code .. ", got " .. tostring(type(e) == "table" and e.code or e))
end

-- palettes: static tokens apply under every palette; edge and off modes
local pal = L.palette({ by = { pkg = "S", path = "alert" }, default = "green", sets = { green = { a = "1", b = "2" }, red = { a = "9", b = "8" } }, edge = { "b" } }, { static = "s" })
assert(pal.key == "green")
assert(json.equal(pal:resolved(), { static = "s", a = "1", b = "2" }))
assert(pal:use("red") == true)
assert(json.equal(pal:resolved(), { static = "s", a = "9", b = "8" }))
pal.recolour = "edge"
assert(json.equal(pal:resolved(), { static = "s", a = "1", b = "8" }))
pal.recolour = "off"
assert(json.equal(pal:resolved(), { static = "s", a = "1", b = "2" }))
assert(pal:use("unknown") == true, "an unknown name chooses the default")
assert(pal.key == "green")
local seen = {}
pal:follow("a", function(v) seen[#seen + 1] = v end)
assert(json.equal(seen, { "1" }))

-- local data: publish and ui
L.publish("View", { a = { b = { 1, 2 } } })
assert(L.lookup({ a = { b = { 1, 2 } } }, "a.b.1") == 2)
L.ui.set("tab.command", "ops")
assert(L.ui.get("tab.command") == "ops")
assert(L.ui.get("missing.path") == nil)

-- row lists: arrays key by name else index; objects sort numerically
local function keys(rows) local k = {} for i, r in ipairs(rows) do k[i] = r.key end return k end
assert(json.equal(keys(L.rowList({ { name = "a" }, { x = 1 } })), { "a", "1" }))
assert(json.equal(keys(L.rowList({ ["10"] = 1, ["9"] = 2, b = 3 })), { "9", "10", "b" }))

-- art: parts are remembered and applied at mount; a hit can be fired; a second hit for a ref replaces the first
local art = L.art({ src = "x.svg", alt = "x" })
art:part("g", { fill = "#fff" }):part("g", { opacity = 0.5 })
assert(json.equal(art:parts("g"), { fill = "#fff", opacity = 0.5 }))
local hits = 0
L.hit(art, "g", { name = "G" }, function() hits = hits + 1 end)
L.hit(art, "g", { name = "G2" }, function() hits = hits + 10 end)
art:fire("g")
assert(hits == 10)
c.wm:window({ id = "w1" }, art)
c.flush()
local function some(pred) for _, e in ipairs(alog) do if pred(e) then return true end end return false end
assert(some(function(e) return e[1] == "part" and e[3] == "g" and e[4].fill == "#fff" and e[4].opacity == 0.5 end), "a part set before mount is applied at mount")
assert(some(function(e) return e[1] == "hit" and e[4].name == "G2" end), "the replaced hit is the one registered")
assert(art["repeat"] == art.repeatGroup, "repeat is also reachable as a['repeat']")

-- slots: fill and clear
local slot = L.slot({ region = "main" })
assert(slot.region == "main")
local lay = L.load({ format = 1, kind = "layout", id = "tiny", screens = { { id = "s", root = { { w = "label", props = { text = "x" } } } } } })
slot:fill(lay)
assert(slot.content == lay)
assert(#slot.children == 1)
slot:fill(nil)
assert(#slot.children == 0)

-- errors
throwsCode(function() L.load({}) end, "BAD_LAYOUT", "load {}")
throwsCode(function() L.load({ format = 1, kind = "layout", id = "x" }) end, "BAD_LAYOUT", "no screens member")
assert(pcall(function() L.load({ format = 1, kind = "layout", id = "x", screens = {} }) end), "a screen is never refused")
throwsCode(function() L.defineWidget({}) end, "BAD_WIDGET_DEF", "defineWidget {}")
assert(json.equal(L.defineWidgets({ defs = { { id = "a.b", art = "x.svg" } } }), { "a.b" }))
assert(json.equal(L.widgetDefs(), { "a.b" }))
assert(json.equal(L.defineWidgets('<widget-defs format="1"><widget-def id="z.y" fallback="list"><art src="y.svg"/></widget-def></widget-defs>'), { "z.y" }))

-- textport="none" outside a slot is mounted all the same (a screen is never refused)
local none = { format = 1, kind = "layout", id = "none", screens = { { id = "s", textport = "none", root = { { w = "label", props = { text = "x" } } } } } }
local win = c.wm:window({ id = "w2" })
assert(pcall(function() L.load(none):mount(win) end), "mount textport=none")
assert(pcall(function() L.slot():fill(L.load(none)) end))
local parsed = L.parseXML('<layout id="n"><screen id="s" textport="none"><label text="x"/></screen></layout>')
assert(parsed.screens[1].textport == "none")
assert(#L.parseXML('<layout id="e"/>').screens == 0)
assert(#L.parseXML('<layout id="e"><screen id="s"/></layout>').screens[1].root == 0)

-- an empty screen: the compiler writes `root: null`
assert(pcall(function() L.load({ format = 1, kind = "layout", id = "empty", screens = { { id = "s" } } }) end))

-- the gauge's orientation is checked, and `label` is shown as the gauge's text
throwsCode(function() c.Gauge({ orientation = "diagonal" }) end, "UNKNOWN_ORIENTATION", "gauge orientation")

-- loadSource: the compiled form wins over the XML beside it; a host reader reads XML that has none
local xml = '<layout id="ls"><screen id="s"><label text="x"/></screen></layout>'
local good = L.parseXML(xml)
assert(L.loadSource({ xml = xml, compiled = good }).source == "compiled")
local stale = L.parseXML(xml)
stale.sourceFnv = "00000000"
assert(L.loadSource({ xml = xml, compiled = stale }).source == "compiled", "the XML beside a compiled form is ignored")
assert(L.loadSource({ xml = xml }).source == "parsed")
throwsCode(function() L.loadSource({}) end, "BAD_LAYOUT", "loadSource {}")
local called = 0
local c2 = H.load(native({ layout = { parse = function(text) called = called + 1 return good end } }))
assert(c2.layout.loadSource({ xml = xml }).source == "native" and called == 1, "the host's reader is used when it has one")

-- fnv1a: known values (the same as cairn-js and the Go compiler)
assert(L.fnv1a("") == "811c9dc5", L.fnv1a(""))
assert(L.fnv1a("a") == "e40c292c", L.fnv1a("a"))
assert(L.fnv1a("foobar") == "bf9cf968", L.fnv1a("foobar"))

-- ---- A11: the script evaluation of filters and templates (the reference's template_test.go cases) ----
local wireDocs = {
  ["Space.Ship.Status"] = { name = "SS Booty King", shields_pct = 0, power_pct = 99.6, hull = { cur = 806.16, max = 875 } },
  ["Space.Power"] = { pools = { total_w = 6.4e9, aux_w = 150 } },
}
local function rd(pkg, path) return L.lookup(wireDocs[pkg], path) end
local function T(text)
  return L.parseXML('<layout id="t"><screen id="s"><label text="' .. text .. '"/></screen></layout>').screens[1].root[1].props.text
end
local cases = {
  { "{@Space.Ship.Status:name|upper}", "SS BOOTY KING" },
  { "{@Space.Ship.Status:name|lower}", "ss booty king" },
  { "{@Space.Ship.Status:none|default:été Ωμέγα ß|upper}", "ÉTÉ ΩΜΈΓΑ SS" },
  { "{@Space.Ship.Status:none|default:ÀÇÑ МИР|lower}", "àçñ мир" },
  { "{@Space.Ship.Status:name|map:SS Booty King=flagship}", "flagship" },
  { "{@Space.Ship.Status:name|map:other=x}", "" },
  { "SHLD {@Space.Ship.Status:shields_pct|%d}%", "SHLD 0%" },
  { "PWR {@Space.Ship.Status:power_pct|%d}%", "PWR 100%" },
  { "HULL {@Space.Ship.Status:hull.cur|%d}/{@Space.Ship.Status:hull.max|%d}", "HULL 806/875" },
  { "{@Space.Ship.Status:hull.cur|%.1f}", "806.2" },
  { "{@Space.Power:pools.total_w|si:W}", "6.4 GW" },
  { "{@Space.Power:pools.aux_w|si:W}", "150 W" },
  { "{@Space.Power:pools.aux_w|%.0f}", "150" },
  { "CORE {@Space.Ship.Status:core_pct|%d|default:-}%", "CORE -%" },
  { "{@Space.Ship.Status:missing|default:none}", "none" },
  { "{@Space.Ship.Status:missing|upper}x", "x" },
  { "{@Space.Ship.Status:name|%d}", "SS Booty King" },
}
for _, cs in ipairs(cases) do assert(L.renderTemplate(T(cs[1]), rd) == cs[2], cs[1] .. " -> " .. tostring(L.renderTemplate(T(cs[1]), rd))) end
local function one(x, filter) return L.renderTemplate({ bind = { pkg = "A", path = "x" }, filters = { filter } }, function() return x end) end
assert(one(2.5, "%.0f") == "2", "a tie rounds to even, as the reference")
assert(one(-2.5, "%.0f") == "-2")
assert(one(0.25, "%.1f") == "0.2")
assert(one(-2.5, "%d") == "-3", "%d rounds half away from zero")
assert(one(-1500, "si:m") == "-1.5 km")
assert(one(40, "si:m") == "40 m")
-- an unknown filter is not an error of the converter: the text stays fixed
assert(T("{@A:x|shout}") == "{@A:x|shout}")
-- the native expressions
local function src(pkg, path) return (pkg == "Nav" and "data:" or "gmcp:") .. pkg .. "." .. path end
local FULLF = { "upper", "lower", "fmt", "si", "str", "round" }
assert(L.templateExpr(T("SHLD {@Space.Ship.Status:shields_pct|%d|default:-}%"), FULLF, src).expr == "'SHLD ' + (fmt(v1, 0) == null || fmt(v1, 0) == '' ? '-' : fmt(v1, 0)) + '%'")
assert(L.templateExpr(T("{@Space.Power:pools.total_w|si:W}"), FULLF, src).expr == "si(v1, 'W')")
assert(json.equal(L.templateExpr(T("{@Nav:active.title|upper} VIEW"), FULLF, src), { expr = "'' + upper(v1) + ' VIEW'", vars = { v1 = "data:Nav.active.title" } }))
assert(L.templateExpr(T("{@A:x|%d}"), { "str", "round" }, src).expr == "str(round(v1))")
assert(L.templateExpr(T("{@A:x|%.1f}"), { "str", "round" }, src) == nil)
assert(L.templateExpr(T("{@A:x|si:W}")) == nil)
assert(L.templateExpr(T("a {@A:x} b {@A:x|upper}")).expr == "'a ' + v1 + ' b ' + upper(v1)")
assert(L.templateExpr(T("it's {@A:x}"), FULLF, src).expr == "'it\\'s ' + v1")

print("layout: builder calls ok")
