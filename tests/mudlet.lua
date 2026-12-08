-- SPDX-License-Identifier: GPL-3.0-or-later
-- Host tests that run inside a real Mudlet, against Geyser (tests/mudlet.sh runs them). With the
-- library on the module path:
--
--   dofile("<cairn>/tests/mudlet.lua")(function(result) ... end)   -- { passed, failed, lines }
--
-- They check what the host built and how it behaves, not what it looks like.

local ROOT = (debug.getinfo(1, "S").source:match("^@(.*)/tests/[^/]*$")) or "."

return function(finish)
  local cairn = require("cairn")
  local abi = require("cairn.host")
  local result = { passed = 0, failed = 0, lines = {} }
  local function note(s) result.lines[#result.lines + 1] = s end
  local function ok(cond, name)
    if cond then result.passed = result.passed + 1 else
      result.failed = result.failed + 1
      note("FAIL " .. name)
    end
  end
  local function try(name, fn)
    local good, err = pcall(fn)
    if not good then ok(false, name .. ": " .. tostring(err)) end
  end

  local before = getLineCount()
  local function node(w, el) return abi.inspect.node(w.windowId or w.tree, type(el) == "string" and el or el.id) end
  local function obj(w, el) local r = node(w, el) return r and r.obj end
  local function message(w, el) return tostring(obj(w, el) and obj(w, el).message) end
  local function shows(w, el, text) return message(w, el):find(text, 1, true) ~= nil end
  local function window(id, ...)
    return cairn.wm:window({ id = id, title = id, surface = "float", at = { x = "5%", y = "5%" }, size = { w = "80%", h = "80%" } }, ...)
  end

  -- basics
  local w
  local label = cairn.Label({ id = "t_label", text = "one <b>" })
  local gauge = cairn.Gauge({ id = "t_gauge", value = 25, max = 100 })
  local button = cairn.Button({ id = "t_button", text = "press" })
  local row = cairn.Stack({ id = "t_row", dir = "row", size = { h = 2 } }, button)
  try("window", function() w = window("basics", label, gauge, row) end)
  try("label and gauge", function()
    ok(shows(w, label, "one &lt;b&gt;"), "label text is escaped: " .. message(w, label))
    label.text = "two"
    ok(shows(w, label, "two"), "label changes")
    ok(obj(w, gauge).value == 25, "gauge value")
    gauge.value = 60
    ok(obj(w, gauge).value == 60, "gauge follows")
    ok(obj(w, label).get_height() == 22, "a label is one line high: " .. obj(w, label).get_height())
  end)
  try("clicks and toggles", function()
    local clicks, toggled = 0, nil
    button:on("click", function() clicks = clicks + 1 end)
    obj(w, button):press()
    ok(clicks == 1, "click")
    button.text = "again"
    ok(obj(w, button).msg == "again", "button text")
    local t = cairn.Toggle({ id = "t_toggle", text = "shields" })
    t:on("toggle", function(e) toggled = e.value end)
    w:add(t)
    obj(w, t):press()
    ok(toggled == true and node(w, t).props.state == "down", "toggle goes down")
  end)
  try("insert in order, hide, show, remove", function()
    local a, b, c = cairn.Label({ id = "o_a", text = "a" }), cairn.Label({ id = "o_b", text = "b" }), cairn.Label({ id = "o_c", text = "c" })
    local box = cairn.Stack({ id = "o_box", size = { h = 5 } }, a, c)
    w:add(box)
    box:insert(1, b)
    ok(obj(w, a).get_y() < obj(w, b).get_y() and obj(w, b).get_y() < obj(w, c).get_y(), "inserted between")
    b.visible = false
    ok(obj(w, b) == nil, "hidden is not drawn")
    ok(math.abs(obj(w, c).get_y() - obj(w, a).get_y() - 22) <= 1, "no gap where it was: " .. obj(w, a).get_y() .. " then " .. obj(w, c).get_y() .. ", heights " .. obj(w, a).get_height() .. " " .. obj(w, "o_box").get_height())
    b.visible = true
    ok(obj(w, b) ~= nil, "shown again")
    box:remove(b)
    ok(node(w, "o_b") == nil, "removed")
  end)
  try("close tells cairn", function()
    w:close()
    ok(abi.inspect.window("basics") == nil and cairn.wm:find("basics") == nil, "closed and disposed")
    local again = window("basics", cairn.Label({ id = "t_again", text = "x" }))
    ok(obj(again, "t_again") ~= nil, "the id can be reused")
    again:close()
  end)

  try("switching tabs leaves nothing behind", function()
    local list = cairn.List({ id = "lk_list", items = { "x", "y" } })
    local tabs = cairn.Tabs({ id = "lk_tabs" }, cairn.Stack({}, cairn.Label({ text = "plain" })),
      cairn.Stack({}, list, cairn.Console({ lines = { "c" } }), cairn.Input({}), cairn.Map({ id = "lk_map" }), cairn.Editor({})))
    local lw = window("leaks", tabs)
    local function named()
      local uw = abi.inspect.window("leaks").uw
      local count, names = 0, {}
      local function walk(box)
        for _, n in ipairs(box.windows or {}) do
          count = count + 1
          names[n] = (names[n] or 0) + 1
          walk(box.windowList[n])
        end
      end
      walk(uw)
      return count, names
    end
    local first = named()
    local _, seen = named()
    for _ = 1, 3 do
      node(lw, tabs).tabs[2]:press()
      node(lw, tabs).tabs[1]:press()
    end
    local last, now = named()
    ok(first == last, "the same number of widgets as before: " .. first .. " then " .. last)
    local reused = 0
    node(lw, tabs).tabs[2]:press()
    local _, a = named()
    node(lw, tabs).tabs[2]:press()
    local _, b = named()
    for n in pairs(a) do if b[n] and n:find("_tab%d+$") then reused = reused + 1 end end
    ok(reused == 0, "rebuilt tab buttons get new names")
    ok(tostring(node(lw, tabs).tabs[2].style):find("#7a5cff", 1, true) ~= nil, "the pressed tab stays highlighted")
    lw:close()
    ok(#(Geyser.windowList["leaks"] and Geyser.windowList["leaks"].windows or {}) == 0, "a closed window keeps no widgets")
  end)

  -- containers
  try("grid, split, tabs, slider", function()
    local g = {}
    for i = 1, 3 do g[i] = cairn.Label({ id = "g" .. i, text = "g" .. i }) end
    local l, r = cairn.Label({ id = "s_l", text = "l" }), cairn.Label({ id = "s_r", text = "r" })
    local p1, p2 = cairn.Label({ id = "p1", text = "first", title = "One" }), cairn.Label({ id = "p2", text = "second", title = "Two" })
    local tabs = cairn.Tabs({ id = "t_tabs" }, p1, p2)
    local slider = cairn.Slider({ id = "t_slider", value = 5, max = 10 })
    local c = window("containers", cairn.Grid({ cols = 2 }, g[1], g[2], g[3]), cairn.Split({ dir = "row" }, l, r), tabs, slider)
    ok(obj(c, "g1").get_y() == obj(c, "g2").get_y() and obj(c, "g1").get_x() < obj(c, "g2").get_x(), "grid columns")
    ok(obj(c, "g3").get_y() > obj(c, "g1").get_y() and obj(c, "g3").get_width() == obj(c, "g1").get_width(), "grid wraps, same width")
    ok(obj(c, "s_l").get_x() < obj(c, "s_r").get_x() and obj(c, "s_l").get_y() == obj(c, "s_r").get_y(), "split side by side")
    ok(obj(c, "p1") ~= nil and obj(c, "p2") == nil, "tabs show one page")
    node(c, tabs).tabs[2]:press()
    ok(obj(c, "p1") == nil and obj(c, "p2") ~= nil, "tab switches")
    local plus = node(c, slider).children[3]
    plus.obj:press()
    ok(slider.value == 6, "slider steps: " .. tostring(slider.value))
    c:close()
  end)

  -- lists, trees, tables, radar, verbs
  local sent = {}
  local alias = tempAlias("^cairnverb (.*)$", function() sent[#sent + 1] = matches[2] end)
  try("list and verbs", function()
    local picked
    local list = cairn.List({ id = "t_list", items = { { id = "sword", name = "Sword" }, { id = "a;;b", name = "Odd" } }, item = "name", verbFor = "cairnverb {id}" })
    list:on("select", function(e) picked = e.value end)
    local lw = window("lists", list)
    local rows = node(lw, list).rows
    ok(#rows == 2 and tostring(rows[1].message):find("Sword", 1, true) ~= nil, "rows show the item field")
    ok(rows[1].get_height() == 20, "row height")
    rows[1].clickCallback()
    ok(picked and picked.id == "sword", "select carries the item")
    ok(sent[#sent] == "sword", "verb runs as typed input: " .. tostring(sent[#sent]))
    node(lw, list).rows[2].clickCallback()
    ok(sent[#sent] == "a b", "data cannot add a second command: " .. tostring(sent[#sent]))
    list.items = { "only" }
    ok(#node(lw, list).rows == 1, "items change")
    lw:close()
  end)
  try("tree", function()
    local chosen
    local tree = cairn.Tree({ id = "t_tree", items = { { text = "Deck 1", children = { { text = "Bridge", value = "bridge" } } }, { text = "Deck 2" } } })
    tree:on("select", function(e) chosen = e.value end)
    local tw = window("trees", tree)
    ok(#node(tw, tree).rows == 2, "collapsed")
    node(tw, tree).rows[1].clickCallback()
    ok(#node(tw, tree).rows == 3, "expands")
    node(tw, tree).rows[2].clickCallback()
    ok(chosen == "bridge", "leaf selects: " .. tostring(chosen))
    tw:close()
  end)
  try("table and viewscreen", function()
    local chosen
    local tbl = cairn.Table({ id = "t_table", columns = { "name", { key = "hp", title = "HP" } }, items = { { name = "Orc", hp = 7 }, { name = "Elf", hp = 12 } } })
    tbl:on("select", function(e) chosen = e.value end)
    local view = cairn.Viewscreen({ id = "t_view", contacts = { { id = 1, name = "Probe", bearing = 90, range = 3 } } })
    local tw = window("tables", tbl, view)
    local text = table.concat(getLines(obj(tw, tbl).name, 0, getLineCount(obj(tw, tbl).name)), "\n")
    ok(text:find("name  HP", 1, true) and text:find("Orc", 1, true) and text:find("12", 1, true), "table text: " .. text)
    node(tw, tbl).links[2]()
    ok(chosen and chosen.name == "Elf", "row link selects")
    ok(node(tw, view).shown == 1, "viewscreen lists contacts")
    tw:close()
  end)
  try("radar", function()
    local picked
    local radar = cairn.Radar({ id = "t_radar", range = 10, contacts = { { name = "North", bearing = 0, range = 8 }, { name = "East", bearing = 90, range = 5 } } })
    radar:on("pick", function(e) picked = e.value end)
    local rw = window("radars", radar)
    local name = obj(rw, radar).name
    local lines = getLines(name, 0, getLineCount(name))
    local text = table.concat(lines, "\n")
    ok(text:find("+", 1, true) and text:find("1 North", 1, true) and text:find("2 East", 1, true), "radar and legend")
    node(rw, radar).links[2]()
    ok(picked and picked.name == "East", "pick")
    rw:close()
  end)
  killAlias(alias)

  -- pictures, editor, chrome, map
  try("image, scene, elbow, band", function()
    local png = "\137PNG\13\10\26\10\0\0\0\13IHDR\0\0\0\1\0\0\0\1\8\6\0\0\0\31\21\196\137\0\0\0\13IDATx\156c\248\207\192\240\31\0\5\0\1\255\137\153\61\29\0\0\0\0IEND\174B`\130"
    local path = getMudletHomeDir() .. "/cairn-test.png"
    local f = io.open(path, "wb") f:write(png) f:close()
    local good = cairn.Image({ id = "t_img", src = "cairn-test.png", alt = "dot" })
    local bad = cairn.Image({ id = "t_img2", src = "nope.png", alt = "missing picture" })
    local iw = window("pictures", good, bad, cairn.Scene({ id = "t_scene", alt = "stars" }), cairn.Elbow({ id = "t_elbow" }), cairn.Band({ id = "t_band", role = "a" }))
    ok(node(iw, good).path == path, "the picture is loaded")
    ok(shows(iw, bad, "missing picture"), "a missing picture shows its alt text")
    ok(shows(iw, "t_scene", "stars"), "scene shows its description")
    ok(obj(iw, "t_elbow") ~= nil and obj(iw, "t_band") ~= nil, "elbow and band")
    iw:close()
    os.remove(path)
  end)
  try("editor", function()
    local text
    local editor = cairn.Editor({ id = "t_editor", value = "line one" })
    editor:on("submit", function(e) text = e.value end)
    local ew = window("editors", editor)
    ok(node(ew, editor).edit:getText() == "line one", "editor value")
    node(ew, editor).edit:setText("typed by the player")
    node(ew, editor).save:press()
    ok(text == "typed by the player", "submit: " .. tostring(text))
    ew:add(cairn.Label({ text = "rebuild" }))
    ok(node(ew, editor).edit:getText() == "typed by the player", "typed text survives a rebuild")
    ew:close()
  end)
  try("menubar and statusbar", function()
    local chosen
    local menu = cairn.Menubar({ { label = "File", items = { { label = "Save", command = "save" }, { sep = true }, { label = "Quit", command = "quit" } } } })
    menu:on("select", function(e) chosen = e.value end)
    local status = cairn.Statusbar({ { id = "a", text = "Ready" }, { id = "b", text = "HP 5" } })
    local mw = window("menus", menu, status)
    node(mw, menu).titles[1]:press()
    ok(node(mw, menu).popup ~= nil, "menu opens")
    node(mw, menu).popupItems[3]()
    ok(chosen == "quit" and node(mw, menu).popup == nil, "item selects and the menu closes")
    ok(#node(mw, status).segments == 2 and tostring(node(mw, status).segments[1].message):find("Ready", 1, true), "status segments")
    mw:close()
  end)
  try("map", function()
    local mw = window("maps", cairn.Map({ id = "t_map" }), cairn.Map({ id = "t_map2" }))
    ok(node(mw, "t_map").mapper ~= nil, "Mudlet's mapper")
    ok(node(mw, "t_map2").mapper == nil and obj(mw, "t_map2") ~= nil, "a second map says why it is empty")
    mw:close()
  end)
  try("graph, joystick, lights, unknown", function()
    local graph, stick, lights = cairn.Graph({ samples = 5 }), cairn.Joystick(), cairn.Lights({ names = { "power" } })
    local gw = window("extras", graph, stick, lights)
    graph:push(1) graph:push(9)
    stick:set(10, -10)
    lights:set("power", true)
    ok(shows(gw, graph, "█"), "graph draws blocks")
    ok(shows(gw, stick, "X   10"), "joystick readings")
    ok(shows(gw, lights, "● power"), "lights")
    gw:close()
  end)

  -- bindings
  try("data, var, computed and gmcp bindings", function()
    local d, v, c, g = cairn.Label({ id = "b_d" }), cairn.Label({ id = "b_v" }), cairn.Label({ id = "b_c" }), cairn.Gauge({ id = "b_g", max = 100 })
    d:bind("text", "data:cairntest.msg")
    v:bind("text", "var:who")
    c:bind("text", cairn.computed("fmt(hp, 1) + ' of ' + max", { hp = "data:cairntest.hp", max = "data:cairntest.max" }))
    g:bind("value", "gmcp:Char.Vitals.hp")
    local bw = window("bindings", cairn.Stack({ vars = { who = "Kirk" } }, v), d, c, g)
    cairn.data.set("cairntest.msg", "bound")
    cairn.data.set("cairntest.hp", 7)
    cairn.data.set("cairntest.max", 10)
    ok(shows(bw, d, "bound"), "data")
    ok(shows(bw, v, "Kirk"), "var")
    ok(shows(bw, c, "7.0 of 10"), "computed: " .. message(bw, c))
    gmcp = gmcp or {}
    gmcp.Char = { Vitals = { hp = 42 } }
    raiseEvent("gmcp.Char")
    raiseEvent("gmcp.Char.Vitals")
    ok(obj(bw, g).value == 42, "gmcp: " .. tostring(obj(bw, g).value))
    cairn.data.set("cairntest.msg", { deep = "x" })
    d:bind("text", "data:cairntest.msg.deep")
    ok(shows(bw, d, "x"), "a path inside a stored table")
    d:unbind("text")
    gmcp.Char = nil
    bw:close()
  end)

  -- themes
  try("themes and states", function()
    local events = {}
    local off = cairn.wm:on("theme", function(e) events[#events + 1] = e.value.detail end)
    local b = cairn.Button({ id = "th_b", text = "x" })
    local tw = window("themes", b)
    local function style() return tostring(obj(tw, b).style) end
    cairn.wm:setTheme("lcars")
    ok(style():find("#cc99cc", 1, true), "lcars colours: " .. style())
    cairn.wm.theme.state = "red"
    ok(style():find("#cc2222", 1, true), "red state: " .. style())
    cairn.wm.theme.state = "normal"
    local mine = cairn.themes.register({ name = "mine", roles = { p = "#123456" } })
    cairn.wm:setTheme(mine)
    ok(style():find("#123456", 1, true), "a registered theme")
    cairn.wm:setTheme("plain")
    ok(#events >= 4, "theme events: " .. #events)
    off()
    tw:close()
  end)

  -- screens, tiling, window events
  try("screens", function()
    local a = window("scr_a", "a")
    cairn.wm:screen("alt")
    cairn.wm:show("alt")
    local b = window("scr_b", "b")
    ok(abi.inspect.window("scr_a").uw.hidden == true and not abi.inspect.window("scr_b").uw.hidden, "only the shown screen's windows")
    ok(cairn.wm.current.name == "alt" and abi.inspect.window("scr_b").screen == "alt", "current screen")
    cairn.wm:show("main")
    ok(not abi.inspect.window("scr_a").uw.hidden and abi.inspect.window("scr_b").uw.hidden == true, "back again")
    b:close()
    a:close()
  end)
  try("screen frame and navigation", function()
    local s = cairn.wm:screen("bridge")
    s.frame = cairn.Frame({ id = "fr", top = "Ship {name}", vars = { name = "Nova" }, nav = { "main", "bridge" }, bottom = "ok" }, cairn.Label({ id = "fr_in", text = "in" }))
    local tree = "bridge_frame"
    local rec = abi.inspect.node(tree, "fr")
    ok(rec ~= nil and abi.inspect.node(tree, "fr_in").obj ~= nil, "frame built")
    ok(tostring(rec.top.message):find("Ship Nova", 1, true), "frame title uses vars")
    cairn.wm:show("bridge")
    abi.inspect.node(tree, "fr").nav[1]:press()
    ok(cairn.wm.current.name == "main", "a nav button shows its screen: " .. cairn.wm.current.name)
    s.frame = nil
    ok(abi.inspect.node(tree, "fr") == nil, "frame removed")
  end)
  try("tiling", function()
    local a, b = window("tile_a", "a"), window("tile_b", "b")
    cairn.wm:screen("main"):tile("row", a, b)
    local mw = getMainWindowSize()
    local aw = getUserWindowSize("tile_a")
    local bw = getUserWindowSize("tile_b")
    ok(math.abs(aw - mw / 2) <= 4 and math.abs(bw - mw / 2) <= 4, string.format("half each: %d and %d of %d", aw, bw, mw))
    a:close()
    b:close()
  end)
  try("window operations and events", function()
    local seen = {}
    local off = cairn.wm:on("window", function(e) seen[#seen + 1] = e.value.detail end)
    local heads = {}
    local off2 = cairn.wm:on("head", function(e) heads[#heads + 1] = e.value.value.w end)
    local o = window("ops", "x")
    o.title = "renamed"
    ok(o.title == "renamed", "title")
    o:dockTo("left")
    ok(o.surface == "dock", "dock")
    o:float({ x = "5%", y = "5%" })
    o:maximise()
    local mw = getMainWindowSize()
    ok(math.abs(getUserWindowSize("ops") - mw) <= 4, "maximise: " .. getUserWindowSize("ops"))
    o:restore()
    ok(getUserWindowSize("ops") < mw, "restore")
    o:minimise()
    ok(abi.inspect.window("ops").uw.hidden == true, "minimise")
    o:raise()
    o:focus()
    raiseEvent("sysUserWindowResizeEvent", 100, 100, "ops")
    raiseEvent("sysWindowResizeEvent", 640, 480)
    o:close()
    ok(table.concat(seen, ","):find("resize") and table.concat(seen, ","):find("close"), "window events: " .. table.concat(seen, ","))
    ok(heads[#heads] == 640, "head resize event")
    off()
    off2()
  end)

  -- workspaces
  try("workspace", function()
    local commands, answers = {}, {}
    local body = cairn.Console({ id = "ws_con", lines = { "in the workspace" } })
    local side = cairn.Label({ id = "ws_side", text = "side" })
    local ws = cairn.workspace({
      id = "ed", title = "Editor",
      menus = { { label = "File", items = { { label = "Save", key = "ctrl+s", command = "save" }, { label = "Run", key = "F5", command = "run" } } } },
      panes = { dir = "row", children = { { element = side, size = "25%" }, { element = body } } },
      status = { { id = "pos", text = "1:1" } },
    })
    ws:on("command", function(e) commands[#commands + 1] = e.command end)
    local rec = abi.inspect.workspace(ws.tree)
    ok(rec ~= nil, "opened")
    local s, b = abi.inspect.node(ws.tree, "ws_side").obj, abi.inspect.node(ws.tree, "ws_con").obj
    ok(s.get_x() < b.get_x() and s.get_width() < b.get_width(), "panes with sizes")
    ok(#rec.keys == 2, "keys bound: " .. #rec.keys)
    local bar = abi.inspect.node(ws.tree, ws.tree .. "_menubar")
    bar.titles[1]:press()
    bar.popupItems[1]()
    ok(commands[1] == "save", "menu command")
    ws:enable("save", false)
    bar.titles[1]:press()
    bar.popupItems[1]()
    ok(#commands == 1, "a disabled command does nothing")
    ws:status("pos", "2:7")
    ok(tostring(abi.inspect.node(ws.tree, ws.tree .. "_status").segments[1].message):find("2:7", 1, true), "status")
    side.text = "changed"
    ok(tostring(abi.inspect.node(ws.tree, "ws_side").obj.message):find("changed", 1, true), "pane elements update")
    local pane = cairn.List({ id = "ws_list", items = { "a" } })
    local ws2 = cairn.workspace({ id = "rows", panes = { dir = "row", children = { { element = pane } } } })
    local function fits()
      local r = abi.inspect.node(ws2.tree, "ws_list")
      return r.inner.get_height() <= r.obj.get_height() and r.inner.get_width() < r.obj.get_width()
    end
    ok(fits(), "list rows fit their pane")
    ws2:prompt("x", "", function() end)
    ok(fits(), "and still fit when a prompt takes space")
    abi.inspect.workspace(ws2.tree).ask.cancel:press()
    ok(fits(), "and after it goes")
    ws2:close()

    ws:prompt("Name?", "bob", function(v) answers[#answers + 1] = v or "cancelled" end)
    rec.ask.ok:press()
    ws:prompt("Name?", "", function(v) answers[#answers + 1] = v or "cancelled" end)
    rec.ask.cancel:press()
    ws:confirm("Sure?", function(y) answers[#answers + 1] = tostring(y) end)
    rec.ask.ok:press()
    ok(table.concat(answers, ",") == "bob,cancelled,true", "prompt and confirm: " .. table.concat(answers, ","))
    ws:close()
    ok(abi.inspect.workspace("ws_ed") == nil, "closed")
  end)

  try("the main window", function()
    local console = cairn.wm.console
    ok(console ~= nil, "wm.console")
    console:add(cairn.Label({ text = "no" }))
  end)

  -- animation, which runs on timers
  local aw = window("anim", cairn.Gauge({ id = "an_g", value = 0, max = 100 }), cairn.Button({ id = "an_b", text = "fx" }))
  local gaugeEl, buttonEl = cairn.wm:find("an_g"), cairn.wm:find("an_b")
  local done, mid, flashed, handle = {}, nil, false, nil
  -- cairn.mud3d on the canvas: shared files, cut at the stage's edge, depth, hidden pictures, ships coming and going.
  try("3D models", function()
    local m3 = cairn.mud3d
    local f = assert(io.open(ROOT .. "/tests/vectors/mud3d/ship.m3b", "rb"))
    local bytes = f:read("*a")
    f:close()
    local held = m3.model(bytes)
    -- drawn now, so that every ship shows from the cache at once
    for _, heading in ipairs({ 0, 90 }) do m3.svg({ model = held, heading = heading, size = 100, elevation = 20 }) end
    local mw = window("models")
    local stage = m3.stage({ id = "m_stage", width = 400, height = 300, pixels = 400 })
    mw:add(stage)
    local function ship(id, x, y)
      return stage:add({ id = id, model = held, x = x, y = y, size = 100, heading = 0, elevation = 20 })
    end
    local a, b, c = ship("m_a", 200, 150), ship("m_b", 230, 160), ship("m_c", 390, 150)
    local function item(v, key)
      local r = node(mw, v)
      return r and r.canvas and r.canvas.layers[key or "m"]
    end
    ok(item(a) and item(a).style:find("border-image", 1, true) ~= nil, "a ship is a picture file")
    ok(item(a).path == item(b).path, "ships that look alike share the file")
    ok(item(a).style:find("margin", 1, true) == nil, "inside the stage nothing is cut")
    local sr, cr = obj(mw, "m_stage"), item(c).obj
    ok(item(c).style:find("margin-right", 1, true) ~= nil, "a ship over the edge is cut: " .. item(c).style)
    ok(cr.get_x() + cr.get_width() <= sr.get_x() + sr.get_width() + 1,
      "and its label ends at the stage: " .. (cr.get_x() + cr.get_width()) .. " " .. (sr.get_x() + sr.get_width()))
    c:move(900, 150)
    ok(item(c).off == true, "a ship off the stage is not shown")
    c:move(200, 60)
    ok(item(c).off == false and item(c).style:find("margin", 1, true) == nil, "and comes back whole")

    local stageRec = node(mw, "m_stage")
    local function top() local sorted = stageRec.canvas.sorted return sorted[#sorted].anchor end
    ok(top() == "m_c", "the last added is on top: " .. tostring(top()))
    a:depth(2)
    ok(top() == "m_a", "depth puts a ship on top: " .. tostring(top()))
    a:depth(0)

    local first, style = item(a), item(a).style
    a:turn(90)
    ok(item(a, "m").off == true and item(a, "m2") and not item(a, "m2").off, "the old picture waits, hidden")
    a:turn(0)
    ok(item(a) == first and not first.off and first.style == style, "going back only shows it again")
    ok(item(a, "m2").off == true, "and hides the other")

    local before = item(a).obj
    local d = ship("m_d", 100, 100)
    ok(item(a).obj == before and item(d) ~= nil, "a new ship leaves the others as they are")
    stage:remove(d)
    ok(item(a).obj == before and node(mw, "m_d") == nil, "and so does one leaving")
    stage:backdrop({ svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 4 3"><rect width="4" height="3" fill="#102040"/></svg>' })
    ok(stageRec.canvas.layers.backdrop ~= nil and item(a).obj == before, "a backdrop goes behind without rebuilding")
    local path = item(a).path
    mw:close()
    m3.release()
    local h = io.open(path, "rb")
    ok(h ~= nil, "a shared file is kept for the next time")
    if h then h:close() end
  end)

  try("start animation", function()
    gaugeEl:animate({ value = 100 }, { ms = 600, ease = "linear" }):onDone(function() done[#done + 1] = "tween" end)
    handle = buttonEl:effect("blink", { period = 200 })
    ok(not handle.done, "an effect runs until stopped")
  end)
  -- a script's own animation of compiled art: a tween, then a definition, chained, on cairn's timers
  local art, artSeq, artMid, defined = nil, nil, nil, nil
  local function drawn()
    local rec = node(aw, art)
    local layer = rec and rec.canvas and rec.canvas.layers.dot
    local f = layer and layer.file and io.open(layer.file, "rb")
    if not f then return "" end
    local text = f:read("*a")
    f:close()
    return text
  end
  try("art animation", function()
    art = cairn.mudart.load('{"format":1,"viewBox":[0,0,100,40],"layers":[{"id":"dot","box":[0,0,10,10],"svg":"<rect width=\\"10\\" height=\\"10\\" fill=\\"{{fill}}\\"/>","slots":{"fill":"#000000"}}]}',
      { id = "an_art", layout = { size = { h = 4 } } })
    aw:add(art)
    artSeq = cairn.anim.sequence(
      function() return art:target("dot"):animate({ x = 60 }, { ms = 500, ease = "linear" }) end,
      function()
        art:define({ id = "tint", target = "dot", slot = "fill", keys = { { 0 }, { 200, "#ff0000" } } })
        defined = art:run("tint")
        return defined
      end)
  end)
  tempTimer(0.25, function() try("art middle", function() artMid = drawn() end) end)
  tempTimer(0.3, function()
    try("middle", function()
      mid = obj(aw, "an_g").value
    end)
  end)
  tempTimer(0.35, function() try("flash", function() flashed = flashed or node(aw, "an_b").fx == true end) end)
  tempTimer(0.45, function() try("flash", function() flashed = flashed or node(aw, "an_b").fx == true end) end)
  tempTimer(1.2, function()
    try("animation", function()
      ok(mid and mid > 5 and mid < 95, "the gauge moves: " .. tostring(mid))
      ok(obj(aw, "an_g").value == 100 and done[1] == "tween", "it ends and says so")
      ok(flashed, "the effect flashes")
      handle:stop()
      ok(handle.done and not node(aw, "an_b").fx, "stop ends the effect")
      local x = tonumber((tostring(artMid):match("translate%((%d+%.?%d*) ")))
      note("art tween half way: translate " .. tostring(x) .. "; at the end: " .. tostring(drawn():match("translate%([^)]*%)")) .. " " .. tostring(drawn():match("#%x%x%x%x%x%x")))
      ok(x and x > 5 and x < 55, "the part moves: " .. tostring(x))
      ok(artSeq.done and defined and defined.done, "the chain runs to the end")
      ok(drawn():find("translate(60 0)", 1, true) ~= nil and drawn():find("#ff0000", 1, true) ~= nil, "and stays: " .. drawn())
      aw:close()
    end)

    local wanted = { "tabbed windows", "radar", "editor change events", "keyboard focus", "scene", "second map", "main window" }
    local said = {}
    for _, r in ipairs(abi.reports) do said[#said + 1] = r.name end
    local all = table.concat(said, "; ")
    note("reported: " .. all)
    for _, name in ipairs(wanted) do
      if name ~= "tabbed windows" then ok(all:find(name, 1, true) ~= nil, "reported: " .. name) end
    end

    for _, line in ipairs(getLines(before, getLineCount())) do
      if line:find("cairn error", 1, true) or line:find("was not created", 1, true) or line:find("Lua error", 1, true) then
        ok(false, "console: " .. line)
      elseif line:find("[cairn warn", 1, true) then
        note("console: " .. line)
      end
    end
    local good, err = pcall(function() dofile(ROOT .. "/tests/mudlet-services.lua")(cairn, ok, function() finish(result) end) end)
    if not good then
      ok(false, "services: " .. tostring(err))
      finish(result)
    end
  end)
end
