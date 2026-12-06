-- SPDX-License-Identifier: GPL-3.0-or-later
-- cairn.mudlet.lua: the cairn host ABI for Mudlet (Lua 5.1, LuaJIT).
--
-- TODO: Needs to be tested against Mudlet. Check every Mudlet and Geyser call named here against
-- the target Mudlet version. Every name was checked against the vendored Geyser files
-- (waypointmu-libs/mudlet-lua/files/lua/geyser) and the engine's lang/lua/mudlet, but no Mudlet
-- install and no Lua interpreter were available, so nothing here has been run.
--
-- Shape: the same table as hosts/cairn.wpmu.lua (wm, anim, workspace, catalogue, callback, log,
-- install), so src/host.lua can point here unchanged.
--
-- Layers. Each entry says which layer it goes through:
--   [Geyser] a Geyser class or method (files/lua/geyser). Geyser calls the Mudlet C functions.
--   [C]      a Mudlet C function called directly. The engine implements each one in
--            lang/lua/mudlet. cecho is GUIUtils.lua.
--   [Lua]    state kept in this file, with no Mudlet object behind it. Bindings and events are
--            routed here.
--   [stub]   degraded: returns the neutral value cairn expects. The reason is in the comment.

-- ---------------------------------------------------------------------------------------------
-- Helpers.

-- A degrading entry: returns a neutral value. cairn tolerates these (docs/stubs.md).
local function neutral(value)
  return function() return value end
end

-- A name safe for a Mudlet object name (they are global).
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

-- A fraction (0 to 1) as a Geyser percent string.
local function pct(f)
  return string.format("%.4f%%", f * 100)
end

-- [C] echo, with cecho (GUIUtils.lua) colouring the level prefix. The text goes through echo,
-- so colour tags inside it are not read.
local function log(level, text)
  local colour = ({ error = "<red>", warn = "<yellow>", info = "<green>" })[level] or ""
  cecho(colour .. "[cairn " .. tostring(level) .. "] <reset>")
  echo(tostring(text) .. "\n")
end

local warned = {}
local function warnOnce(key, text)
  if not warned[key] then
    warned[key] = true
    log("info", text)
  end
end

-- ---------------------------------------------------------------------------------------------
-- State kept on this side. Mudlet has no retained tree, so cairn's nodes map to Geyser objects
-- here. trees[treeName].nodes[cairnId] = record { id, name, widget, obj, parent, children,
-- props, tree, on, live, binds, inner, rowObjs }.

local trees = {}        -- tree name -> { nodes = {} }
local windows = {}      -- window id -> { id, title, surface, screen, z, obj }
local windowOrder = {}  -- window ids in the order they were opened
local frames = {}       -- screen name -> { uw, tree }, so a frame can be replaced
local screens = {}      -- screen name -> true
local currentScreen = "main"
local windowZ = 0
local packageData = {}  -- wm.data: a flat map keyed by path (session only, not saved)
local bindings = {}     -- source string ("data:x.y", "gmcp:A.B.c") -> list of { rec, prop }
local gmcpEvents = {}   -- gmcp event name -> true, once its handler is registered
local wmHandlers = {}   -- functions given to wm.on
local wmEventsOn = false
local themes = { plain = { name = "plain", roles = {}, fonts = {}, shapes = {}, sounds = {}, states = { normal = {} } } }
local currentTheme, themeState = "plain", "normal"
local callbacks = {}    -- callback id -> cairn function (see abi.callback)
local nameSeq = 0

local function nextName(prefix)
  nameSeq = nameSeq + 1
  return prefix .. nameSeq
end

-- Sends a cairn event to the callback cairn registered for it on this node. rec.on is the node's
-- cairn event table: rec.on[name].callback is the callback id.
local function dispatch(rec, eventName, value)
  local spec = rec.on and rec.on[eventName]
  local f = spec and spec.callback and callbacks[spec.callback]
  if f then f({ tree = rec.tree, node = rec.id, name = eventName, value = value }) end
end

-- ---------------------------------------------------------------------------------------------
-- Props. Props with no Mudlet form stay in rec.props only.

local function applyProps(rec, props)
  local obj = rec.obj
  for k, v in pairs(props) do rec.props[k] = v end
  local p = rec.props

  if rec.widget == "label" then
    -- Geyser.Label:echo(message) wraps echo(name, text) [C].
    if props.text ~= nil then obj:echo(tostring(props.text)) end
    -- Geyser.Label:setStyleSheet(css) wraps setLabelStyleSheet [C]. fill is the background and
    -- color the text colour, both as CSS colour values.
    if props.fill ~= nil or props.color ~= nil then
      local css = ""
      if p.fill ~= nil then css = css .. "background-color: " .. tostring(p.fill) .. "; " end
      if p.color ~= nil then css = css .. "color: " .. tostring(p.color) .. "; " end
      obj:setStyleSheet(css)
    end
    -- setLabelToolTip [C] (engine: lang/lua/mudlet/labelfns.go).
    if props.tip ~= nil then setLabelToolTip(rec.name, tostring(props.tip)) end

  elseif rec.widget == "gauge" then
    -- Geyser.Gauge:setValue(current, max, text). The gauge is a Geyser.Container of three labels
    -- (back, front, text), each made with Geyser.Label:new, which calls createLabel [C].
    if (props.value ~= nil or props.max ~= nil) and type(p.value) == "number" then
      obj:setValue(p.value, type(p.max) == "number" and p.max or 100)
    end
    if props.text ~= nil then obj:setText(tostring(props.text)) end -- Geyser.Gauge:setText
    if props.fill ~= nil then
      local r, g, b = Geyser.Color.parse(tostring(props.fill)) -- GeyserColor.lua
      if r then obj:setColor(r, g, b) end                       -- Geyser.Gauge:setColor
    end
    if props.tip ~= nil then obj:setToolTip(tostring(props.tip)) end -- Geyser.Gauge:setToolTip

  elseif rec.widget == "console" then
    -- Geyser.MiniConsole:clear wraps clearWindow [C]; each line goes in with Geyser.Window:echo,
    -- which calls echo(name, text) [C]. Lines are sent whole on each change, so this replaces.
    if type(props.lines) == "table" then
      obj:clear()
      for _, line in ipairs(props.lines) do
        obj:echo(tostring(line) .. "\n")
      end
    end

  elseif rec.widget == "button" then
    -- Geyser.Button:setMsg(msg) sets the text. A click runs the function set in buildNode.
    if props.text ~= nil then obj:setMsg(tostring(props.text)) end

  elseif rec.widget == "input" then
    -- Geyser.CommandLine:clear and append wrap the command line's text [C].
    if props.value ~= nil then
      obj:clear()
      if tostring(props.value) ~= "" then obj:append(tostring(props.value)) end
    end

  elseif rec.widget == "list" then
    -- Mudlet has no list widget. The list is a Geyser.ScrollBox holding a Geyser.VBox of
    -- Geyser.Label rows (one label per row, stacked by the VBox). Rebuilt whenever rows change.
    if props.rows ~= nil then
      for _, row in ipairs(rec.rowObjs) do row:delete() end
      rec.rowObjs = {}
      for i, row in ipairs(type(props.rows) == "table" and props.rows or {}) do
        local label = Geyser.Label:new({
          name = nextName(rec.name .. "_row"), width = "100%", height = "1c", fillBg = 1,
        }, rec.inner)
        label:echo(tostring(row.text or ""))
        local value = row.value
        label:setClickCallback(function() dispatch(rec, "select", value) end)
        rec.rowObjs[i] = label
      end
    end
  end
  -- Other props (style_*, placeholder, enabled, scope, ...) have no Mudlet form here.
end

-- ---------------------------------------------------------------------------------------------
-- Data binding. Mudlet has no binding, so it is done here. A bound prop is re-applied when its
-- source changes:
--   data:<path> and var:<path>  wm.data.set(path, v) refreshes these, from packageData.
--   gmcp:<Pkg.Path.key>         a Mudlet event, "gmcp.<Pkg.Path>", fires when the GMCP table
--                               changes (the engine's layer_test.go uses this event name). The
--                               value is read from the global gmcp table.
--   cmcp:...                    not fed on Mudlet (no source in this host).
--   =<expr>                     computed values are not evaluated here (skipped).

local function readPath(root, dotted)
  local v = root
  for part in string.gmatch(dotted, "[^%.]+") do
    if type(v) ~= "table" then return nil end
    v = v[part]
  end
  return v
end

local function resolveSource(src)
  local kind, path = src:match("^(%a+):(.+)$")
  if kind == "data" or kind == "var" then return packageData[path] end
  if kind == "gmcp" then return readPath(_G.gmcp, path) end
  return nil
end

local function refreshSource(src)
  local list = bindings[src]
  if not list then return end
  local v = resolveSource(src)
  for _, b in ipairs(list) do
    if b.rec.live then applyProps(b.rec, { [b.prop] = v }) end
  end
end

local function ensureGmcpEvent(path)
  local prefix = path:match("^(.*)%.[^%.]+$")
  if not prefix then return end
  local ev = "gmcp." .. prefix
  if gmcpEvents[ev] then return end
  gmcpEvents[ev] = true
  -- [C] registerAnonymousEventHandler (engine: lang/lua/mudlet/events.go)
  registerAnonymousEventHandler(ev, function()
    for src in pairs(bindings) do
      if src:match("^gmcp:") then refreshSource(src) end
    end
  end)
end

local function bindRec(rec, prop, src)
  bindings[src] = bindings[src] or {}
  table.insert(bindings[src], { rec = rec, prop = prop })
  rec.binds = rec.binds or {}
  rec.binds[prop] = src
  local kind, path = src:match("^(%a+):(.+)$")
  if kind == "gmcp" then ensureGmcpEvent(path) end
  applyProps(rec, { [prop] = resolveSource(src) })
end

local function unbindRec(rec, prop)
  local src = rec.binds and rec.binds[prop]
  if not src then return end
  rec.binds[prop] = nil
  local list = bindings[src] or {}
  for i = #list, 1, -1 do
    if list[i].rec == rec and list[i].prop == prop then table.remove(list, i) end
  end
  if #list == 0 then bindings[src] = nil end
end

local function unbindAll(rec)
  for prop in pairs(rec.binds or {}) do unbindRec(rec, prop) end
end

-- ---------------------------------------------------------------------------------------------
-- Node records. A node becomes a Geyser object under its parent's Geyser object.

-- Widgets built here: label (Geyser.Label), button (Geyser.Button), input (Geyser.CommandLine),
-- gauge (Geyser.Gauge), console (Geyser.MiniConsole), list (Geyser.ScrollBox of rows), frame
-- (Adjustable.Container, movable and resizable), and containers: Geyser.VBox and Geyser.HBox
-- stack their children, Geyser.Container does not (grid, split, tabs).
-- Other widgets (tree, table, map, radar, image, scene, editor, elbow, band) are not created.
local function unsupportedWidget(widget)
  warnOnce("widget:" .. tostring(widget),
    "cairn: widget '" .. tostring(widget) .. "' has no Mudlet form here and is not created")
end

local buildNode

-- Creates the Geyser object for a cairn node under `parent`, then its children.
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
  local w = sub.widget
  local obj, widget, container, inner
  local clickable = false

  if w == "frame" then
    -- Adjustable.Container:new is a Geyser.Container the user can move and resize by its border.
    widget, container = "frame", true
    obj = Adjustable.Container:new(cons, parentObj)
  elseif sub.children then
    -- Geyser.VBox stacks children in a column and Geyser.HBox in a row. The window root is a
    -- column (Window:_init sets dir = "col"). Other containers use Geyser.Container.
    widget, container = w, true
    if w == "stack" and l.dir == "row" then
      obj = Geyser.HBox:new(cons, parentObj)
    elseif w == "stack" then
      obj = Geyser.VBox:new(cons, parentObj)
    else
      obj = Geyser.Container:new(cons, parentObj)
    end
  elseif w == "label" then
    -- Geyser.Label:new calls createLabel(windowname, name, x, y, w, h, fillBg) [C].
    widget, clickable = "label", true
    cons.fillBg = 1
    obj = Geyser.Label:new(cons, parentObj)
  elseif w == "button" then
    -- Geyser.Button:new. Its press is wired through setClickCallback.
    widget, clickable = "button", true
    obj = Geyser.Button:new(cons, parentObj)
  elseif w == "input" then
    -- Geyser.CommandLine:new calls createCommandLine [C]. setAction runs on submit.
    widget = "input"
    obj = Geyser.CommandLine:new(cons, parentObj)
  elseif w == "gauge" then
    -- Geyser.Gauge:new builds its three labels through Geyser.Label:new.
    widget, clickable = "gauge", true
    obj = Geyser.Gauge:new(cons, parentObj)
  elseif w == "console" then
    -- Geyser.MiniConsole:new calls createMiniConsole(windowname, name, x, y, w, h) [C].
    widget = "console"
    obj = Geyser.MiniConsole:new(cons, parentObj)
  elseif w == "list" then
    -- No list widget in Geyser: a ScrollBox holding a VBox of rows (rows are labels).
    widget = "list"
    obj = Geyser.ScrollBox:new(cons, parentObj)
    inner = Geyser.VBox:new({ name = name .. "_rows", width = "100%" }, obj)
  else
    unsupportedWidget(w)
    return nil
  end
  if not obj then return nil end

  local rec = {
    id = sub.id, name = name, widget = widget, obj = obj, parent = parent, tree = treeName,
    container = container, children = {}, props = {}, on = sub.on, live = true,
    inner = inner, rowObjs = {},
  }
  t.nodes[sub.id] = rec
  if parent then parent.children[sub.id] = rec end

  -- Click wiring: label and button, and a gauge through its front label (the Gauge class has no
  -- click callback of its own).
  if clickable and widget == "label" then
    obj:setClickCallback(function() dispatch(rec, "click") end)           -- Geyser.Label
  elseif clickable and widget == "gauge" then
    obj.front:setClickCallback(function() dispatch(rec, "click") end)     -- front label of the gauge
  elseif clickable and widget == "button" then
    obj:setClickFunction(function() dispatch(rec, "click") end)           -- Geyser.Button
  end
  if widget == "input" then
    obj:setAction(function(text) dispatch(rec, "submit", text) end)       -- Geyser.CommandLine
  end

  applyProps(rec, sub.props or {})
  for _, c in ipairs(sub.children or {}) do
    buildNode(t, treeName, c, rec)
  end
  return rec
end

-- Removes a record and its descendants from the index, and drops their bindings.
local function forget(t, rec)
  rec.live = false
  unbindAll(rec)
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
      local rec = t.nodes[p.node]
      if rec then
        local value = p.value
        if value == nil or value == "" then
          unbindRec(rec, p.prop)
        elseif tostring(value):sub(1, 1) == "=" then
          warnOnce("computed", "cairn: computed bindings are not evaluated on Mudlet (skipped)")
        else
          unbindRec(rec, p.prop)
          bindRec(rec, p.prop, tostring(value))
        end
      end
    end
  end
end

-- ---------------------------------------------------------------------------------------------
-- Windows. Each cairn window is a Geyser.UserWindow: it has a title, floats or docks, and holds a
-- Geyser.VBox that stacks the window's children.

-- Geyser.UserWindow dock positions (UserWindow:setDockPosition): "l", "r", "t", "b", "floating".
local dockCodes = { left = "l", right = "r", top = "t", bottom = "b" }

local function closeWindow(id)
  local w = windows[id]
  if not w then return end
  trees[id] = nil
  w.obj:delete() -- Geyser.Container:delete (closes the user window)
  windows[id] = nil
  for i, x in ipairs(windowOrder) do
    if x == id then table.remove(windowOrder, i) break end
  end
end

local function openWindow(spec, node)
  spec = spec or {}
  local id = (spec.id ~= nil and tostring(spec.id) ~= "") and tostring(spec.id) or nextName("cairn_window_")
  if windows[id] then closeWindow(id) end

  local size, at = spec.size or {}, spec.at or {}
  local docked = spec.surface == "dock" and dockCodes[spec.dock] ~= nil
  -- Geyser.UserWindow:new(cons). titleText sets the title; docked = false floats the window.
  local obj = Geyser.UserWindow:new({
    name = safeName(id),
    titleText = spec.title,
    x = geyserLen(at.x),
    y = geyserLen(at.y),
    width = geyserLen(size.w),
    height = geyserLen(size.h),
    docked = docked,
    dockPosition = docked and dockCodes[spec.dock] or nil,
  })
  -- The window's children stack in a VBox that fills the user window.
  local root = Geyser.VBox:new({ name = safeName(id) .. "_root", width = "100%", height = "100%" }, obj)

  local t = { nodes = {} }
  trees[id] = t
  local rootId = node and node.id or "root"
  local rootRec = { id = rootId, name = safeName(id), widget = "stack", obj = root, container = true,
    children = {}, props = {}, tree = id, live = true, rowObjs = {} }
  t.nodes[rootId] = rootRec
  for _, c in ipairs(node and node.children or {}) do
    buildNode(t, id, c, rootRec)
  end

  windowZ = windowZ + 1
  windows[id] = { id = id, title = spec.title or "", surface = spec.surface or "window",
    screen = currentScreen, z = windowZ, obj = obj }
  windowOrder[#windowOrder + 1] = id
  return { id = id, tree = id }
end

local function emitWm(e)
  for _, h in ipairs(wmHandlers) do h(e) end
end

-- ---------------------------------------------------------------------------------------------
-- The ABI.

local abi = {
  wm = {
    -- op(windowId, op, arg): window operations.
    op = function(id, op, arg)
      local w = windows[id]
      if not w then return nil end
      local o = w.obj
      if op == "close" then
        closeWindow(id)
      elseif op == "raise" then
        o:raise()                                       -- Geyser.Container:raise
      elseif op == "minimise" then
        o:hide()                                        -- Geyser.UserWindow:hide
      elseif op == "restore" then
        o:show()                                        -- Geyser.UserWindow:show
      elseif op == "title" then
        w.title = arg
        o:setTitle(tostring(arg))                       -- Geyser.UserWindow:setTitle
      elseif op == "surface" then
        if arg == "float" then o:setDockPosition("floating") end -- Geyser.UserWindow:setDockPosition
        -- "tile" is applied by wm.tile. Other surfaces: see the stubs below.
      elseif op == "dock" then
        o:setDockPosition(dockCodes[arg] or "floating") -- Geyser.UserWindow:setDockPosition
      elseif op == "float" then
        o:setDockPosition("floating")
        if type(arg) == "table" then o:move(geyserLen(arg.x), geyserLen(arg.y)) end -- Geyser.UserWindow:move
      end
      -- [stub] maximise, tab, spec: Mudlet has no maximised or tabbed user windows, and no window
      -- variants. The request is ignored.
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
      -- [C] getMainWindowSize (engine: lang/lua/mudlet/system.go): the main window size in px.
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

    -- window(spec, node): [Geyser] a Geyser.UserWindow with a VBox root.
    window = function(spec, node) return openWindow(spec, node) end,

    -- focus(windowId, head): [stub] no Mudlet function sets focus. The engine has hasFocus
    -- (approximated) and setTextEditTabMovesFocus, and the vendored files have no setter. The
    -- missing function is a focus setter for a label, window or command line.
    focus = neutral(nil),

    -- frame(screen, node): [Geyser] a Geyser.UserWindow titled with the screen name, holding the
    -- frame's children in a VBox. node == nil removes the frame. Returns the tree name, so cairn
    -- mounts the frame (src/screen.lua).
    frame = function(screen, node)
      local old = frames[screen]
      if old then
        trees[old.tree] = nil
        old.uw:delete()
        frames[screen] = nil
      end
      if node == nil then return nil end
      local tree = safeName(screen) .. "_frame"
      local uw = Geyser.UserWindow:new({ name = tree, titleText = screen, docked = false,
        x = "0%", y = "0%", width = "100%", height = "100%" })
      local root = Geyser.VBox:new({ name = tree .. "_root", width = "100%", height = "100%" }, uw)
      local t = { nodes = {} }
      trees[tree] = t
      local rootRec = { id = node.id or "root", name = tree, widget = "stack", obj = root, container = true,
        children = {}, props = {}, tree = tree, live = true, rowObjs = {} }
      t.nodes[rootRec.id] = rootRec
      for _, c in ipairs(node.children or {}) do buildNode(t, tree, c, rootRec) end
      frames[screen] = { uw = uw, tree = tree }
      return tree
    end,

    -- tile(screen, direction, windowIds): [Geyser] the windows share the screen in equal strips
    -- (Geyser.UserWindow:move and resize, with percent sizes). The strips are not resizable by
    -- the user: Geyser.Adjustable.Container wraps Geyser containers, and these are user windows.
    tile = function(screen, dir, ids)
      local n = #ids
      if n == 0 then return end
      for i, id in ipairs(ids) do
        local w = windows[id]
        if w then
          local f, share = (i - 1) / n, 1 / n
          if dir == "row" then
            w.obj:move(pct(f), "0%")
            w.obj:resize(pct(share), "100%")
          else
            w.obj:move("0%", pct(f))
            w.obj:resize("100%", pct(share))
          end
        end
      end
    end,

    -- show(screen, head): [Geyser] shows the windows of the screen (show) and hides the rest
    -- (hide). The head is ignored: Mudlet has one main window.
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

    -- on(handler): [C] registerAnonymousEventHandler, for the events the engine raises:
    -- sysWindowResizeEvent (the main window, as kind "head") and sysUserWindowResizeEvent (a user
    -- window, as kind "window"). [stub] sysWindowMousePressEvent and sysWindowMouseReleaseEvent
    -- are not raised by the engine (lang/lua/mudlet), so the press and release kinds never fire.
    on = function(handler)
      wmHandlers[#wmHandlers + 1] = handler
      if not wmEventsOn then
        wmEventsOn = true
        registerAnonymousEventHandler("sysWindowResizeEvent", function(_, w, h)
          emitWm({ kind = "head", head = "main", detail = "resize", value = { w = w, h = h } })
        end)
        registerAnonymousEventHandler("sysUserWindowResizeEvent", function(_, w, h, name)
          emitWm({ kind = "window", window = name, detail = "resize", value = { w = w, h = h } })
        end)
      end
    end,

    data = {
      -- get(path): [Lua] the value at a path. set(path, value): [Lua] stores it and refreshes the
      -- elements bound to that path with "data:" or "var:" sources.
      get = function(path) return packageData[path] end,
      set = function(path, value)
        packageData[path] = value
        refreshSource("data:" .. path)
        refreshSource("var:" .. path)
      end,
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
    -- [stub] workspaces (menus, panes, status line, prompts) have no Mudlet form here. cairn gets
    -- a nil tree, and its later calls do nothing.
    open = neutral(nil),
    call = neutral(nil),
  },

  -- catalogue(): the events each drawable widget raises (src/core.lua eventsOf).
  catalogue = function()
    return {
      label = { "click" },
      gauge = { "click" },
      button = { "click" },
      input = { "submit" },
      list = { "select" },
      console = {},
      frame = {},
    }
  end,

  -- callback(fn): [Lua] stores fn and returns its id. The widget closures call it through
  -- dispatch(), from the Geyser click and submit callbacks [Geyser] -> [C].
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
