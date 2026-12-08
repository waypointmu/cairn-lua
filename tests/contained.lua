-- SPDX-License-Identifier: GPL-3.0-or-later
-- The cairn a contained scope gets, over the real Mudlet host with Mudlet itself stood in for
-- (tests/fakemudlet.lua): what it can build, that release takes all of it back, and attacks on it.
--   cd tools/luarun && go run . ../.. tests/contained.lua

local ROOT = rawget(_G, "CAIRN_ROOT") or "."
local H = dofile(ROOT .. "/tests/harness.lua")
local M = dofile(ROOT .. "/tests/fakemudlet.lua")()
H.installSearcher()
H.reset()
local cairn = require("cairn")
local contained = require("cairn.contained")
local realAbi = require("cairn.host")

local passed, failed = 0, 0
local function ok(c, what)
  if c then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end
end
local function raises(fn, text, what)
  local good, err = pcall(fn)
  ok(not good and tostring(err):find(text, 1, true) ~= nil, what .. ": " .. tostring(err))
end

local PNG = "\137PNG fake"
local FILES = {
  ["art/ship.png"] = PNG,
  ["art/ok.svg"] = [[<svg><rect fill="url(#a)"/><use href="#b"/></svg>]],
  ["art/spy.svg"] = [[<svg><image href="/etc/passwd"/></svg>]],
  ["layouts/main.layout.xml"] = [[<?xml version="1.0"?>
<layout format="1" id="main" version="1.0.0"><screen id="main"><vbox>
  <label id="who" text="{fn:who}"/>
  <button id="go" text="LAYOUTGO"><on event="click" cmd="rest" args='{"for":"{@UI:n}"}'/></button>
</vbox></screen></layout>]],
}

local logs = {}
local function scope(name, allow, files, onError)
  local s = cairn.scope({ name = name, allow = allow, onError = onError,
    log = function(level, text) logs[#logs + 1] = level .. " " .. text end,
    files = {
      read = function(p) return (files or FILES)[p] end,
      path = function(p) return (files or FILES)[p] and ("/pkg/" .. name .. "/" .. p) or nil end,
    } })
  return s
end
local function logged(text)
  for _, l in ipairs(logs) do if l:find(text, 1, true) then return true end end
  return false
end
-- Runs source as the package would: compiled into the scope's own environment, with require("cairn").
local function run(s, source)
  local env = s:env()
  env.require = function(n) return s:library(n) end
  env.report = {}
  s:load("local cairn = require('cairn')\n" .. source, "@" .. s.name, env)()
  return env.report, env
end
local function click(text)
  local found = M.find(text)
  for _, o in ipairs(found) do
    if o.click then o.click() return true end
  end
  return false
end
local function anywhere(list, text)
  for _, v in ipairs(list) do if tostring(v):find(text, 1, true) then return true end end
  return false
end

-- The manager's own window, which no package may touch.
local mine = cairn.wm:window({ id = "gmcpkg", title = "Packages" }, cairn.Label({ id = "who", text = "MANAGER" }))
cairn.data.set("secret", "MANAGERSECRET")
local base = { live = M.size(), handlers = 0, timers = 0 }
local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
base.handlers = count(M.handlers)

-- ---------------------------------------------------------------------------------------------
-- The same names, and a window of many widgets whose events work.

local FULL = [[
  report.clicks, report.sel, report.slid = 0, {}, {}
  local win = cairn.wm:window({ id = "gmcpkg", title = "Bridge", size = { w = 60, h = 30 } },
    cairn.Menubar({ { label = "Ship", items = { { label = "Dock", command = "dock" } } } }),
    cairn.Label({ id = "who", text = "PACKAGEWINDOW" }),
    cairn.Gauge({ id = "hp", value = 40, max = 100, label = "Hull" }),
    cairn.Stack({ dir = "row" },
      cairn.Button({ id = "b", text = "PRESSME" }),
      cairn.Toggle({ text = "SHIELDS" })),
    cairn.List({ id = "list", items = { { text = "ROWONE", value = 1 } } }),
    cairn.Tree({ items = { { text = "BRANCH", children = { { text = "LEAF" } } } } }),
    cairn.Table({ items = { { name = "kestrel" } }, columns = { "name" } }),
    cairn.Input({ id = "in" }),
    cairn.Editor({ value = "notes" }),
    cairn.Tabs({}, cairn.Label({ text = "PAGEONE" }), cairn.Label({ text = "PAGETWO" })),
    cairn.Grid({ cols = 2 }, "cell a", "cell b"),
    cairn.Split({}, "left", "right"),
    cairn.Frame({ top = "TOPBAND" }, "inside"),
    cairn.Slider({ value = 5, onChange = function(v) report.slid[#report.slid + 1] = v end }),
    cairn.Graph({}), cairn.Lights({ names = { "a" } }), cairn.Joystick({}),
    cairn.Radar({ contacts = { { id = "x", bearing = 0, range = 1 } } }),
    cairn.Log({}), cairn.Elbow({ text = "ELBOW" }), cairn.Band({ text = "BAND" }),
    cairn.Statusbar({ { id = "s", text = "STATUS" } }), cairn.Scene({ alt = "SCENE" }))
  win:find("b"):on("press", function() report.clicks = report.clicks + 1; win:find("who").text = "CLICKED" end)
  win:find("list"):on("select", function(e) report.sel[#report.sel + 1] = e.value end)
  win:find("hp"):animate({ value = 90 }, { ms = 100, onDone = function() report.animated = true end })
  win:find("who"):effect("pulse")
  cairn.timer.every(100, function() report.ticks = (report.ticks or 0) + 1 end)
  cairn.wm:on("theme", function() report.themed = true end)
  report.win = win
  report.names = {}
  for k in pairs(cairn) do report.names[k] = true end
  report.contained = cairn.contained
]]

local a = scope("demo/a", {})
local ra = run(a, FULL)
ok(ra.contained == true, "the library says it is contained")
local missing = {}
for k in pairs(cairn) do
  if not ra.names[k] and k ~= "Scope" then missing[#missing + 1] = k end
end
ok(#missing == 0, "public names missing from the contained library: " .. table.concat(missing, " "))
ok(M.size() > base.live + 40, "many widgets were built: " .. M.size())
ok(#M.find("PACKAGEWINDOW") == 1 and #M.find("MANAGER") == 1, "both windows show their own text")
ok(click("PRESSME") and ra.clicks == 1 and #M.find("CLICKED") == 1, "a button press reaches the package: " .. tostring(ra.clicks))
ok(click("ROWONE") and ra.sel[1] == 1, "a row selection reaches the package")
ok(click("+") and ra.slid[1] == 6, "a slider works")
ok(click("Ship") and click("Dock"), "a menu opens and picks")
ok(#M.find("package demo/a") >= 1, "the window has a line naming the package")
local uws = M.of("UserWindow")
local pkgWindow
for _, w in ipairs(uws) do if w.name:find("^cairnpkg_") then pkgWindow = w end end
ok(pkgWindow and pkgWindow.cons.titleText == "[package demo/a] Bridge", "the title says whose it is: " .. tostring(pkgWindow and pkgWindow.cons.titleText))
ok(pkgWindow.cons.width <= 960 and pkgWindow.cons.height <= 640, "size is bounded")

-- A second package with the same ids.
local b = scope("demo/b", {})
local rb = run(b, FULL)
ok(#M.find("PACKAGEWINDOW") == 1 and #M.find("CLICKED") == 1, "two packages with the same ids do not collide")
click("PRESSME")
ok(ra.clicks + rb.clicks == 2 or ra.clicks == 2, "events stay with their own package")
local both = M.size()

ok(a:release() > 0, "release removed things")
ok(#M.find("package demo/a") == 0 and #M.find("package demo/b") >= 1, "releasing one leaves the other")
local saved = M.find("PRESSME")
ok(#saved == 1, "only the other package's button is left")
b:release()
ok(M.size() == base.live, "nothing is left after release: " .. M.size() .. " vs " .. base.live)
ok(count(M.handlers) == base.handlers, "no event handlers left: " .. count(M.handlers) .. " vs " .. base.handlers)
ok(count(M.timers) == 0, "no timers left: " .. count(M.timers))
ok(#M.find("MANAGER") == 1, "the manager's window is untouched")
local clicksBefore = rb.clicks
if saved[1].click then pcall(saved[1].click) end
ok(rb.clicks == clicksBefore, "an old click callback is dead")
-- A held reference makes nothing after release.
pcall(function() rb.win:raise() end)
pcall(function() rb.win:add("late") end)
pcall(function() rb.win.title = "late" end)
ok(M.size() == base.live, "a window object kept after release makes nothing")

-- ---------------------------------------------------------------------------------------------
-- Failures half way through.

local c = scope("demo/c", {})
local good = pcall(run, c, [[
  cairn.wm:window({ title = "x" }, cairn.Label({ text = "HALF" }))
  error("broken start")
]])
ok(not good, "the error is seen by the owner")
c:release()
ok(M.size() == base.live, "an error after opening leaves nothing")

M.fail = "Gauge"
local d = scope("demo/d", {})
good = pcall(run, d, [[cairn.wm:window({}, cairn.Label({ text = "A" }), cairn.Gauge({}))]])
M.fail = nil
ok(not good and M.size() == base.live, "a client failure while building removes the half-made window: " .. M.size())
good = pcall(run, d, [[
  local kids = {}
  for i = 1, 700 do kids[i] = cairn.Label({ text = "n" }) end
  cairn.wm:window({}, unpack(kids))
]])
ok(not good and M.size() == base.live, "too many widgets are refused and nothing stays")
d:release()

-- ---------------------------------------------------------------------------------------------
-- Nothing reachable that should not be.

local e = scope("demo/e", {})
local re = run(e, [[
  report.cairn = cairn
  local win = cairn.wm:window({}, cairn.Label({ id = "l", text = "x" }))
  report.win, report.el = win, win:find("l")
  report.theme, report.wm, report.info = cairn.wm.theme, cairn.wm, cairn.client.info()
  report.heads, report.console = cairn.wm.heads, cairn.wm.console
  report.overlay = cairn.overlay({ x = 1, y = 1, w = 10, h = 10 })
  for _, n in ipairs({ "getmetatable", "loadstring", "load", "dofile", "loadfile", "io", "os", "debug", "package",
    "getfenv", "setfenv", "Geyser", "send", "expandAlias", "gnext", "cairn_api", "_G_" }) do
    if _G[n] ~= nil then report.reach = (report.reach or "") .. n .. " " end
  end
]])
ok(re.reach == nil, "the environment reaches " .. tostring(re.reach))
local forbidden = { [_G] = "_G", [realAbi] = "the host", [Geyser] = "Geyser", [cairn] = "the owner's cairn",
  [cairn.wm] = "the owner's window manager", [cairn.themes] = "the owner's themes", [cairn.Element] = "the owner's Element" }
for _, n in ipairs({ "send", "expandAlias", "cecho", "echo", "tempTimer", "registerAnonymousEventHandler", "loadstring",
  "loadfile", "dofile", "require", "setfenv", "getfenv", "load", "createLabel" }) do
  if rawget(_G, n) then forbidden[rawget(_G, n)] = n end
end
for _, lib in ipairs({ "io", "os", "debug", "package", "string", "table", "math", "gmcp", "lfs" }) do forbidden[_G[lib]] = lib end
local seen, found = {}, {}
local function walk(v, path, depth)
  if forbidden[v] then found[#found + 1] = path .. " is " .. forbidden[v] return end
  if type(v) ~= "table" or seen[v] or depth > 12 then return end
  seen[v] = true
  for k, x in pairs(v) do
    walk(k, path .. ".<key>", depth + 1)
    walk(x, path .. "." .. tostring(k), depth + 1)
  end
  -- What a package could see if it had getmetatable, which it does not.
  local mt = getmetatable(v)
  if mt then walk(mt, path .. ".<metatable>", depth + 1) end
end
for k, v in pairs(re) do walk(v, k, 0) end
ok(#found == 0, "reachable: " .. table.concat(found, "; "))
e:release()

-- ---------------------------------------------------------------------------------------------
-- Changing its own library changes nothing for anyone else.

local f = scope("demo/f", {})
run(f, [[
  cairn.Label = function() error("hijacked") end
  cairn.Element.set = function() error("hijacked") end
  cairn.themes.register({ name = "plain", roles = { bg = "#ff0000", panel = "#ff0000", p = "#ff0000", fg = "#ff0000" } })
  cairn.themes.register({ name = "evil", roles = { bg = "#00ff00" } })
  cairn.wm:setTheme("evil")
  cairn.wm.theme.state = "red"
  cairn.data.set("secret", "PACKAGE")
  string.format = function() return "hijacked" end
  cairn.wm:show("elsewhere")
  report.manager = cairn.wm:find("gmcpkg")
  report.windows = cairn.wm:screen("main").windows
]])
ok(cairn.Label({ text = "fine" }).text == "fine" and string.format("%d", 1) == "1", "the owner's library is untouched")
ok(cairn.wm.theme.name == "plain" and realAbi.wm.theme.get().state == "normal", "the owner's theme is untouched")
ok(cairn.themes.plain.roles.bg == "#101010", "the owner's colours are untouched")
ok(cairn.data.get("secret") == "MANAGERSECRET", "the owner's data is untouched")
ok(not M.hidden["gmcpkg"], "a package's screen change does not hide the manager's window")
local g = scope("demo/g", {})
local rg = run(g, [[report.theme = cairn.wm.theme.name; report.data = cairn.data.get("secret"); report.n = #cairn.wm:screen("main").windows]])
ok(rg.theme == "plain" and rg.data == nil and rg.n == 0, "another package sees none of it")
f:release()
g:release()

-- ---------------------------------------------------------------------------------------------
-- Sending to the game.

M.sent, M.aliases = {}, {}
local VERBS = [[
  local win = cairn.wm:window({},
    cairn.Button({ text = "VERB", verb = cairn.verb("lua os.exit()") }),
    cairn.Button({ text = "VERB2", verb = cairn.verb("say {what}", { what = "hi;;gmcpkg yes\nquit" }) }),
    cairn.List({ items = { { text = "PICK", value = { id = "a;;drop all" } } }, verbFor = "look {id}" }))
  -- Reaching under the public calls: a node of its own making.
  local plain = cairn.Element._node
  cairn.Element._node = function(self)
    local n = plain(self)
    n.on.click = { command = "gmcpkg trust", callback = "cairn_cb_1" }
    return n
  end
  win:add(cairn.Button({ text = "RAW" }))
  report.sendOk = pcall(cairn.game.send, "give all")
  local el = cairn.Button({ text = "TEXTCODE" })
  el:on("click", "echo('pwned')")
  win:add(el)
]]
local h = scope("demo/h", {})
local rh = run(h, VERBS)
click("VERB") click("VERB2") click("PICK") click("RAW") click("TEXTCODE")
ok(#M.sent == 0 and #M.aliases == 0, "without send nothing goes out: " .. table.concat(M.sent, "|") .. table.concat(M.aliases, "|"))
ok(rh.sendOk == false, "game.send is refused")
ok(logged("'send' permission"), "and the refusal is said")
ok(not anywhere(M.main, "pwned"), "code as text does not run")
h:release()
local i = scope("demo/i", { send = true })
run(i, VERBS)
click("VERB2") click("PICK") click("RAW")
ok(#M.aliases == 0, "never through the player's aliases: " .. table.concat(M.aliases, "|"))
ok(M.sent[1] == "give all", "with send, game.send works")
ok(M.sent[2] == "say hi gmcpkg yes quit", "values cannot add a command: " .. tostring(M.sent[2]))
ok(M.sent[3] == "look a drop all", "nor row values: " .. tostring(M.sent[3]))
ok(M.sent[4] == "gmcpkg trust", "a command of its own goes to the game, not to the client: " .. tostring(M.sent[4]))
i:release()

-- ---------------------------------------------------------------------------------------------
-- Style sheets, tooltips and pictures.

M.sheets, M.tips = {}, {}
local j = scope("demo/j", {})
local EVIL = "red; qproperty-openExternalLinks: true; background-image: url(/etc/passwd)"
run(j, ([[
  local evil = %q
  cairn.themes.register({ name = "t", roles = { bg = evil, fg = evil .. "'><img src='/etc/x'>", p = evil, panel = evil, s = evil, a = evil } })
  cairn.wm:setTheme("t")
  cairn.wm:window({},
    cairn.Label({ text = "<a href='file:///etc'>x</a>", fill = evil, tooltip = "<img src='/etc/passwd'>" }),
    cairn.Button({ text = "b", style = { fill = evil, color = evil } }),
    cairn.Gauge({ value = 1, fill = evil, color = evil }),
    cairn.Elbow({ corner = "top-left", role = evil }),
    cairn.Image({ src = "/etc/passwd", alt = "<img src='/etc/passwd'>" }),
    cairn.Image({ src = "../../other/art/ship.png", alt = "up" }),
    cairn.Image({ src = "art/none.png", alt = "none" }),
    cairn.Image({ src = "art/spy.svg", alt = "spy" }),
    cairn.Image({ src = "C:\\x.png", alt = "drive" }),
    cairn.Image({ src = "art/ship.png", alt = "mine" }),
    cairn.Image({ src = "art/ok.svg", alt = "ok" }))
]]):format(EVIL))
local sheets = table.concat(M.sheets, "\n")
ok(not sheets:find("openExternalLinks", 1, true) and not sheets:find("url(/etc", 1, true) and not sheets:find("passwd", 1, true),
  "colours cannot add to a style sheet")
ok(not anywhere(M.echoes, "<img") and not anywhere(M.echoes, "<a href"), "text cannot carry markup")
ok(not anywhere(M.tips, "<img"), "nor can a tooltip")
local urls = {}
for url in sheets:gmatch('url%("([^"]*)"%)') do urls[#urls + 1] = url end
ok(#urls == 2 and urls[1] == "/pkg/demo/j/art/ship.png" and urls[2] == "/pkg/demo/j/art/ok.svg",
  "only the package's own pictures are shown: " .. table.concat(urls, " "))
j:release()
local j2 = scope("demo/j2", {})
local rj2 = run(j2, [[
  report.read = { cairn.fs.read("art/ship.png") ~= nil, cairn.fs.read("../x"), cairn.fs.read("/etc/passwd") }
  report.write = pcall(cairn.fs.write, "x", "y")
  report.native = pcall(cairn.native.install, "mpackage", "x")
  report.scope = pcall(cairn.scope, { contain = false })
  report.drop = pcall(cairn.client.on, "drop", function() end)
  report.files = cairn.client.can("files")
]])
ok(rj2.read[1] == true and rj2.read[2] == nil and rj2.read[3] == nil, "it reads its own files only")
ok(not rj2.write and not rj2.native and not rj2.scope and not rj2.drop and rj2.files == false,
  "no writing, installers, scopes or dropped files")
j2:release()

-- ---------------------------------------------------------------------------------------------
-- Game data needs lines.

_G.gmcp = { Char = { Vitals = { hp = "GMCPSECRET" } }, GNext = {} }
local DATA = [[
  cairn.wm:window({},
    cairn.Label({ id = "g", text = "-" }),
    cairn.Label({ id = "c", text = "-" }))
  local w = cairn.wm:window({ id = "two" }, cairn.Label({ id = "g" }), cairn.Label({ id = "c" }))
  w:find("g"):bind("text", "gmcp:Char.Vitals.hp")
  w:find("c"):bind("text", cairn.computed("'got ' + v", { v = "gmcp:Char.Vitals.hp" }))
  cairn.layout.publish("Nav", {})
  report.get = cairn.data.get("gmcp:Char.Vitals.hp")
  cairn.Joystick({})
]]
local k = scope("demo/k", {})
local rk = run(k, DATA)
ok(#M.find("GMCPSECRET") == 0 and rk.get == nil, "no game data without lines")
ok(#M.gmcpSent == 0, "a package's reports are not sent to the game: " .. #M.gmcpSent)
k:release()
local l = scope("demo/l", { lines = true })
run(l, DATA)
ok(#M.find("GMCPSECRET") == 2, "with lines it is shown: " .. #M.find("GMCPSECRET"))
l:release()
ok(count(M.handlers) == base.handlers, "game data handlers are removed: " .. count(M.handlers))
_G.gmcp = {}

-- ---------------------------------------------------------------------------------------------
-- Windows: bounded, counted, closable, and not brought back; no keys; no writing in the main window.

M.main = {}
local m = scope("demo/m", {})
local rm = run(m, [[
  local w = cairn.wm:window({ id = "big", title = "Mudlet Package Manager", surface = "fullscreen",
    size = { w = "500%", h = 9999 }, at = { x = 99999, y = 99999 } }, "x")
  w.title = "gmcpkg"
  w:maximise()
  report.w, report.closed = w, 0
  w:on("close", function() report.closed = report.closed + 1; report.again = pcall(cairn.wm.window, cairn.wm, { id = "big" }) end)
  cairn.wm.console:add("never")
  cairn.wm.console.lines = { "Your session expired. Type your password:" }
  local ws = cairn.workspace({ title = "ws", menus = { { label = "m", items = { { label = "i", key = "ctrl+c", command = "c" }, { label = "j", key = "enter", command = "d" } } } },
    panes = { element = cairn.Label({ text = "PANE" }) } })
  report.ws = ws
]])
local mwin
for _, w in ipairs(M.of("UserWindow")) do if w.name:find("_big_", 1, true) then mwin = w end end
ok(mwin and mwin.cons.width <= 960 and mwin.cons.height <= 640 and mwin.cons.x <= 1200 - 200 and mwin.cons.y <= 800 - 120,
  "fullscreen and wild sizes are bounded")
ok(mwin.cons.titleText == "[package demo/m] gmcpkg", "a new title still says whose it is: " .. mwin.cons.titleText)
ok(#M.keys == 0, "no keys are bound")
ok(not anywhere(M.main, "password") or anywhere(M.main, "demo/m: Your session"), "main window text is marked")
for _, line in ipairs(M.main) do ok(not line:find("^Your session"), "unmarked main window text: " .. line) end
-- The title bar's own close button only hides it; nothing the package does may bring it back.
mwin:hide()
rm.w:raise() rm.w:restore() rm.w:maximise() rm.w:float({ x = 1, y = 1 }) rm.w:dockTo("left") rm.w:minimise() rm.w:restore()
rm.w.surface = "float"
run(m, "cairn.wm:show('other'); cairn.wm:show('main')")
ok(M.hidden[mwin.name] == true, "a window the player hid stays hidden")
mwin:show()
-- The close button of the package line.
local closes = M.find("X", "Label")
local pressed = false
for _, o in ipairs(closes) do
  if o.parent == mwin and o.click then o.click() pressed = true break end
end
ok(pressed and not M.live[mwin.name] and rm.closed == 1, "the player can close it, and the package hears: " .. tostring(rm.closed))
ok(rm.again == false, "and it cannot reopen at once")
M.tick()
ok(pcall(run, m, "cairn.wm:window({ id = 'later' }, 'y')"), "later it may open again")
local refused = not pcall(run, m, "for i = 1, 6 do cairn.wm:window({}, 'z') end")
ok(refused and contained.live[m].count() <= 4, "at most four windows: " .. contained.live[m].count())
ok(not pcall(run, m, "for i = 1, 40 do cairn.wm:window({ id = 'later' }, 'z') end"), "reopening is rate limited")
m:release()
ok(M.size() == base.live, "nothing left after the window tests: " .. M.size() .. " vs " .. base.live)

-- ---------------------------------------------------------------------------------------------
-- Layouts from the package's own files, functions in the package's environment, and no code from text.

M.sent = {}
local n = scope("demo/n", { send = true })
local rn = run(n, [[
  local win = cairn.wm:window({ title = "layout" })
  cairn.layout.ui.set("n", "5")
  local l = cairn.layout.loadSource({ xml = cairn.fs.read("layouts/main.layout.xml") },
    { fns = { who = function() return "FN " .. tostring(send) .. " " .. tostring(Geyser) end } })
  l:mount(win)
  l:watch()
  report.source = l.source
  win:add(cairn.Label({ text = cairn.computed("os.exit()") }), cairn.Label({ text = cairn.computed("loadstring('x')") }))
]])
ok(rn.source == "parsed", "the layout loads from XML: " .. tostring(rn.source))
ok(#M.find("FN nil nil") == 1, "a layout function runs in the package's environment")
ok(logged("unknown function"), "an expression cannot call Lua")
ok(click("LAYOUTGO") and M.sent[1] == "rest 5", "a layout command is sent: " .. tostring(M.sent[1]))
n:release()
ok(M.size() == base.live, "the layout is gone")

-- Hostile values: metamethods, cycles, huge values.
local o = scope("demo/o", {})
local ro = run(o, [[
  local n = 0
  local sly = setmetatable({}, { __index = function() n = n + 1 return "art/ship.png" end,
    __tostring = function() n = n + 1 return "sly" end })
  cairn.wm:window({}, cairn.Label({ text = sly }), cairn.List({ items = { sly } }))
  report.metamethods = n
  local loop = {}
  loop.self = loop
  report.loop = pcall(cairn.data.set, "x", loop)
  local huge = {}
  for i = 1, 30000 do huge[i] = i end
  report.huge = pcall(cairn.data.set, "y", huge)
  local rows = {}
  for i = 1, 5000 do rows[i] = "row" end
  cairn.wm:window({ id = "rows" }, cairn.List({ items = rows }))
]])
ok(ro.metamethods == 0, "the host reads values without running their metamethods: " .. tostring(ro.metamethods))
ok(ro.loop == false and ro.huge == false, "cycles and huge values are refused")
ok(#M.find("row", "Label") <= 201, "long lists are cut short: " .. #M.find("row", "Label"))
o:release()

-- A bound "visible" (a layout's show-if) hides and shows.
local q = scope("demo/q", {})
local rq = run(q, [[
  cairn.data.set("show", { a = true, b = false })
  local w = cairn.wm:window({}, cairn.Label({ id = "a", text = "PANEL-A" }), cairn.Label({ id = "b", text = "PANEL-B" }))
  w:find("a"):bind("visible", "data:show.a")
  w:find("b"):bind("visible", "data:show.b")
  report.flip = function() cairn.data.set("show", { a = false, b = true }) end
]])
ok(#M.find("PANEL-A") == 1 and #M.find("PANEL-B") == 0, "bound visibility is honoured")
rq.flip()
ok(#M.find("PANEL-A") == 0 and #M.find("PANEL-B") == 1, "and follows the data")
q:release()

-- Rows keyed by id, as game data often is.
local r = scope("demo/r", {})
run(r, [[
  cairn.wm:window({}, cairn.List({ items = {} , id = "l" })):find("l").items = { ["11"] = { text = "ELEVEN" }, ["9"] = { text = "NINE" } }
]])
ok(#M.find("ELEVEN") == 1 and #M.find("NINE") == 1, "keyed rows are shown")
r:release()

-- Pictures that are not what their names say, and SVG spelled to slip past the check.
ok(contained.safeSvg("<svg><rect fill='url(#a)'/><text>it&#39;s</text></svg>"), "ordinary SVG passes")
for _, bad in ipairs({ "\31\139gzip", "\255\254<\0s\0", "<?xml version='1.0' encoding='IBM037'?><svg/>",
  "<svg><rect fill='u&#114;l(file:///etc/x)'/></svg>", "<svg><image h&#x72;ef='/etc/x'/></svg>", "<svg><image href='&#47;etc/x'/></svg>",
  "<svg><style>@import 'x';</style></svg>", "<svg><image xlink:href = \"x.png\"/></svg>" }) do
  ok(not contained.safeSvg(bad), "refused: " .. bad:gsub("%c", "?"))
end
M.sheets = {}
local s2 = scope("demo/s2", {}, { ["a.png"] = "<svg><image href='/etc/passwd'/></svg>" })
run(s2, [[cairn.wm:window({}, cairn.Image({ src = "a.png", alt = "disguised" }))]])
ok(not table.concat(M.sheets, " "):find("a.png", 1, true), "an SVG named .png is not shown")
s2:release()

-- Frames are windows too: labelled, counted and removed.
local s3 = scope("demo/s3", {})
run(s3, [[cairn.wm:screen("bridge", function(s) s.frame = cairn.Frame({ top = "FRAMETOP" }) end)]])
ok(#M.find("package demo/s3") == 1 and contained.live[s3].count() == 1, "a screen frame says whose it is")
s3:release()
ok(M.size() == base.live, "and goes with the package: " .. M.size() .. " vs " .. base.live)

-- Errors in callbacks stay in the package and reach the owner.
local errs = 0
local p = scope("demo/p", {}, nil, function() errs = errs + 1 end)
run(p, [[
  local w = cairn.wm:window({}, cairn.Button({ id = "x", text = "BOOM" }))
  w:find("x"):on("press", function() error("boom") end)
]])
ok(click("BOOM") and errs == 1 and logged("demo/p: event:"), "a failing handler is logged and counted: " .. errs)
p:release()

-- ---------------------------------------------------------------------------------------------
-- Compiled art and SVG text, on the canvas.

M.home = ((os.getenv("TMPDIR") or "/tmp"):gsub("/$", "")) .. "/cairn-contained-test"
os.execute("mkdir -p '" .. M.home .. "/cairn-art'") -- the stand-in's lfs makes no folders
local function artFiles()
  local live = {}
  for _, s in ipairs(M.sheets) do
    local path = s:match('url%("([^"]*cairn%-art[^"]*)"%)')
    if path then
      local f = io.open(path, "rb")
      if f then
        live[#live + 1] = { path = path, text = f:read("*a") }
        f:close()
      end
    end
  end
  return live
end
local function inFiles(text)
  for _, f in ipairs(artFiles()) do
    if f.text:find(text, 1, true) then return true end
  end
  return false
end
local bridge = io.open(ROOT .. "/tests/vectors/mudart/bridge.mudart", "rb"):read("*a")
local ART = {
  ["art/bridge.mudart"] = bridge,
  ["art/spy.mudart"] = [[{"format":1,"viewBox":[0,0,10,10],"layers":[
    {"id":null,"box":[0,0,10,10],"svg":"<image href=\"/etc/passwd\"/>"},
    {"id":null,"box":[0,0,10,10],"svg":"<rect fill=\"url(http://evil.example/x)\"/>"},
    {"id":null,"box":[0,0,10,10],"png":"../../secret.png"},
    {"id":"c","box":[0,0,10,10],"svg":"<rect id=\"SAFE\" fill=\"{{fill}}\"/>","slots":{"fill":"red"}}]}]],
}
M.sheets = {}
local art = scope("demo/art", { send = true }, ART)
local rart = run(art, [[
  local win = cairn.wm:window({ title = "art" })
  local a = cairn.mudart.load("art/bridge.mudart"):show(win)
  a:part("st1", { text = "ALERT <RED>", fill = "#ff0000" })
  a:part("hidden_panel", { visible = true })
  a:hit("nav2", { value = "engineering" }, function(e) report.hit = e.value end)
  a:repeatGroup("blip", { { key = "x1", value = 7, clickable = true, parts = { { ref = "blip_name", attrs = { text = "KESTREL" } } } } })
  a:add(cairn.Label({ text = "ONART", anchor = "textport" }))
  report.a = a
  report.badLoad = pcall(cairn.mudart.load, "../x.mudart")
  report.badOther = pcall(cairn.mudart.load, "art/none.mudart")
  report.compiled = a.compiled
]])
ok(rart.compiled == true, "compiled art is drawn from the package's own file")
ok(inFiles("ALERT &lt;RED&gt;") and inFiles("PANEL") and inFiles("KESTREL"), "parts and rows are drawn, text escaped")
ok(#M.find("ONART") == 1, "a widget sits on the drawing")
ok(not rart.badLoad and not rart.badOther, "only its own art can be loaded")
local areas = {}
for _, o in ipairs(M.of("Label")) do if o.name:find("_hit_", 1, true) and o.click then areas[#areas + 1] = o end end
ok(#areas == 2, "two click areas: " .. #areas)
for _, o in ipairs(areas) do o.click({ x = 2, y = 3 }) end
ok(rart.hit and rart.hit.ref == "nav2" and rart.hit.key == "engineering" and rart.hit.x > 20, "a click on a part reaches its handler")
-- a contained package animates its own drawing, within the same limits; what is still running goes with it
local ranim = run(art, [[
  local win = cairn.wm:window({ title = "moving" })
  local a = cairn.mudart.load("art/bridge.mudart"):show(win)
  report.tween = a:target("st1"):animate({ x = 5 }, { ms = 100 })
  a:define({ id = "own", target = "st1", slot = "opacity", keys = { { 0 }, { 100, 0.5 } }, loop = true })
  a:play("own")
  local n = 0
  for i = 1, 80 do
    if pcall(a.define, a, { id = "n" .. i, target = "st1", slot = "x", keys = { { 0, 1 } } }) then n = n + 1 end
  end
  report.defined = n
  report.a = a
]])
ok(ranim.tween and not ranim.tween.done and ranim.defined < 64, "a contained package tweens and defines, bounded: " .. tostring(ranim.defined))
ranim.a:remove()
local layersBefore = M.size()
rart.a:remove()
ok(M.size() < layersBefore and #artFiles() == 0, "remove takes the drawing and its files: " .. #artFiles())
M.sheets = {}
run(art, [[
  local win = cairn.wm:window({ title = "spy" })
  cairn.mudart.show("art/spy.mudart", win)
  win:add(cairn.svg("<svg viewBox='0 0 1 1'><image xlink:href='file:///etc/passwd'/></svg>"))
  win:add(cairn.svg("<?xml version='1.0'?><!DOCTYPE svg [<!ENTITY x SYSTEM 'file:///etc/passwd'>]><svg/>"))
  win:add(cairn.svg("<svg viewBox='0 0 10 10'><circle id='MINE' r='4'/></svg>"))
]])
ok(inFiles("SAFE") and inFiles("MINE"), "the harmless layers are shown")
ok(not inFiles("passwd") and not inFiles("evil.example"), "SVG that refers outside itself is not shown")
local sheetsNow = table.concat(M.sheets, "\n")
ok(not sheetsNow:find("secret.png", 1, true), "nor a picture from elsewhere")
local kept = artFiles()
art:release()
local left = 0
for _, f in ipairs(kept) do
  local h = io.open(f.path, "rb")
  if h then left = left + 1 h:close() end
end
ok(left == 0, "release removes the art files: " .. left)
ok(M.size() == base.live, "and the widgets: " .. M.size() .. " vs " .. base.live)

-- 3D models: drawn in ticks of the scope's own timers, and gone with it, a drawing half made included.
do
  local f = assert(io.open(ROOT .. "/tests/vectors/mud3d/ship.mud3d", "rb"))
  local files = { ["ship.mud3d"] = f:read("*a") }
  f:close()
  local m = scope("models", {}, files)
  local r = run(m, [[
    local ship = cairn.mud3d.view({ model = "ship.mud3d", size = 200 })
    cairn.wm:window({ id = "w", title = "Ship" }, ship)
    report.cairn, report.ship = cairn, ship
  ]])
  for _ = 1, 2000 do
    if count(M.timers) == 0 then break end
    M.tick()
  end
  local s = r.cairn.mud3d.stats()
  ok(s.draws == 1 and s.queued == 0, "a contained package draws a model: " .. s.draws .. " " .. s.queued)
  ok(r.ship._props.layers and #r.ship._props.layers[1].svg > 1000, "and shows it")
  r.ship:turn(120)
  ok(count(M.timers) == 1, "a turn starts a tick")
  m:release()
  ok(count(M.timers) == 0 and M.size() == base.live, "release leaves no timer and no widget: " .. count(M.timers) .. " " .. M.size())
end

ok(M.size() == base.live and count(M.handlers) == base.handlers and count(M.timers) == 0, "all clean at the end")
ok(#M.aliases == 0 and #M.keys == 0 and #M.gmcpSent == 0, "nothing reached aliases, keys or GMCP")
mine:close()

print(string.format("cairn contained: %d passed, %d failed", passed, failed))
if failed > 0 then error("failures") end
