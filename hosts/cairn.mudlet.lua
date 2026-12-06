-- SPDX-License-Identifier: GPL-3.0-or-later
-- cairn.mudlet.lua: the cairn host ABI for Mudlet (Lua 5.1, LuaJIT).
--
-- TODO: Needs to be tested against Mudlet. Check every Mudlet and Geyser call named here against
-- the target Mudlet version. Every name was checked against the vendored Geyser files
-- (waypointmu-libs/mudlet-lua/files/lua/geyser) and the engine's lang/lua/mudlet, but no Mudlet
-- install and no Lua interpreter were available, so nothing here has been run.
--
-- Shape: the same table as hosts/cairn.wpmu.lua, so src/host.lua can point here unchanged.
--
-- Layers. Each entry says which layer it goes through:
--   [Geyser] a Geyser class or method (files/lua/geyser). Geyser calls the Mudlet C functions.
--   [C]      a Mudlet C function called directly (echo, registerAnonymousEventHandler,
--            getMainWindowSize, setLabelToolTip). cecho is GUIUtils.lua, built on echo.
--   [Lua]    state kept in this file, because Mudlet has no object for it. Nothing is drawn.
--   [stub]   degraded: returns the neutral value cairn expects. The reason is in the comment.

-- ---------------------------------------------------------------------------------------------
-- Helpers.

-- A degrading entry: returns a neutral value. cairn tolerates these (docs/stubs.md).
local function neutral(value)
  return function() return value end
end

-- A name safe for a Mudlet window name (they are global).
local function safeName(s)
  return (tostring(s):gsub("[^%w_]", "_"))
end

-- A wire length (src/element.lua: "12c" for cells, "50%" for percent) as a Geyser constraint.
-- Geyser reads "Nc" (characters) and "N%" (GeyserTests uses "4c" and "40%"). Fractions such as
-- "1fr" have no Geyser form, so they give nil and Geyser's default applies.
local function geyserLen(v)
  if v == nil then return nil end
  local s = tostring(v)
  if s:match("^%d+%.?%d*c$") or s:match("^%d+%.?%d*%%$") then return s end
  return nil
end

-- [C] echo, with cecho (GUIUtils.lua) colouring the level prefix. The text goes through echo,
-- so colour tags inside it are not read.
local function log(level, text)
  local colour = ({ error = "<red>", warn = "<yellow>", info = "<green>" })[level] or ""
  cecho(colour .. "[cairn " .. tostring(level) .. "] <reset>")
  echo(tostring(text) .. "\n")
end

-- ---------------------------------------------------------------------------------------------
-- State kept on this side. Mudlet has no retained tree, so cairn's nodes map to Geyser objects
-- here. trees[windowId].nodes[cairnId] = { id, name, widget, obj, parent, children, props }.

local trees = {}        -- window id (also the tree name) -> { nodes = {} }
local windows = {}      -- window id -> { id, title, surface, screen, z, obj }
local windowOrder = {}  -- window ids in the order they were opened
local screens = {}      -- screen name -> true
local currentScreen = "main"
local windowZ = 0
local packageData = {}  -- wm.data: a flat map keyed by path (not saved)
local themes = { plain = { name = "plain", roles = {}, fonts = {}, shapes = {}, sounds = {}, states = { normal = {} } } }
local currentTheme, themeState = "plain", "normal"
local callbacks = {}    -- callback id -> cairn function (see abi.callback)
local nameSeq = 0
local warnedWidgets = {}

local function nextName(prefix)
  nameSeq = nameSeq + 1
  return prefix .. nameSeq
end

-- Widgets drawn on Mudlet: label (Geyser.Label), gauge (Geyser.Gauge), console
-- (Geyser.MiniConsole). Containers (a node with children) are Geyser containers. Other widgets
-- (button, input, list, tree, table, map, radar, image, scene, editor, elbow, band) are not
-- created: see the report.
local function unsupportedWidget(widget)
  if not warnedWidgets[widget] then
    warnedWidgets[widget] = true
    log("info", "cairn: widget '" .. tostring(widget) .. "' is not drawn on Mudlet (not created)")
  end
end

-- Sets props on a record's Geyser object. Props with no Mudlet form stay in rec.props only.
local function applyProps(rec, props)
  local obj = rec.obj
  for k, v in pairs(props) do rec.props[k] = v end
  local p = rec.props

  if rec.widget == "label" then
    -- Geyser.Label:echo(message) wraps echo(name, text) [C].
    if props.text ~= nil then obj:echo(tostring(props.text)) end
    -- Geyser.Label:setStyleSheet(css) wraps setLabelStyleSheet [C]. fill is the background, color
    -- the text colour, both as CSS colour values.
    if props.fill ~= nil or props.color ~= nil then
      local css = ""
      if p.fill ~= nil then css = css .. "background-color: " .. tostring(p.fill) .. "; " end
      if p.color ~= nil then css = css .. "color: " .. tostring(p.color) .. "; " end
      obj:setStyleSheet(css)
    end
    -- setLabelToolTip [C] (in the engine's lang/lua/mudlet/labelfns.go).
    if props.tip ~= nil then setLabelToolTip(rec.name, tostring(props.tip)) end

  elseif rec.widget == "gauge" then
    -- Geyser.Gauge:setValue(current, max, text): a front label, a back label and a text label
    -- (GeyserGauge.lua 579-581), each created with createLabel [C] by Geyser.Label:new.
    if props.value ~= nil or props.max ~= nil then
      if type(p.value) == "number" then
        obj:setValue(p.value, type(p.max) == "number" and p.max or 100)
      end
    end
    if props.text ~= nil then obj:setText(tostring(props.text)) end -- Geyser.Gauge:setText
    if props.fill ~= nil then
      local r, g, b = Geyser.Color.parse(tostring(props.fill)) -- GeyserColor.lua
      if r then obj:setColor(r, g, b) end                       -- Geyser.Gauge:setColor
    end
    if props.tip ~= nil then obj:setToolTip(tostring(props.tip)) end -- Geyser.Gauge:setToolTip

  elseif rec.widget == "console" then
    -- Geyser.MiniConsole:clear wraps clearWindow [C]; each line is echoed into the console.
    if type(props.lines) == "table" then
      obj:clear()
      for _, line in ipairs(props.lines) do
        obj:echo(tostring(line) .. "\n") -- Geyser.Window:echo, which calls echo(name, text) [C]
      end
    end
  end
  -- Other props (style_*, placeholder, enabled, scope, items, ...) have no Mudlet form here.
end

local buildNode

-- Creates the Geyser object for a cairn node under the parent record, then its children.
buildNode = function(t, treeName, sub, parent)
  local l = sub.layout or {}
  local name = safeName(treeName) .. "_" .. safeName(sub.id)
  local cons = {
    name = name,
    width = geyserLen(l.w),
    height = geyserLen(l.h),
    hidden = l.hidden and true or false, -- Geyser creates the element hidden
  }
  local parentObj = parent and parent.obj or nil
  local obj, widget, container

  if sub.children then
    -- Geyser.VBox stacks children in a column and Geyser.HBox in a row, so these do the layout.
    -- The window root is a column (Window:_init sets dir = "col"). Other containers (grid, split,
    -- tabs, frame) use Geyser.Container, which does not lay its children out.
    container, widget = true, sub.widget
    if sub.widget == "stack" and l.dir == "row" then
      obj = Geyser.HBox:new(cons, parentObj)
    elseif sub.widget == "stack" then
      obj = Geyser.VBox:new(cons, parentObj)
    else
      obj = Geyser.Container:new(cons, parentObj)
    end
  elseif sub.widget == "label" then
    -- Geyser.Label:new calls createLabel(windowname, name, x, y, w, h, fillBg) [C].
    widget = "label"
    cons.fillBg = 1
    obj = Geyser.Label:new(cons, parentObj)
  elseif sub.widget == "gauge" then
    -- Geyser.Gauge:new builds three labels (back, front, text) through Geyser.Label:new.
    widget = "gauge"
    obj = Geyser.Gauge:new(cons, parentObj)
  elseif sub.widget == "console" then
    -- Geyser.MiniConsole:new calls createMiniConsole(windowname, name, x, y, w, h) [C].
    widget = "console"
    obj = Geyser.MiniConsole:new(cons, parentObj)
  else
    unsupportedWidget(sub.widget)
    return nil
  end
  if not obj then return nil end

  local rec = {
    id = sub.id, name = name, widget = widget, obj = obj, parent = parent,
    container = container, children = {}, props = {},
  }
  t.nodes[sub.id] = rec
  if parent then parent.children[sub.id] = rec end

  -- Click: cairn's node.on.click carries the callback id from abi.callback. Geyser's
  -- Label:setClickCallback calls setLabelClickCallback [C] (windows.go, labelCallbacks).
  -- Gauges are not wired: their clicks land on the child labels, which Geyser owns.
  local click = sub.on and sub.on.click
  if widget == "label" and click and click.callback then
    local cbId, tree, nodeId = click.callback, treeName, sub.id
    obj:setClickCallback(function()
      local f = callbacks[cbId]
      if f then f({ tree = tree, node = nodeId, name = "click" }) end
    end)
  end

  applyProps(rec, sub.props or {})
  for _, c in ipairs(sub.children or {}) do
    buildNode(t, treeName, c, rec)
  end
  return rec
end

-- Removes a record and its descendants from the tree index.
local function forget(t, rec)
  t.nodes[rec.id] = nil
  for _, c in pairs(rec.children) do forget(t, c) end
end

-- Applies one batch of cairn patches to a tree. Operations (src/element.lua): insert, remove,
-- replace, set_prop, set_layout, bind.
local function patch(treeName, patches)
  local t = trees[treeName]
  if not t then return end
  for _, p in ipairs(patches) do
    local op = p.op
    if op == "insert" then
      local parent = t.nodes[p.node]
      -- Geyser appends the child; cairn's insert index is not honoured.
      if parent and parent.container then buildNode(t, treeName, p.sub, parent) end
    elseif op == "remove" then
      local rec = t.nodes[p.node]
      if rec then
        forget(t, rec)
        if rec.parent then rec.parent.children[rec.id] = nil end
        rec.obj:delete() -- Geyser.Container:delete (deleteLabel / deleteMiniConsole [C])
      end
    elseif op == "replace" then
      local rec = t.nodes[p.node]
      if rec and rec.parent then
        local parent = rec.parent
        forget(t, rec)
        parent.children[rec.id] = nil
        rec.obj:delete()
        buildNode(t, treeName, p.sub, parent)
      end
    elseif op == "set_prop" then
      local rec = t.nodes[p.node]
      if rec then applyProps(rec, { [p.prop] = p.value }) end
    elseif op == "set_layout" then
      local rec = t.nodes[p.node]
      if rec then
        local layout = p.layout or {}
        if layout.hidden ~= nil then
          if layout.hidden then rec.obj:hide() else rec.obj:show() end -- hideWindow / showWindow [C]
        end
        local w, h = geyserLen(layout.w), geyserLen(layout.h)
        if w or h then rec.obj:resize(w, h) end -- Geyser.Container:resize, which calls resizeWindow [C]
      end
    elseif op == "bind" then
      -- [stub] Geyser has no data binding. cairn's "gmcp:", "data:" and "var:" sources would need
      -- a Mudlet event handler per source. Bindings are ignored; the node keeps its last value.
    end
  end
end

-- ---------------------------------------------------------------------------------------------
-- Windows. Each cairn window is a Geyser.VBox at the top level (the Geyser root).

local function closeWindow(id)
  local w = windows[id]
  if not w then return end
  w.obj:delete() -- Geyser.Container:delete
  windows[id] = nil
  trees[id] = nil
  for i, x in ipairs(windowOrder) do
    if x == id then table.remove(windowOrder, i) break end
  end
end

local function openWindow(spec, node)
  spec = spec or {}
  local id = (spec.id ~= nil and tostring(spec.id) ~= "") and tostring(spec.id) or nextName("cairn_window_")
  if windows[id] then closeWindow(id) end

  local size, at = spec.size or {}, spec.at or {}
  -- Geyser.VBox:new with no container adds the window to the Geyser root.
  local obj = Geyser.VBox:new({
    name = safeName(id),
    x = geyserLen(at.x),
    y = geyserLen(at.y),
    width = geyserLen(size.w),
    height = geyserLen(size.h),
  })

  local t = { nodes = {} }
  trees[id] = t
  local rootId = node and node.id or "root"
  local root = { id = rootId, name = safeName(id), widget = "stack", obj = obj, container = true,
    children = {}, props = {} }
  t.nodes[rootId] = root
  for _, c in ipairs(node and node.children or {}) do
    buildNode(t, id, c, root)
  end

  windowZ = windowZ + 1
  windows[id] = { id = id, title = spec.title or "", surface = spec.surface or "window",
    screen = currentScreen, z = windowZ, obj = obj }
  windowOrder[#windowOrder + 1] = id
  return { id = id, tree = id }
end

-- ---------------------------------------------------------------------------------------------
-- The ABI.

local abi = {
  wm = {
    -- op(windowId, op, arg): window operations.
    op = function(id, op, arg)
      local w = windows[id]
      if not w then return nil end
      if op == "close" then
        closeWindow(id)
      elseif op == "raise" then
        w.obj:raise()   -- Geyser.Container:raise
      elseif op == "minimise" then
        w.obj:hide()    -- Geyser.Container:hide, which calls hideWindow [C]
      elseif op == "restore" then
        w.obj:show()    -- Geyser.Container:show, which calls showWindow [C]
      elseif op == "title" then
        -- [Lua] stored only: a Geyser container has no title bar.
        w.title = arg
      end
      -- [stub] surface, maximise, dock, float, tab, spec: Mudlet has no docking, floating, tabs,
      -- maximise or variants for containers. The request is ignored.
      return nil
    end,

    -- info(): windows, screens, current screen, console, heads.
    info = function()
      local list = {}
      for _, id in ipairs(windowOrder) do
        local w = windows[id]
        if w then
          list[#list + 1] = { id = w.id, title = w.title, surface = w.surface, z = w.z, screen = w.screen }
        end
      end
      local names = {}
      for name in pairs(screens) do names[#names + 1] = name end
      -- [C] getMainWindowSize (engine: lang/lua/mudlet/system.go): the main window's size in px.
      local w, h = getMainWindowSize()
      return {
        windows = list,
        screens = names,
        current = currentScreen,
        -- The Mudlet main console. cairn's patches cannot target it.
        console = { id = "main" },
        heads = { { name = "main", w = w, h = h } },
        reducedMotion = false, -- Mudlet has no such setting
      }
    end,

    -- window(spec, node): [Geyser] a Geyser.VBox at the top level, with the node's children.
    window = function(spec, node) return openWindow(spec, node) end,

    -- focus(windowId, head): [stub] Mudlet has no focus for Geyser containers. Ignored.
    focus = neutral(nil),

    -- frame(screen, node): [stub] Mudlet has no frame chrome. nil makes cairn skip mounting it
    -- (src/screen.lua).
    frame = neutral(nil),

    -- tile(screen, direction, windowIds): [stub] Mudlet has no tiling. Windows keep their own
    -- geometry.
    tile = neutral(nil),

    -- show(screen, head): [Geyser] shows the windows of the screen (Container:show) and hides the
    -- rest (Container:hide). The head is ignored: Mudlet has one main window.
    show = function(name, head)
      if name == nil then return end
      currentScreen = name
      screens[name] = true
      for _, w in pairs(windows) do
        if w.screen == name then w.obj:show() else w.obj:hide() end
      end
    end,

    -- screen(name): [Lua] a named screen. Windows opened after this join the current screen.
    screen = function(name)
      if name ~= nil then screens[name] = true end
      return nil
    end,

    -- patch(tree, patches): [Geyser] see patch() above.
    patch = function(tree, patches) patch(tree, patches) end,

    -- on(handler): [stub] Mudlet raises no window-manager events cairn reads (window, screen,
    -- focus, theme, head). The handler is never called.
    on = neutral(nil),

    data = {
      -- get(path), set(path, value): [Lua] a flat map, for this session only.
      get = function(path) return packageData[path] end,
      set = function(path, value) packageData[path] = value end,
    },

    theme = {
      -- [Lua] Mudlet has no theme system. Themes carry empty roles and fonts, so cairn's colour
      -- roles fall back to the widget defaults.
      -- get(): { current, state }. get(name): that theme, or the plain one.
      get = function(name)
        if name == nil then return { current = currentTheme, state = themeState } end
        return themes[name] or themes.plain
      end,
      set = function(name)
        if themes[name] then currentTheme = name end
      end,
      register = function(spec)
        themes[spec.name] = spec
        return spec.name
      end,
      extend = function(base, name, over)
        local t = {}
        for k, v in pairs(themes[base] or themes.plain) do t[k] = v end
        for k, v in pairs(over or {}) do t[k] = v end
        t.name = name
        themes[name] = t
        return name
      end,
      state = function(s) themeState = s end,
    },
  },

  -- anim: Mudlet has no renderer animation. available is false, so cairn never calls these and
  -- degrades to the end state (src/anim.lua). The entries exist so the shape matches.
  anim = {
    available = false,
    tween = neutral(nil),
    effect = neutral(nil),
    stop = neutral(nil),
    pause = neutral(nil),
    resume = neutral(nil),
    done = neutral(nil),
  },

  workspace = {
    -- [stub] workspaces (menus, panes, status line, prompts) have no Mudlet form. cairn gets a
    -- nil tree, and its later calls do nothing.
    open = neutral(nil),
    call = neutral(nil),
  },

  -- catalogue(): the events each drawable widget raises (src/core.lua eventsOf). A label raises
  -- click, from setClickCallback [Geyser]. Gauges and consoles raise none here.
  catalogue = function()
    return { label = { "click" }, gauge = {}, console = {} }
  end,

  -- callback(fn): [Lua] stores fn and returns its id. Clicks reach fn through the closures set in
  -- buildNode (Label:setClickCallback [Geyser] -> setLabelClickCallback [C]).
  callback = function(fn)
    local id = nextName("cairn_cb_")
    callbacks[id] = fn
    return id
  end,

  -- log(level, text): [C] echo, with the level prefix coloured by cecho (GUIUtils.lua).
  log = log,

  -- install(api): [Lua] publish the library as the global cairn_api.
  install = function(api)
    _G.cairn_api = api
  end,
}

return abi
