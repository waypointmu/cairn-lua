-- SPDX-License-Identifier: GPL-3.0-or-later
-- cairn.widget tests: the shared vectors (tests/vectors/widget/*.json, the contract with cairn-js: the same steps must give
-- the same host-call log and the same WidgetInfo), the templates against layout-core's golden file, and the examples of
-- docs/widget.md. The harness is the Lua port of cairn-js tests/widget_harness.mjs.
-- Run: lua tests/widget.lua   (or: cd tools/luarun && GOWORK=off go run . ../.. tests/widget.lua)

local ROOT = rawget(_G, "CAIRN_ROOT") or "."
local H = dofile(ROOT .. "/tests/harness.lua")
local json = dofile(ROOT .. "/tests/json.lua")
local unpack = table.unpack or unpack
local loadchunk = loadstring or load

local function deepcopy(v)
  if type(v) ~= "table" then return v end
  local o = {}
  for k, x in pairs(v) do o[k] = deepcopy(x) end
  return o
end

local function sortedKeys(t)
  local ks = {}
  for k in pairs(t) do ks[#ks + 1] = k end
  table.sort(ks)
  return ks
end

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

local FORMATS = {
  hpline = function(v) return "HP " .. v.hp .. "/" .. v.maxhp end,
  lines = function(v)
    local out = {}
    for i, n in ipairs(v.names) do out[i] = "seen " .. n end
    return out
  end,
  rowsOf = function(v)
    local out = {}
    for i, n in ipairs(v.names) do out[i] = { text = n, kind = "name" } end
    return out
  end,
  barsOf = function(v) return { hp = { value = v.hp, max = v.maxhp } } end,
}

local function convert(opts)
  local o = deepcopy(opts)
  local m = o.match
  if type(m) == "table" and m[1] == nil then
    if m.words then o.match = m.words
    elseif m.pattern then o.match = m.pattern.lua
    elseif m.fn == "contains" then o.match = function(t) if string.find(t, m.arg, 1, true) then return "* " .. t end return false end
    elseif m.fn == "who" then
      o.match = function(t)
        local who, said = string.match(t, "^(%w+) says: (.*)$")
        if who then return { who = who, text = said } end
        return false
      end
    end
  end
  if o.time == "fixed" then o.time = function() return "12:00" end end
  if type(o.format) == "string" then o.format = FORMATS[o.format] end
  if type(o.gmcp) == "table" and type(o.gmcp.format) == "string" then o.gmcp.format = FORMATS[o.gmcp.format] end
  if o.tick == "count" then
    local n = 0
    o.tick = function(w) n = n + 1 w:set("tick " .. n) end
  end
  return o
end

local lastCairn
local function runVector(v)
  local log = {}
  local function put(op, rest)
    local e = { op = op }
    for k, x in pairs(rest or {}) do e[k] = deepcopy(x) end
    log[#log + 1] = e
  end
  local taken = {}
  for _, id in ipairs(v.preTaken or {}) do taken[id] = true end
  local wmHandler = nil
  local seq = 0
  local listeners, gmcpSubs, timers, pending = {}, {}, {}, {}
  local kv = {}
  for k, x in pairs(v.store or {}) do kv[k] = deepcopy(x) end
  local function prefix(t) return (string.find(t, "^cairn%.widget") and string.gsub(t, ":.*$", "") or "?") end
  local raw = {
    wm = {
      window = function(spec, node)
        if taken[spec.id] then error('wm: window id "' .. spec.id .. '" is taken', 0) end
        taken[spec.id] = true
        put("window", { spec = spec, node = normNode(node) })
        return { id = spec.id, tree = "t" .. spec.id }
      end,
      op = function(id, name)
        put("wm.op", { id = id, name = name })
        if name == "close" then
          taken[id] = nil
          if wmHandler then wmHandler({ kind = "window", detail = "close", window = id }) end
        end
      end,
      patch = function() end,
      info = function() return { windows = {}, heads = {}, current = "main", reducedMotion = false } end,
      on = function(fn) wmHandler = fn end,
      focus = function() end, frame = function() return "tf1" end, tile = function() end, show = function() end, screen = function() end,
      data = { set = function(path, value) put("data.set", { path = path, value = value }) end, get = function() return nil end },
      theme = { get = function() return { current = "t" } end, set = function() end, state = function() end },
    },
    callback = function() return "cb" end,
    catalogue = function() return { button = { "click" }, list = { "select" }, table = { "select" }, log = {}, label = { "show", "hide", "change" }, stack = {} } end,
    workspace = {},
  }
  local host = {
    ui = { _raw = raw },
    log = {
      error = function(t) put("log", { level = "error", text = prefix(t) }) end,
      warn = function(t) put("log", { level = "warn", text = prefix(t) }) end,
      info = function() end,
    },
    gmcp = {
      supportReport = function() end,
      on = function(name, fn) seq = seq + 1 gmcpSubs[seq] = { name = name, fn = fn } put("gmcp.on", { name = name }) return seq end,
      off = function(h) gmcpSubs[h] = nil put("gmcp.off") end,
      get = function() end, tree = function() return {} end, replayed = function() return false end,
    },
    on = function(event, fn)
      seq = seq + 1
      listeners[seq] = { event = event, fn = fn }
      put("line.listen")
      return seq
    end,
    cancel = function(h)
      if listeners[h] then listeners[h] = nil put("line.unlisten") end
      if timers[h] then timers[h] = nil put("timer.cancel") end
    end,
    send = function(t) put("send", { text = t }) return true end,
    after = function() seq = seq + 1 return seq end,
    timer = function(spec) seq = seq + 1 timers[seq] = spec.fn put("timer.every", { ms = math.floor(spec.every * 1000 + 0.5) }) return seq end,
    store = { kv = {
      get = function(k, cb)
        put("store.get", { key = k })
        if cb then pending[#pending + 1] = function() cb(kv[k]) end end
        return kv[k]
      end,
      set = function(k, val, cb) kv[k] = deepcopy(val) put("store.set", { key = k, value = val }) if cb then cb() end end,
    } },
  }
  local cairn = H.load(host)
  lastCairn = cairn
  local W = cairn.widget
  local mine = {}
  local cur = nil
  local handles = {}
  local function settle()
    cairn.flush()
    while #pending > 0 do
      local fn = table.remove(pending, 1)
      fn()
    end
    cairn.flush()
  end
  if v.registrar then
    W.setRegistrar(function(info)
      put("register", { info = info })
      local h = {}
      h.onToggle = function(f) h.f = f end
      h.update = function(i) put("update", { info = i }) end
      h.remove = function() put("unregister") end
      handles[#handles + 1] = h
      return h
    end)
  end
  W.onChange(function(e) put("change", { type = e.type, id = e.id, reason = e.reason }) end)
  local n = 0
  for _, s in ipairs(v.steps) do
    n = n + 1
    put("step", { n = n })
    if s.make then
      local kind, opts = s.make[1], s.make[2]
      local ok, res = pcall(W[kind], convert(opts))
      if ok then
        cur = res
      else
        put("error", { code = type(res) == "table" and res.code or tostring(res) })
        cur = nil
      end
      if s.as then mine[s.as] = cur end
    end
    if s.use then cur = mine[s.use] end
    if s.script then
      local chunk = assert(loadchunk("local cairn = ...\n" .. s.script.lua))
      chunk(cairn)
    end
    if s.line ~= nil then
      local copy = {}
      for h, l in pairs(listeners) do copy[#copy + 1] = { h = h, l = l } end
      table.sort(copy, function(a, b) return a.h < b.h end)
      for _, c in ipairs(copy) do if c.l.event == "line" then c.l.fn(s.line) end end
    end
    if s.gmcp then
      local copy = {}
      for h, sub in pairs(gmcpSubs) do copy[#copy + 1] = { h = h, sub = sub } end
      table.sort(copy, function(a, b) return a.h < b.h end)
      for _, c in ipairs(copy) do if c.sub.name == s.gmcp.name then c.sub.fn(s.gmcp.value) end end
    end
    if s.timer then
      local copy = {}
      for h, fn in pairs(timers) do copy[#copy + 1] = { h = h, fn = fn } end
      table.sort(copy, function(a, b) return a.h < b.h end)
      for _, c in ipairs(copy) do c.fn() end
    end
    if s.call then
      local ok, res = pcall(function() return cur[s.call[1]](cur, unpack(s.call, 2, #s.call)) end)
      if not ok then
        put("error", { code = type(res) == "table" and res.code or tostring(res) })
      elseif s.call[1] == "setInfo" then
        put("result", { value = res == cur and "self" or res })
      end
    end
    if s.info then put("info", { info = cur:info() }) end
    if s.all then
      local ids = {}
      for i, info in ipairs(W.list()) do ids[i] = info.id end
      put("all", { list = ids })
    end
    if s.header then put("header", { text = (string.gsub(W.header(cur:info()), "^%-%- ", "")) }) end
    if s.userClose then
      taken["widget." .. cur.id] = nil
      wmHandler({ kind = "window", detail = "close", window = "widget." .. cur.id })
    end
    if s.click then cur:layout():event(s.click, "click") end
    if s.toggle ~= nil then handles[#handles].f(s.toggle, "") end
    settle()
  end
  return log
end

local dir = ROOT .. "/tests/vectors/widget"
local n = 0
local only = rawget(_G, "ONLY")
local docs = json.readfile(ROOT .. "/docs/widget.md")
for _, f in ipairs(json.vectorFiles(dir)) do
  if f ~= "templates.json" then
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
      if string.find(v.name, "^example%-") then
        assert(string.find(docs, v.steps[1].script.lua, 1, true), v.name .. ": docs/widget.md holds the example exactly")
      end
      n = n + 1
    end
  end
end
print("widget: " .. n .. " vectors ok")

-- the templates are layout-core's, byte for byte
local golden = json.decode(json.readfile(dir .. "/templates.json"))
local c = lastCairn
local T = c.widget._templates
for _, g in ipairs(golden) do
  assert(T.widgetXml(g.kind, g.spec) == g.xml, g.name .. ": xml")
  local same, why = json.equal(T.widgetDoc(g.kind, g.spec), g.doc)
  assert(same, g.name .. ": doc " .. tostring(why))
  assert(T.layoutId(g.spec.id) == g.layoutId and T.dataName(g.spec.id) == g.dataName and T.windowId(g.spec.id) == g.windowId, g.name .. ": ids")
end
print("widget: " .. #golden .. " templates equal layout-core's")
local ok, e = pcall(T.widgetXml, "bars", { id = "x", bars = { { id = "a", colour = "#ff0000" } } })
assert(not ok and e.code == "BAD_OPTION", "a colour literal is refused")

-- gag needs cairn.triggers, which this host does not have
do
  local ok2, e2 = pcall(c.widget.log, { id = "g", match = { "spam" }, gag = true })
  assert(not ok2 and e2.code == "UNSUPPORTED", "gag raises UNSUPPORTED without triggers")
  print("widget: gag is UNSUPPORTED here")
end
