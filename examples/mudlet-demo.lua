-- SPDX-License-Identifier: GPL-3.0-or-later
-- Every cairn widget, in Mudlet. In Mudlet's command line type (with your own path):
--
--   lua dofile("/Users/you/cairn-lua/examples/mudlet-demo.lua")
--
-- Then "cairndemo" opens it again. Nothing is sent to the game: the demo's commands are caught by a
-- temporary alias and shown in the log at the bottom.
local here = debug.getinfo(1, "S").source:match("^@(.*)[/\\]examples[/\\][^/\\]*$")
assert(here, "load this file with dofile and a full path")
dofile(here .. "/tests/mudlet-load.lua")(here)
local cairn = require("cairn")

local function open()
  local log = cairn.Console({ id = "demo_log", size = { h = 6 } })
  local function say(text) log:append(tostring(text)) end

  if cairnDemoAlias then killAlias(cairnDemoAlias) end
  cairnDemoAlias = tempAlias("^demo (.*)$", function() say("command typed for you: demo " .. matches[2]) end)

  local hull = cairn.Gauge({ id = "demo_hull", value = 73, max = 100, text = "hull 73%" })
  local power = cairn.Gauge({ id = "demo_power", value = 40, max = 100 })
  local toggle = cairn.Toggle({ text = "Shields" })
  toggle:on("toggle", function(e) say("shields " .. tostring(e.value)) end)
  local input = cairn.Input({ value = "" })
  input:on("submit", function(e) say("you typed: " .. e.value) end)
  local slider = cairn.Slider({ value = 5, max = 10 })
  slider:onChange(function(v) say("slider " .. v) power.value = v * 10 end)
  local animate = cairn.Button({ text = "Animate" })
  animate:on("click", function()
    power.value = 0
    power:animate({ value = 100 }, { ms = 1500, ease = "outBounce" })
    animate:effect("blink", { period = 300, ms = 1500 })
  end)
  local graph = cairn.Graph({ samples = 40 })
  for i = 1, 40 do graph:push(math.floor(50 + 45 * math.sin(i / 4))) end
  local lights = cairn.Lights({ names = { "power", "warp", "comms" } })
  lights:set("power", true)
  local basics = cairn.Stack({ title = "Basics" }, cairn.Label({ text = "A label, gauges, a toggle, an input, a slider, a graph and lights" }),
    hull, power, cairn.Stack({ dir = "row", size = { h = 2 } }, toggle, animate), input, slider, graph, lights, cairn.Joystick())

  local computed = cairn.Label({ id = "demo_computed" })
  computed:bind("text", cairn.computed("'shields ' + fmt(s, 0) + '%  ' + si(w, 'W')", { s = "data:demo.shields", w = "data:demo.watts" }))
  local bound = cairn.Gauge({ max = 100 })
  bound:bind("value", "data:demo.shields")
  local bump = cairn.Button({ text = "Change the data" })
  local n = 0
  local function change()
    n = n + 1
    cairn.data.set("demo.shields", (n * 23) % 101)
    cairn.data.set("demo.watts", n * 6400000)
  end
  bump:on("click", change)
  local items = { { id = "phaser", name = "Phaser" }, { id = "torpedo", name = "Torpedo" }, { id = "probe", name = "Probe" } }
  local list = cairn.List({ items = items, item = "name", verbFor = "demo fire {id}" })
  local data = cairn.Stack({ title = "Data & lists" }, cairn.Label({ text = "Bound and computed values; list rows run commands" }), computed, bound, bump, list)

  local tree = cairn.Tree({ items = { { text = "Deck 1", expanded = true, children = { { text = "Bridge" }, { text = "Ready room" } } }, { text = "Deck 2", children = { { text = "Sickbay" } } } } })
  tree:on("select", function(e) say("tree: " .. tostring(e.value.text or e.value)) end)
  local tbl = cairn.Table({ columns = { "name", "class", "range" }, items = { { name = "Nova", class = "scout", range = 12 }, { name = "Orion", class = "cruiser", range = 40 } } })
  tbl:on("select", function(e) say("table: " .. e.value.name) end)
  local radar = cairn.Radar({ range = 10, contacts = { { name = "Nova", bearing = 40, range = 6 }, { name = "Orion", bearing = 250, range = 9 } } })
  radar:on("pick", function(e) say("radar: " .. e.value.name) end)
  local trees = cairn.Stack({ title = "Tree, table, radar" }, tree, tbl, radar)

  local editor = cairn.Editor({ value = "Edit me, then press Submit.", size = { h = 6 } })
  editor:on("submit", function(e) say("editor: " .. e.value) end)
  local art = cairn.Stack({ title = "Art & chrome" }, cairn.Elbow({ text = "elbow", size = { h = 3 } }), cairn.Band({ text = "band", role = "a" }),
    cairn.Image({ src = "demo.png", alt = "put demo.png in the profile folder to see a picture" }), cairn.Scene({ alt = "a scene: stars" }), editor,
    cairn.Statusbar({ { id = "a", text = "status bar" }, { id = "b", text = "segment two" } }))

  local map = cairn.Stack({ title = "Map" }, cairn.Label({ text = "Mudlet's own mapper" }), cairn.Map({}))

  local menu = cairn.Menubar({
    { label = "Theme", items = { { label = "Plain", command = "plain" }, { label = "LCARS", command = "lcars" }, { sep = true },
      { label = "Red alert", command = "red" }, { label = "Stand down", command = "normal" } } },
    { label = "Open", items = { { label = "Workspace", command = "workspace" }, { label = "Two tiled windows", command = "tile" } } },
  })

  local window = cairn.wm:window({ id = "cairndemo", title = "cairn on Mudlet", surface = "float", at = { x = "5%", y = "3%" }, size = { w = "80%", h = "90%" } },
    menu, cairn.Tabs({ id = "demo_tabs" }, basics, data, trees, art, map), log)

  local function workspace()
    local body = cairn.Console({ lines = { "A workspace: menus, panes, a status line and prompts." } })
    local ws
    ws = cairn.workspace({ id = "demo", title = "cairn workspace",
      menus = { { label = "File", items = { { label = "Ask a name", command = "ask", key = "F5" }, { label = "Close", command = "close" } } } },
      panes = { dir = "row", children = { { element = cairn.List({ items = { "one", "two" } }), size = "25%" }, { element = body } } },
      status = { { id = "msg", text = "File menu, or F5" } } })
    ws:on("command", function(e)
      if e.command == "close" then
        ws:close()
      else
        ws:prompt("Your name?", "", function(name)
          ws:confirm("Greet " .. tostring(name) .. "?", function(yes) if yes then body:append("Hello " .. tostring(name)) end end)
        end)
      end
    end)
  end

  menu:on("select", function(e)
    local c = e.value
    if c == "plain" or c == "lcars" then cairn.wm:setTheme(c)
    elseif c == "red" or c == "normal" then cairn.wm.theme.state = c
    elseif c == "workspace" then workspace()
    elseif c == "tile" then
      local a = cairn.wm:window({ id = "demo_a", title = "left" }, "left window")
      local b = cairn.wm:window({ id = "demo_b", title = "right" }, "right window")
      cairn.wm:screen("main"):tile("row", a, b)
    end
  end)

  change()
  say("Ready. Try the tabs and the menus.")
  return window
end

if cairnDemoCommand then killAlias(cairnDemoCommand) end
cairnDemoCommand = tempAlias("^cairndemo$", function() open() end)
cairnDemoWindow = open()
