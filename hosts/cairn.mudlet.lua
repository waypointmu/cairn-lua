-- SPDX-License-Identifier: GPL-3.0-or-later
-- cairn.mudlet.lua: the cairn host ABI for Mudlet (5.x, Lua 5.1), built on Geyser.
--
-- Tested in Mudlet 5.1.2 on macOS (tests/mudlet.sh). What works, what is approximated and what Mudlet
-- cannot do is in one place: docs/mudlet.md.
-- Anything approximated or missing is reported once through abi.gmcp.supportReport (cairn's report
-- path) and kept in abi.reports, so nothing is silently dropped.
--
-- How it works. Mudlet has no retained widget tree, so this file keeps cairn's: a record per node
-- (widget, props, layout, children, bindings) and the Geyser objects drawn for it. A property change
-- redraws that widget; a structural change (insert, remove, replace, visibility, layout) rebuilds the
-- container that holds it, so order, grids and tabs stay right.

local ease = require("cairn.ease")
local expr = require("cairn.expr")

local floor, max, min = math.floor, math.max, math.min

-- The whole host is made by this function, so a contained package gets a copy of its own: its windows,
-- themes, data, screens, callbacks and animations are separate from everyone else's. `P` is the policy of
-- such a copy (nil for the ordinary host), from cairn.contained:
--   name           the package's name, shown on every window
--   log(level, s)  where messages go
--   send(s)        sends a command to the game, or refuses
--   lines          true when it may read game data
--   file(path)     the absolute path of one of the package's own files, or nil
--   closed()       told when the player closes a window
local function make(P)

-- ---------------------------------------------------------------------------------------------
-- Reports and logging.

local abi = { reports = {} }

local function log(level, text)
  if P then return P.log(level, tostring(text)) end
  local colour = ({ error = "<red>", warn = "<yellow>", info = "<green>" })[level] or ""
  cecho("\n" .. colour .. "[cairn " .. tostring(level) .. "]<reset> ")
  echo(tostring(text) .. "\n")
end

local reported = {}
local function supportReport(pkg, items)
  for _, it in ipairs(items or {}) do
    local key = it.kind .. " " .. it.name .. " " .. it.reason
    if not reported[key] then
      reported[key] = true
      abi.reports[#abi.reports + 1] = it
      log("info", "not fully supported on Mudlet: " .. it.kind .. " " .. it.name .. " (" .. it.reason .. ")")
      -- Only a game that speaks GMCP+ is told, and never about a contained package: the names in its
      -- reports are its own text, and sending them would be sending to the game without permission.
      if not P and type(rawget(_G, "gmcp")) == "table" and gmcp.GNext and sendGMCP and yajl then
        sendGMCP("GNext.Support.Report " .. yajl.to_string({ package = pkg ~= "" and pkg or nil, items = { it } }))
      end
    end
  end
end

local function degraded(kind, name, reason)
  supportReport("", { { kind = kind, name = name, reason = reason or "not_implemented" } })
end

-- ---------------------------------------------------------------------------------------------
-- State.

local trees = {}        -- tree id -> { id, root, uw, screen }
local windows = {}      -- window id -> { id, title, surface, screen, z, uw, tree, saved }
local windowOrder = {}
local frames = {}       -- screen name -> { tree, uw }
local screens = { main = true }
local currentScreen = "main"
local windowZ = 0
local packageData = {}
local wmHandlers = {}
local callbacks = {}
local nameSeq = 0
-- A profile may hold more than one copy of cairn (a package bundles its own), and Mudlet's widget
-- names are shared, so each copy after the first marks its names.
local copyNumber = (rawget(_G, "cairn_copies") or 0) + 1
rawset(_G, "cairn_copies", copyNumber)
local mapperRec = nil
local gmcpEvents = {}
local workspaces = {}

local function nextName(prefix)
  nameSeq = nameSeq + 1
  if P then return "cairnpkg" .. copyNumber .. "_" .. tostring(prefix):sub(1, 80) .. "_" .. nameSeq end
  if copyNumber > 1 then return prefix .. copyNumber .. "_" .. nameSeq end
  return prefix .. nameSeq
end

-- Geyser names are global and Mudlet finds native widgets by name, so a name is never used twice:
-- a deleted widget's late repaint (a button repaints after its own click) must not hit its successor.
local function part(rec, suffix)
  return nextName(rec.name .. "_" .. suffix)
end

local function silence(o)
  if o.setState then o.setState = function() return true end end
  for _, name in ipairs(o.windows or {}) do
    local child = o.windowList[name]
    if child then silence(child) end
  end
end

-- Every widget is hidden before it is deleted: hiding works for every native kind (mapper, scroll
-- box, console, command line), where deleting alone can leave one painted on screen.
local function trash(o)
  if not o then return end
  silence(o)
  pcall(o.hide, o)
  o:delete()
end

local function safeName(s)
  return (tostring(s):gsub("[^%w_]", "_"))
end

local function emitWm(e)
  for _, h in ipairs(wmHandlers) do
    local ok, err = pcall(h, e)
    if not ok then log("error", "window manager handler: " .. tostring(err)) end
  end
end

-- ---------------------------------------------------------------------------------------------
-- Themes. A colour is a role of the current theme (or of its current state), else a CSS colour.

local themes = {
  plain = { name = "plain", fonts = {}, shapes = {}, sounds = {},
    roles = { bg = "#101010", fg = "#e6e6e6", p = "#3a4a6a", s = "#4a4a4a", a = "#7a5cff", alert = "#b33939", ok = "#2f8f4e", warn = "#b8860b", panel = "#1b1b1b" },
    states = { normal = {}, red = { p = "#a11d1d", s = "#6b1414", panel = "#2a0d0d" } } },
  lcars = { name = "lcars", fonts = {}, shapes = {}, sounds = {},
    roles = { bg = "#000000", fg = "#ffcc99", p = "#cc99cc", s = "#9999ff", a = "#ff9900", alert = "#cc4444", ok = "#99cc66", warn = "#ffcc66", panel = "#111122" },
    states = { normal = {}, red = { p = "#cc2222", s = "#992222", a = "#ff4444" } } },
}
local currentTheme, themeState = "plain", "normal"

-- A contained package's colours go into Qt style sheets and rich text, so only plain colours pass.
local function colour(c)
  c = tostring(c)
  if #c <= 40 and (c:find("^#%x+$") or c:find("^%a+$") or c:find("^rgba?%([%d%s,%.%%]+%)$")) then return c end
  return "#808080"
end

local function role(name)
  if name == nil or name == "" then return nil end
  local t = themes[currentTheme] or themes.plain
  local st = t.states and t.states[themeState]
  local c = (st and st[name]) or (t.roles and t.roles[name]) or themes.plain.roles[name] or tostring(name)
  if P then return colour(c) end
  return c
end

local function css(parts)
  local out = {}
  for i = 1, #parts, 2 do
    if parts[i + 1] ~= nil then out[#out + 1] = parts[i] .. ": " .. tostring(parts[i + 1]) .. ";" end
  end
  return table.concat(out, " ")
end

-- ---------------------------------------------------------------------------------------------
-- Text.

local function escape(s)
  return (tostring(s == nil and "" or s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub("\n", "<br>"))
end

-- Tooltips are rich text in Qt.
local function tipText(s)
  if P then return "<qt>" .. escape(s) .. "</qt>" end
  return tostring(s)
end

local function ulen(s)
  local n = 0
  for _ in tostring(s):gmatch("[^\128-\191]") do n = n + 1 end
  return n
end

local function pad(s, width)
  s = tostring(s == nil and "" or s)
  return s .. string.rep(" ", max(0, width - ulen(s)))
end

local function show(v)
  if type(v) == "table" then return tostring(v.text or v.label or v.name or v.id or "?") end
  return expr.format(v)
end

-- ---------------------------------------------------------------------------------------------
-- Data and bindings. Sources: data:<path>, var:<name>, gmcp:<path>, and "=<expr>".

local function walk(root, dotted)
  local v = root
  for part in tostring(dotted):gmatch("[^%.]+") do
    if type(v) ~= "table" then return nil end
    local nxt = v[part]
    if nxt == nil then nxt = v[tonumber(part) or part] end
    v = nxt
  end
  return v
end

local function dataGet(path)
  if packageData[path] ~= nil then return packageData[path] end
  -- a path inside a stored table: data.set("ops", {target = 1}) then "ops.target"
  local head, rest = tostring(path), nil
  while true do
    local h, tail = head:match("^(.*)%.([^%.]+)$")
    if not h then return nil end
    head, rest = h, rest and (tail .. "." .. rest) or tail
    if packageData[head] ~= nil then return walk(packageData[head], rest) end
  end
end

local function vars(rec, name)
  while rec do
    local v = rec.props.vars
    if type(v) == "table" and v[name] ~= nil then return v[name] end
    rec = rec.parent
  end
  return nil
end

local function resolve(source, rec)
  local kind, path = tostring(source):match("^(%a+):(.+)$")
  if kind == "data" then return dataGet(path) end
  if kind == "gmcp" then
    if P and not P.lines then
      degraded("feature", "game data bindings without the lines permission", "denied")
      return nil
    end
    return walk(rawget(_G, "gmcp"), path)
  end
  if kind == "var" then
    local v = vars(rec, path)
    if v ~= nil then return v end
    return dataGet(path)
  end
  if kind == "cmcp" then
    degraded("feature", "cmcp bindings")
    return nil
  end
  return dataGet(source)
end

local compiled = {}
local function evaluate(source, rec)
  local f = compiled[source]
  if f == nil then
    local ok, result = pcall(expr.compile, source)
    if not ok then
      log("error", "bad computed value '" .. source .. "': " .. tostring(result))
      result = false
    end
    compiled[source], f = result, result
  end
  if not f then return nil end
  return f(function(name)
    local scope = rec.props.scope
    if type(scope) == "table" and scope[name] ~= nil then return resolve(scope[name], rec) end
    if rec.props[name] ~= nil then return rec.props[name] end
    local v = vars(rec, name)
    if v ~= nil then return v end
    return dataGet(name)
  end)
end

local function boundValue(rec, source)
  if source:sub(1, 1) == "=" then return evaluate(source:sub(2), rec) end
  return resolve(source, rec)
end

-- A prop as it should be drawn: an animation's value, then a binding's, then the set one.
local function prop(rec, name)
  if rec.anim and rec.anim[name] ~= nil then return rec.anim[name] end
  if rec.binds and rec.binds[name] then return boundValue(rec, rec.binds[name]) end
  return rec.props[name]
end

local function style(rec, name)
  local st = rec.props.style
  if name == "fill" or name == "color" then
    local v = prop(rec, name)
    if v ~= nil then return role(v) end
  end
  if type(st) == "table" and st[name] ~= nil then return role(st[name]) end
  return nil
end

-- ---------------------------------------------------------------------------------------------
-- Events and verbs.

-- A value fit to stand inside a command: no line ends, and not the player's command separator.
local function clean(v)
  local out = tostring(v):gsub("[%c]", " ")
  local separator = getCommandSeparator and getCommandSeparator() or ";;"
  if separator ~= "" then out = out:gsub((separator:gsub("%p", "%%%0")), " ") end
  return out
end

-- A verb runs as typed input. Values that fill its {placeholders} are cleaned, so data from a game
-- cannot add a second command.
local function runCommand(command, args, value)
  local missing = false
  local text = tostring(command):gsub("{([%w_%.]+)}", function(name)
    local v
    if type(args) == "table" and args[name] ~= nil then
      v = args[name]
      if type(v) == "string" and v:find("^%a+:") then v = resolve(v) end
    elseif type(value) == "table" then
      v = walk(value, name)
    elseif name == "value" or name == "id" then
      v = value
    end
    if v == nil then
      missing = true
      return ""
    end
    return clean(expr.format(v))
  end)
  if missing then
    log("warn", "command not sent, a value is missing: " .. tostring(command))
    return
  end
  -- A contained package's command goes to the game only: expandAlias would run the player's aliases,
  -- among them "lua" and the package manager's own.
  if P then return P.send((text:gsub("%c", " "))) end
  expandAlias(text)
end

local function dispatch(rec, eventName, value)
  local spec = rec.on and rec.on[eventName]
  if not spec then return end
  if spec.command and spec.command ~= "" then runCommand(spec.command, spec.args, value) end
  local f = spec.callback and callbacks[spec.callback]
  if f then
    local ok, err = pcall(f, { tree = rec.tree.id, node = rec.id, name = eventName, value = value })
    if not ok then log("error", eventName .. " handler: " .. tostring(err)) end
  end
end

-- ---------------------------------------------------------------------------------------------
-- Layout.

local SINGLE = { label = true, button = true, input = true, gauge = true, menubar = true, statusbar = true, band = true, row = true }
local LINE = 22

local function length(v)
  if v == nil then return nil end
  local s = tostring(v)
  if P then
    local n = tonumber(s:match("^(%d+%.?%d*)"))
    if n and n > (s:find("%%$") and 100 or s:find("c$") and 400 or 4000) then return nil end
  end
  if s:find("^%d+%.?%d*c$") or s:find("^%d+%.?%d*%%$") then return s end
  -- A layout's own unit ("u") is a pixel in a graphical client.
  local px = s:match("^(%d+)px$") or s:match("^(%d+)u$")
  if px then return tonumber(px) end
  return nil
end

local function fraction(v) return v and tonumber(tostring(v):match("^(%d+%.?%d*)fr$")) end

-- A row of one-line widgets is itself one line high, not whatever height is spare.
local function oneLine(rec)
  if rec.widget ~= "stack" or rec.layout.dir ~= "row" or #rec.children == 0 then return false end
  for _, c in ipairs(rec.children) do
    if not SINGLE[c.widget] or c.layout.h then return false end
  end
  return true
end

-- Geyser constraints for a node inside a box that runs `dir` ("col" or "row").
local function constraints(rec, dir, name)
  local l = rec.layout
  local cons = { name = name or rec.name }
  local w, h = length(l.w), length(l.h)
  if dir == "col" then
    if h then
      cons.height, cons.v_policy = h, Geyser.Fixed
    elseif fraction(l.h) or l.weight then
      cons.v_stretch_factor = fraction(l.h) or l.weight
    elseif SINGLE[rec.widget] or oneLine(rec) then
      cons.height, cons.v_policy = LINE, Geyser.Fixed
    end
    if w then cons.width, cons.h_policy = w, Geyser.Fixed end
  else
    if w then
      cons.width, cons.h_policy = w, Geyser.Fixed
    elseif fraction(l.w) or l.weight then
      cons.h_stretch_factor = fraction(l.w) or l.weight
    end
    if h then cons.height, cons.v_policy = h, Geyser.Fixed end
  end
  if l.gap or l.pad then degraded("feature", "gap and pad spacing") end
  if l.min_w or l.min_h or l.max_w or l.max_h then degraded("feature", "minimum and maximum sizes") end
  if l.anchor and not (rec.parent and rec.parent.widget == "canvas") then
    degraded("feature", "art anchors", "unsupported_content")
  end
  return cons
end

local function fill(cons)
  cons.x, cons.y, cons.width, cons.height = 0, 0, "100%", "100%"
  return cons
end

-- ---------------------------------------------------------------------------------------------
-- Widgets. Each has make(rec, cons, parent) -> object, and draw(rec) which shows its props.

local widgets = {}
local build, destroy, rebuild, settle

local function label(name, parent, text, opts)
  opts = opts or {}
  local cons = { name = name, fillBg = 1 }
  for k, v in pairs(opts.cons or {}) do cons[k] = v end
  local o = Geyser.Label:new(cons, parent)
  o:setStyleSheet(css({ "background-color", opts.fill or role("panel"), "color", opts.color or role("fg"), "padding-left", "4px" }) .. (opts.extra or ""))
  o:echo(escape(text))
  return o
end

local function button(name, parent, text, onClick, opts)
  opts = opts or {}
  local cons = { name = name }
  for k, v in pairs(opts.cons or {}) do cons[k] = v end
  local o = Geyser.Button:new(cons, parent)
  o.msg = escape(text)
  o.style = "QLabel{" .. css({ "background-color", opts.fill or role("p"), "color", opts.color or role("fg"),
      "border-radius", opts.square and "0px" or "4px", "border", "1px solid " .. role(opts.square and "bg" or "s") })
    .. " qproperty-alignment: AlignCenter;}"
  o:setState("up")
  o:setClickFunction(onClick)
  return o
end

widgets.label = {
  make = function(rec, cons, parent)
    cons.fillBg = 1
    local o = Geyser.Label:new(cons, parent)
    o:setClickCallback(function() dispatch(rec, "click") end)
    return o
  end,
  draw = function(rec)
    local o = rec.obj
    local text = escape(show(prop(rec, "text")))
    local align = prop(rec, "align")
    if align == "center" then text = "<center>" .. text .. "</center>"
    elseif align == "right" or align == "end" then text = "<p align='right'>" .. text .. "</p>" end
    local fill_, colour = style(rec, "fill") or "transparent", style(rec, "color") or role("fg")
    if rec.fx then fill_, colour = role("a"), role("bg") end
    o:setStyleSheet(css({ "background-color", fill_, "color", colour, "padding-left", "4px" }))
    o:echo(text)
    local tip = prop(rec, "tip")
    if tip then setLabelToolTip(o.name, tipText(tip)) end
  end,
}

widgets.button = {
  make = function(rec, cons, parent)
    local o = Geyser.Button:new(cons, parent)
    o:setClickFunction(function()
      if rec.props.toggle then
        rec.props.state = rec.props.state == "down" and "up" or "down"
        widgets.button.draw(rec)
        dispatch(rec, "toggle", rec.props.state == "down")
        dispatch(rec, "change", rec.props.state == "down")
      end
      dispatch(rec, "click")
    end)
    return o
  end,
  draw = function(rec)
    local o = rec.obj
    local active = prop(rec, "active")
    local down = prop(rec, "state") == "down" or active == true or active == "true"
    local fill_ = style(rec, "fill") or role("p")
    if down then fill_ = role("a") end
    if rec.fx then fill_ = role("alert") end
    o.msg = escape(show(prop(rec, "text")))
    o.style = "QLabel{" .. css({ "background-color", fill_, "color", style(rec, "color") or role("fg"), "border-radius", "4px",
      "border", "1px solid " .. role("s") }) .. " qproperty-alignment: AlignCenter;}"
    o:setState("up")
    local tip = prop(rec, "tip")
    if tip then setLabelToolTip(o.name, tipText(tip)) end
  end,
}

widgets.gauge = {
  make = function(rec, cons, parent)
    if rec.props.orientation == "vertical" then cons.orientation = "vertical" end
    local o = Geyser.Gauge:new(cons, parent)
    o.front:setClickCallback(function() dispatch(rec, "click") end)
    o.back:setClickCallback(function() dispatch(rec, "click") end)
    return o
  end,
  draw = function(rec)
    local o = rec.obj
    local lo = tonumber(prop(rec, "min")) or 0
    local hi = tonumber(prop(rec, "max")) or 100
    local v = tonumber(prop(rec, "value")) or 0
    local span = max(hi - lo, 0.000001)
    local text = prop(rec, "text")
    local colour = rec.fx and role("alert") or style(rec, "fill") or role("p")
    o.front:setStyleSheet(css({ "background-color", colour, "border-radius", "3px" }))
    o.back:setStyleSheet(css({ "background-color", role("panel"), "border", "1px solid " .. role("s"), "border-radius", "3px" }))
    o:setValue(max(0, min(v - lo, span)), span, "<span style='color:" .. role("fg") .. "'>&nbsp;" .. escape(text and show(text) or expr.format(v) .. " / " .. expr.format(hi)) .. "</span>")
    local tip = prop(rec, "tip")
    if tip then o:setToolTip(tipText(tip)) end
  end,
}

local function consoleColours(o)
  local function rgb(c)
    local r, g, b = Geyser.Color.parse(c)
    return r or 0, g or 0, b or 0
  end
  o:setColor(rgb(role("bg")))
  setFgColor(o.name, rgb(role("fg")))
  setBgColor(o.name, rgb(role("bg")))
end

local function miniConsole(cons, parent)
  cons.autoWrap = true
  cons.scrollBar = true
  cons.fontSize = 10
  return Geyser.MiniConsole:new(cons, parent)
end

widgets.console = {
  make = function(rec, cons, parent) return miniConsole(cons, parent) end,
  draw = function(rec)
    local o = rec.obj
    local lines = prop(rec, "lines")
    lines = type(lines) == "table" and lines or {}
    consoleColours(o)
    o:clear()
    for i = P and max(1, #lines - 999) or 1, #lines do o:echo(show(lines[i]) .. "\n") end
    rec.shown = #lines
  end,
}

widgets.input = {
  make = function(rec, cons, parent)
    local o = Geyser.CommandLine:new(cons, parent)
    o:setAction(function(text)
      rec.props.value = text
      dispatch(rec, "change", text)
      dispatch(rec, "submit", text)
    end)
    return o
  end,
  draw = function(rec)
    local o = rec.obj
    local v = prop(rec, "value")
    o:setStyleSheet("QPlainTextEdit{" .. css({ "background-color", role("panel"), "color", role("fg"), "border", "1px solid " .. role("s") }) .. "}")
    if v ~= nil and v ~= rec.drawn then
      o:clear()
      if tostring(v) ~= "" then o:print(tostring(v)) end
      rec.drawn = v
    end
    if prop(rec, "placeholder") then degraded("feature", "input placeholder") end
  end,
  keep = function(rec)
    local text = rec.obj.getText and rec.obj:getText()
    if text then rec.props.value = text end
    rec.drawn = nil
  end,
}

widgets.editor = {
  make = function(rec, cons, parent)
    local box = Geyser.VBox:new(cons, parent)
    rec.edit = Geyser.TextEdit:new({ name = part(rec, "text") }, box)
    if not prop(rec, "readonly") then
      rec.save = button(part(rec, "save"), box, "Submit", function()
        local text = rec.edit:getText()
        rec.props.value = text
        dispatch(rec, "change", text)
        dispatch(rec, "submit", text)
      end, { cons = { height = LINE, v_policy = Geyser.Fixed } })
    end
    -- Mudlet has no event for typing in a text box.
    degraded("feature", "editor change events (Submit button instead)")
    return box
  end,
  draw = function(rec)
    local v = prop(rec, "value")
    rec.edit:setStyleSheet("QPlainTextEdit{" .. css({ "background-color", role("panel"), "color", role("fg") }) .. "}")
    if v ~= nil and v ~= rec.drawn then
      rec.edit:setText(tostring(v))
      rec.drawn = v
    end
    rec.edit:setReadOnly(prop(rec, "readonly") and true or false)
    if prop(rec, "lang") then degraded("feature", "editor syntax highlighting") end
  end,
  keep = function(rec)
    rec.props.value = rec.edit:getText()
    rec.drawn = nil
  end,
}

-- Rows of labels in a scrolling box: lists and trees.
local ROW = 20

local function scroller(rec, cons, parent)
  return Geyser.ScrollBox:new(cons, parent)
end

-- The rows fill the box: padded with an empty area when short, narrowed for the scroll bar when long,
-- so there is never a horizontal one. Sizes are only final once the box is laid out (see settle).
local function sizeRows(rec)
  if not rec.obj or not rec.entries then return end
  trash(rec.inner)
  local width, height = rec.obj.get_width(), rec.obj.get_height()
  local content = #rec.entries * ROW
  local inner = max(width - (content > height and 18 or 2), 1)
  rec.inner = Geyser.VBox:new({ name = part(rec, "rows"), x = 0, y = 0, width = inner, height = max(content, height - 2, 1) }, rec.obj)
  rec.rows = {}
  for i, e in ipairs(rec.entries) do
    local row = label(part(rec, "row"), rec.inner, e.text, {
      cons = { height = ROW, v_policy = Geyser.Fixed },
      fill = e.selected and role("p") or role("panel"),
    })
    row:setClickCallback(e.click)
    rec.rows[i] = row
  end
  if content < height - 2 then
    label(part(rec, "rest"), rec.inner, "", { cons = { height = height - 2 - content, v_policy = Geyser.Fixed }, fill = role("panel") })
  end
end

-- Each row is a widget of its own, so a package's list is cut short rather than freeze the client.
local function drawRows(rec, entries)
  if P and #entries > 200 then
    for i = #entries, 201, -1 do entries[i] = nil end
    degraded("feature", "more than 200 rows in a list or tree", "limit")
  end
  rec.entries = entries
  sizeRows(rec)
end

-- Rows arrive as a list, or (as game data often is) as an object keyed by id: then in key order.
local function listOf(v)
  if type(v) ~= "table" then return {} end
  if #v > 0 or next(v) == nil then return v end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b)
    local x, y = tonumber(a), tonumber(b)
    if x and y then return x < y end
    return tostring(a) < tostring(b)
  end)
  local out = {}
  for i, k in ipairs(keys) do out[i] = v[k] end
  return out
end

local function rowText(rec, r)
  local columns = rec.props.columns
  if type(r) == "table" and r.text == nil and type(columns) == "table" then
    local parts = {}
    for i, c in ipairs(columns) do parts[i] = show(r[type(c) == "table" and c.key or c]) end
    return table.concat(parts, "  ")
  end
  return show(r)
end

local function rowValue(r)
  if type(r) == "table" and r.value ~= nil then return r.value end
  return r
end

widgets.list = {
  make = scroller,
  draw = function(rec)
    local entries = {}
    for i, r in ipairs(listOf(prop(rec, "rows"))) do
      local value = rowValue(r)
      entries[i] = { text = rowText(rec, r), selected = rec.selected == i, click = function()
        rec.selected = i
        widgets.list.draw(rec)
        dispatch(rec, "select", value)
      end }
    end
    drawRows(rec, entries)
  end,
  release = function(rec) rec.inner, rec.entries = nil, nil end,
}

widgets.tree = {
  make = scroller,
  draw = function(rec)
    local nodes = prop(rec, "nodes")
    rec.open = rec.open or {}
    local entries = {}
    local function add(list, depth, prefix)
      for i, n in ipairs(type(list) == "table" and list or {}) do
        local value = rowValue(n)
        local inner = type(n) == "table" and (n.children or (type(n.value) == "table" and n.value.children)) or nil
        local key = prefix .. "/" .. i
        local open = rec.open[key]
        if open == nil then open = type(n) == "table" and n.expanded == true end
        local mark = inner and (open and "▾ " or "▸ ") or "  "
        entries[#entries + 1] = { text = string.rep("    ", depth) .. mark .. rowText(rec, n), selected = rec.selected == key, click = function()
          rec.selected = key
          if inner then
            rec.open[key] = not open
            widgets.tree.draw(rec)
            dispatch(rec, "toggle", value)
          else
            widgets.tree.draw(rec)
            dispatch(rec, "select", value)
          end
        end }
        if inner and open then add(inner, depth + 1, key) end
      end
    end
    add(nodes, 0, "")
    drawRows(rec, entries)
  end,
  release = function(rec) rec.inner, rec.entries = nil, nil end,
}

local function columnsOf(rec, rows)
  local columns = prop(rec, "columns")
  local out = {}
  if type(columns) == "table" and #columns > 0 then
    for i, c in ipairs(columns) do
      if type(c) == "table" then
        out[i] = { key = c.key or c.id or c.name or i, title = c.title or c.label or c.key or c.id or tostring(i) }
      else
        out[i] = { key = c, title = tostring(c) }
      end
    end
    return out
  end
  local first = rows[1]
  if type(first) ~= "table" then return { { key = nil, title = "" } } end
  local keys = {}
  for k in pairs(first) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  for i, k in ipairs(keys) do out[i] = { key = k, title = tostring(k) } end
  return out
end

widgets.table = {
  make = function(rec, cons, parent) return miniConsole(cons, parent) end,
  draw = function(rec)
    local o = rec.obj
    local rows = listOf(prop(rec, "rows"))
    local columns = columnsOf(rec, rows)
    local function cell(r, c, i)
      if type(r) ~= "table" then return show(r) end
      local v = c.key ~= nil and r[c.key]
      if v == nil then v = r[i] end
      return show(v)
    end
    local widths = {}
    for i, c in ipairs(columns) do
      widths[i] = ulen(c.title)
      for _, r in ipairs(rows) do widths[i] = max(widths[i], min(ulen(cell(r, c, i)), 40)) end
    end
    consoleColours(o)
    o:clear()
    local head = {}
    for i, c in ipairs(columns) do head[i] = pad(c.title, widths[i]) end
    o:echo(table.concat(head, "  ") .. "\n")
    local selectable = prop(rec, "selectable") ~= false
    rec.links = {}
    for n, r in ipairs(rows) do
      local line = {}
      for i, c in ipairs(columns) do line[i] = pad(cell(r, c, i), widths[i]) end
      local text = table.concat(line, "  ")
      if selectable then
        local value = rowValue(r)
        rec.links[n] = function() dispatch(rec, "select", value) end
        o:echoLink(text, rec.links[n], "select", true)
        o:echo("\n")
      else
        o:echo(text .. "\n")
      end
    end
    rec.shown = #rows
  end,
}

-- A text radar: the centre is "+", north is up, each contact is a numbered mark with a legend.
widgets.radar = {
  make = function(rec, cons, parent) return miniConsole(cons, parent) end,
  draw = function(rec)
    local o = rec.obj
    local contacts = prop(rec, "contacts")
    contacts = type(contacts) == "table" and contacts or {}
    local range = tonumber(prop(rec, "range"))
    if not range or range <= 0 then
      range = 1
      for _, c in ipairs(contacts) do range = max(range, tonumber(c.range) or 0, math.abs(tonumber(c.x) or 0), math.abs(tonumber(c.y) or 0)) end
    end
    local R = 6
    local grid = {}
    for y = -R, R do
      grid[y] = {}
      for x = -R * 2, R * 2 do
        local d = math.sqrt((x / 2) ^ 2 + y * y)
        grid[y][x] = (math.abs(d - R) < 0.5) and "." or " "
      end
    end
    grid[0][0] = "+"
    local marks = {}
    for i, c in ipairs(contacts) do
      local x, y = tonumber(c.x), tonumber(c.y)
      if not x or not y then
        local b, r = math.rad(tonumber(c.bearing) or 0), tonumber(c.range) or 0
        x, y = math.sin(b) * r, math.cos(b) * r
      end
      local gx = floor(x / range * R * 2 + 0.5)
      local gy = floor(-y / range * R + 0.5)
      local mark = tostring(i <= 9 and i or "*")
      if grid[gy] and grid[gy][gx] then
        grid[gy][gx] = mark
        marks[#marks + 1] = i
      end
    end
    consoleColours(o)
    o:clear()
    for y = -R, R do
      local line = {}
      for x = -R * 2, R * 2 do line[#line + 1] = grid[y][x] end
      o:echo(table.concat(line) .. "\n")
    end
    rec.links = {}
    for i, c in ipairs(contacts) do
      rec.links[i] = function() dispatch(rec, "pick", c) end
      o:echoLink(string.format("%d %s", i, show(c)), rec.links[i], "pick", true)
      o:echo("\n")
    end
    degraded("widget", "radar (drawn as text)", "unsupported_widget")
  end,
}

local function imagePath(src)
  if type(src) ~= "string" or src == "" then return nil end
  if P then return P.file(src) end
  local path = src
  if src:sub(1, 1) ~= "/" and not src:find("^%a:[/\\]") then path = getMudletHomeDir() .. "/" .. src end
  local f = io.open(path, "rb")
  if not f then return nil end
  f:close()
  return path
end

widgets.image = {
  make = function(rec, cons, parent)
    cons.fillBg = 1
    local o = Geyser.Label:new(cons, parent)
    o:setClickCallback(function() dispatch(rec, "click") end)
    return o
  end,
  draw = function(rec)
    local o = rec.obj
    local path = imagePath(prop(rec, "src"))
    local alt = prop(rec, "alt")
    if path then
      o:setStyleSheet("border-image: url(\"" .. path:gsub("\\", "/"):gsub("\"", "") .. "\");")
      o:echo("")
      rec.path = path
    else
      o:setStyleSheet(css({ "background-color", role("panel"), "color", role("fg"), "border", "1px dashed " .. role("s") }))
      o:echo("<center>" .. escape(alt or "picture") .. "</center>")
      rec.path = nil
      degraded("package", "image not found: " .. tostring(prop(rec, "src")), "unsupported_content")
    end
    if alt then setLabelToolTip(o.name, tipText(alt)) end
  end,
}

widgets.scene = {
  make = function(rec, cons, parent)
    cons.fillBg = 1
    degraded("widget", "scene (shows its description)", "unsupported_widget")
    return Geyser.Label:new(cons, parent)
  end,
  draw = function(rec)
    local alt = prop(rec, "alt")
    rec.obj:setStyleSheet(css({ "background-color", role("bg"), "color", role("fg"), "border", "1px solid " .. role("s") }))
    rec.obj:echo("<center>" .. escape((alt and alt ~= "") and alt or "[scene]") .. "</center>")
  end,
}

widgets.map = {
  make = function(rec, cons, parent)
    if P then
      -- The profile has one mapper: a package showing it would take it from the player.
      degraded("widget", "map in a contained package", "unsupported_widget")
      cons.fillBg = 1
      return label(cons.name, parent, "[the map is not available to packages]", { cons = cons })
    end
    -- A profile has one mapper widget.
    if mapperRec and mapperRec ~= rec and mapperRec.obj then
      degraded("widget", "second map (Mudlet has one mapper)", "unsupported_widget")
      cons.fillBg = 1
      return label(cons.name, parent, "[the map is already shown elsewhere]", { cons = cons })
    end
    mapperRec = rec
    rec.mapper = Geyser.Mapper:new(cons, parent)
    return rec.mapper
  end,
  draw = function() end,
  release = function(rec)
    if mapperRec == rec then mapperRec = nil end
    -- Deleting a Geyser.Mapper leaves an embedded map on screen: it has to be hidden first.
    if rec.mapper then rec.mapper:hide() end
    rec.mapper = nil
  end,
}

widgets.elbow = {
  make = function(rec, cons, parent)
    cons.fillBg = 1
    return Geyser.Label:new(cons, parent)
  end,
  draw = function(rec)
    local corner = tostring(prop(rec, "corner") or "top-left"):gsub("_", "-")
    local v, h = corner:match("^(%a+)%-(%a+)$")
    v, h = v or "top", h or "left"
    local fill_ = style(rec, "fill") or role(prop(rec, "role") or "p")
    -- Padding keeps the text clear of the rounded corner.
    rec.obj:setStyleSheet(css({ "background-color", fill_, "color", role("bg"), "border-" .. v .. "-" .. h .. "-radius", "24px",
      "padding-left", h == "left" and "26px" or "4px", "padding-right", h == "right" and "26px" or "4px" }))
    rec.obj:echo(escape(prop(rec, "text") or prop(rec, "label") or ""))
  end,
}

widgets.band = {
  make = widgets.elbow.make,
  draw = function(rec)
    local fill_ = style(rec, "fill") or role(prop(rec, "role") or "p")
    rec.obj:setStyleSheet(css({ "background-color", fill_, "color", role("bg"), "padding-left", "8px" }))
    rec.obj:echo(escape(prop(rec, "text") or prop(rec, "label") or ""))
  end,
}

local function menuItems(menu) return type(menu.items) == "table" and menu.items or {} end

local function closeMenu(rec)
  if rec.popup then
    trash(rec.popup)
    rec.popup = nil
    rec.popupItems = nil
  end
end

local function openMenu(rec, index)
  local again = rec.popupIndex == index and rec.popup
  closeMenu(rec)
  if again then return end
  local menu = rec.menus[index]
  local items = menuItems(menu)
  local anchor = rec.titles[index]
  local host = rec.tree.uw
  rec.popup = Geyser.VBox:new({ name = nextName(rec.name .. "_popup"), x = anchor.get_x(),
    y = anchor.get_y() + anchor.get_height() - (rec.tree.offset or 0),
    width = 200, height = max(1, min(#items, P and 40 or #items)) * ROW }, host)
  rec.popupIndex = index
  rec.popupItems = {}
  for i, it in ipairs(items) do
    if P and i > 40 then break end
    local command = it.command or it.cmd
    local text = it.sep and "──────────" or (tostring(it.label or command or "") .. ((it.key and it.key ~= "") and ("   " .. it.key) or ""))
    local off = it.sep or (rec.disabled and rec.disabled[command])
    local row = label(nextName(rec.name .. "_item"), rec.popup, text, {
      cons = { height = ROW, v_policy = Geyser.Fixed }, fill = role("s"), color = off and role("panel") or role("fg") })
    local function pick()
      if off then return end
      closeMenu(rec)
      if rec.onCommand then
        rec.onCommand(command)
      else
        dispatch(rec, "select", command)
      end
    end
    row:setClickCallback(pick)
    rec.popupItems[i] = pick
  end
  raiseWindow(rec.popup.name)
  for _, name in ipairs(rec.popup.windows) do raiseWindow(name) end
end

widgets.menubar = {
  make = function(rec, cons, parent) return Geyser.HBox:new(cons, parent) end,
  draw = function(rec)
    closeMenu(rec)
    for _, t in ipairs(rec.titles or {}) do trash(t) end
    rec.menus = type(prop(rec, "menus")) == "table" and prop(rec, "menus") or {}
    rec.titles = {}
    for i, m in ipairs(rec.menus) do
      local title = m.label or m.title or "menu"
      rec.titles[i] = button(part(rec, "menu"), rec.obj, title, function() openMenu(rec, i) end,
        { cons = { width = ulen(title) * 9 + 28, h_policy = Geyser.Fixed }, square = true })
    end
    trash(rec.filler)
    rec.filler = label(part(rec, "filler"), rec.obj, "", { fill = role("panel") })
  end,
  release = function(rec)
    closeMenu(rec)
    rec.titles = nil
    rec.filler = nil
  end,
}

widgets.statusbar = {
  make = function(rec, cons, parent) return Geyser.HBox:new(cons, parent) end,
  draw = function(rec)
    for _, s in ipairs(rec.segments or {}) do trash(s) end
    rec.segments = {}
    local segments = prop(rec, "segments")
    for i, s in ipairs(type(segments) == "table" and segments or {}) do
      local seg = label(part(rec, "seg"), rec.obj, type(s) == "table" and (s.text or "") or s, { fill = role("s") })
      local id = type(s) == "table" and s.id or i
      seg:setClickCallback(function() dispatch(rec, "click", id) end)
      rec.segments[i] = seg
    end
  end,
  release = function(rec) rec.segments = nil end,
}

-- ---------------------------------------------------------------------------------------------
-- The canvas: pictures at places, and areas that can be clicked (docs/mudart.md, "The canvas"). Compiled
-- art, cairn.svg and cairn.mud3d are drawn with it. Each layer is a label whose background is an SVG file or a PNG.
-- A layer marked `reuse` keeps its file while others show the same picture, and for a while after, so that Qt can
-- show it again from its memory; a `hidden` layer is made ready and not seen.

local artDir, artSeq = nil, 0

-- Mudlet takes a picture from a file only, so SVG text is written to one.
local function artFile(svg)
  if not artDir then
    artDir = getMudletHomeDir() .. "/cairn-art"
    local fs = rawget(_G, "lfs") or require("lfs")
    fs.mkdir(artDir)
    -- what an earlier run of the client left under this copy's number
    if fs.dir then
      local mine = "^" .. copyNumber .. "%-%d+%.svg$"
      for name in fs.dir(artDir) do
        if name:find(mine) then os.remove(artDir .. "/" .. name) end
      end
    end
  end
  artSeq = artSeq + 1
  local path = artDir .. "/" .. copyNumber .. "-" .. artSeq .. ".svg"
  local f = io.open(path, "wb")
  if not f then return nil end
  f:write(svg)
  f:close()
  return path
end

-- Files shared by `reuse` layers, by picture and size. Those no layer shows are kept up to a bound, the longest
-- unused removed first.
local KEEP_FILES, KEEP_BYTES = 400, 48 * 1048576
local HIDDEN_BYTES = 160 * 1048576 -- of pictures one canvas keeps ready out of sight
local shared, spare, spareCount, spareBytes, spareStamp = {}, {}, 0, 0, 0

local function release(entry)
  entry.refs = entry.refs - 1
  if entry.refs > 0 then return end
  spareStamp = spareStamp + 1
  spare[entry] = spareStamp
  spareCount, spareBytes = spareCount + 1, spareBytes + #entry.svg
  while spareCount > KEEP_FILES or spareBytes > KEEP_BYTES do
    local oldest = nil
    for e, at in pairs(spare) do
      if not oldest or at < spare[oldest] then oldest = e end
    end
    spare[oldest] = nil
    spareCount, spareBytes = spareCount - 1, spareBytes - #oldest.svg
    shared[oldest.svg][oldest.size] = nil
    if not next(shared[oldest.svg]) then shared[oldest.svg] = nil end
    os.remove(oldest.path)
  end
end

local function acquire(svg, size, write)
  local sizes = shared[svg]
  local entry = sizes and sizes[size]
  if entry then
    if spare[entry] then
      spare[entry] = nil
      spareCount, spareBytes = spareCount - 1, spareBytes - #svg
    end
  else
    local path = write()
    if not path then return nil end
    entry = { svg = svg, size = size, path = path, refs = 0 }
    sizes = sizes or {}
    sizes[size], shared[svg] = entry, sizes
  end
  entry.refs = entry.refs + 1
  return entry
end

local function dropFile(item)
  if item.file then os.remove(item.file) end
  if item.shared then release(item.shared) end
  item.file, item.shared = nil, nil
end

-- Geyser reads a negative number as a distance from the far edge, so places are given from the near one.
local function at(n) return string.format("0%%%+dpx", n) end

local function raiseAll(o)
  if not o then return end
  raiseWindow(o.name)
  for _, name in ipairs(o.windows or {}) do raiseAll(o.windowList[name]) end
end

-- Paint order, bottom to top: the layers, the click areas, then the widgets placed on the drawing.
local function restack(rec)
  local c = rec.canvas
  for _, key in ipairs(c.order) do
    if c.layers[key] then raiseWindow(c.layers[key].obj.name) end
  end
  for _, h in ipairs(c.hits) do raiseWindow(h.obj.name) end
  for _, s in ipairs(c.sorted or c.slots) do raiseAll(s.box) end
  for _, name in ipairs(rec.tree.banner or {}) do raiseWindow(name) end
end

-- A canvas standing on another raised itself above everything: those nearer than it go back over it.
local function restackAbove(rec)
  local node = rec
  while node.parent do
    local c = node.parent.widget == "canvas" and node.parent.canvas
    if c then
      local mine = nil
      for _, s in ipairs(c.sorted or c.slots) do
        -- only what overlaps it: raising makes the client paint again
        if mine then
          if not (mine.rect and s.rect) or (s.rect[1] < mine.rect[1] + mine.rect[3] and mine.rect[1] < s.rect[1] + s.rect[3]
            and s.rect[2] < mine.rect[2] + mine.rect[4] and mine.rect[2] < s.rect[2] + s.rect[4]) then
            raiseAll(s.box)
          end
        end
        if s.child == node then mine = s end
      end
    end
    node = node.parent
  end
  for _, name in ipairs(rec.tree.banner or {}) do raiseWindow(name) end
end

-- Nearer anchored children (a fifth number of their box) over farther ones; else the order they came in.
local function sortSlots(rec, boxes)
  local c = rec.canvas
  local index = {}
  for i, child in ipairs(rec.children) do index[child] = i end
  local function depth(s)
    local b = s.anchor and type(boxes) == "table" and boxes[s.anchor]
    return type(b) == "table" and tonumber(b[5]) or 0
  end
  local sorted, z = {}, {}
  for i, s in ipairs(c.slots) do
    sorted[i], z[s] = s, depth(s)
  end
  table.sort(sorted, function(a, b)
    -- the children without an anchor stay on top
    if (a.anchor == nil) ~= (b.anchor == nil) then return b.anchor == nil end
    if z[a] ~= z[b] then return z[a] < z[b] end
    return (index[a.child] or 0) < (index[b.child] or 0)
  end)
  local text = {}
  for i, s in ipairs(sorted) do text[i] = s.name end
  text = table.concat(text, "\1")
  c.sorted = sorted
  if text == c.slotText then return false end
  c.slotText = text
  return true
end

local function four(v)
  return type(v) == "table" and tonumber(v[1]) and tonumber(v[2]) and tonumber(v[3]) and tonumber(v[4])
end

-- Qt's SVG renderer takes one installed font name: not a list, and not "monospace" or "serif". So a list is
-- settled here: the first name the computer has, else what stands for the generic one.
local GENERIC = { monospace = { "Menlo", "Consolas", "DejaVu Sans Mono", "Courier New" },
  serif = { "Times New Roman", "DejaVu Serif", "Georgia" } }
local installed = nil

local function fonts(svg)
  if not svg:find("font-family", 1, true) then return svg end
  if not installed then
    installed = getAvailableFonts and getAvailableFonts() or {}
  end
  return (svg:gsub('font%-family="([^"]*)"', function(list)
    for name in list:gmatch("[^,]+") do
      name = name:gsub("^%s+", ""):gsub("%s+$", ""):gsub("^&#39;", ""):gsub("&#39;$", ""):gsub("^'", ""):gsub("'$", "")
      if installed[name] then return 'font-family="' .. name .. '"' end
      for _, stand in ipairs(GENERIC[name] or {}) do
        if installed[stand] then return 'font-family="' .. stand .. '"' end
      end
    end
    return 'font-family="' .. list .. '"'
  end))
end

-- Qt draws an SVG at the size it states and stretches that, so it is told the size it is shown at (twice
-- over, for a dense screen).
local function sized(svg, w, h)
  local first, last = svg:find("<svg[^>]*>")
  if not first then return svg end
  local tag = svg:sub(first, last):gsub("%swidth%s*=%s*\"[^\"]*\"", ""):gsub("%sheight%s*=%s*\"[^\"]*\"", "")
    :gsub("%swidth%s*=%s*'[^']*'", ""):gsub("%sheight%s*=%s*'[^']*'", "")
  tag = tag:gsub("^<svg", '<svg width="' .. min(w * 2, 4096) .. '" height="' .. min(h * 2, 4096) .. '"', 1)
  return svg:sub(1, first - 1) .. tag .. svg:sub(last + 1)
end

-- Gives a layer's label its picture file. A `reuse` layer keeps one made for a size within an eighth of this one,
-- which Qt then stretches.
local function picture(item, l, w, h)
  local svg = type(l.svg) == "string" and l.svg or nil
  local png = not svg and type(l.png) == "string" and l.png or nil
  if item.made and item.svg == svg and item.png == png then
    if not svg or (item.pw == w and item.ph == h)
      or (l.reuse and math.abs(w - item.pw) * 8 <= item.pw and math.abs(h - item.ph) * 8 <= item.ph) then
      return nil
    end
  end
  local old = { file = item.file, shared = item.shared }
  item.made, item.svg, item.png, item.pw, item.ph = true, svg, png, w, h
  item.file, item.shared, item.path = nil, nil, nil
  if svg then
    if P and not P.svg(svg) then
      degraded("feature", "SVG that refers outside itself", "denied")
    elseif l.reuse then
      item.shared = acquire(svg, w .. "x" .. h, function() return artFile(sized(fonts(svg), w, h)) end)
      item.path = item.shared and item.shared.path
    else
      item.file = artFile(sized(fonts(svg), w, h))
      item.path = item.file
    end
    if not item.path and not (P and not P.svg(svg)) then degraded("feature", "art (its picture files cannot be written)") end
  elseif png then
    item.path = imagePath(png)
  end
  return old
end

local function geometry(rec)
  local view = prop(rec, "viewBox")
  if not four(view) or view[3] <= 0 or view[4] <= 0 then return nil end
  local width, height = rec.obj.get_width(), rec.obj.get_height()
  local scale = min(width / view[3], height / view[4])
  local left, top = (width - view[3] * scale) / 2, (height - view[4] * scale) / 2
  return function(x, y, w, h)
    return floor(left + (x - view[1]) * scale + 0.5), floor(top + (y - view[2]) * scale + 0.5),
      max(1, floor(w * scale + 0.5)), max(1, floor(h * scale + 0.5))
  end, scale, width, height
end

-- What of a canvas may be seen: its own rectangle, within those of the canvases it stands on. Geyser does not clip
-- what a container holds, so a picture is cut here.
local function clipOf(rec, width, height)
  local x0, y0, x1, y1 = 0, 0, width, height
  local p = rec.parent
  if not p then return x0, y0, x1, y1 end
  local ox, oy = rec.obj.get_x(), rec.obj.get_y()
  while p do
    if p.widget == "canvas" and p.obj then
      local px, py = p.obj.get_x() - ox, p.obj.get_y() - oy
      x0, y0 = max(x0, px), max(y0, py)
      x1, y1 = min(x1, px + p.obj.get_width()), min(y1, py + p.obj.get_height())
    end
    p = p.parent
  end
  return x0, y0, x1, y1
end

local function seen(item, on)
  if on and item.off then
    item.off = false
    item.obj:show()
  elseif not on and not item.off then
    item.off = true
    item.obj:hide()
  end
end

local function move(item, x, y, w, h)
  local where = x .. " " .. y .. " " .. w .. " " .. h
  if item.where == where then return end
  item.where = where
  item.obj:move(at(x), at(y))
  item.obj:resize(w, h)
end

-- One layer at (x, y, w, h) of its canvas, cut to the window (x0, y0)-(x1, y1). A cut picture is drawn whole and
-- shifted by negative margins, which Qt clips to the label: no new file.
local function paintLayer(item, l, x, y, w, h, x0, y0, x1, y1, room)
  local left, top, right, bottom = max(x, x0), max(y, y0), min(x + w, x1), min(y + h, y1)
  local inside = right > left and bottom > top
  if l.hidden then
    seen(item, false)
    -- made ready once; a change of size waits until it is looked at
    if item.made and item.svg == l.svg and item.png == l.png then return end
    -- only as many as fit the memory allowed: the others are made when they are looked at
    if not item.made and room.left < w * h * 16 then return end
    if not item.made then room.left = room.left - w * h * 16 end
  elseif not inside then
    seen(item, false)
    return
  end
  if not inside then left, top, right, bottom = x, y, x + w, y + h end
  move(item, left, top, right - left, bottom - top)
  local old = picture(item, l, w, h)
  local style = "background-color: transparent;"
  if item.path then
    style = 'border-image: url("' .. item.path:gsub("\\", "/"):gsub('"', "") .. '");'
    if x < left then style = style .. " margin-left: " .. (x - left) .. "px;" end
    if y < top then style = style .. " margin-top: " .. (y - top) .. "px;" end
    if x + w > right then style = style .. " margin-right: " .. (right - x - w) .. "px;" end
    if y + h > bottom then style = style .. " margin-bottom: " .. (bottom - y - h) .. "px;" end
  end
  if style ~= item.style then
    item.style = style
    item.obj:setStyleSheet(style)
  end
  if old then dropFile(old) end
  if not l.hidden then seen(item, true) end
end

local paintCanvas

local function repaintWithin(rec)
  if rec.canvas then paintCanvas(rec) end
  for _, c in ipairs(rec.children) do repaintWithin(c) end
end

paintCanvas = function(rec)
  local c = rec.canvas
  if not rec.obj or not c then return end
  local place, scale, width, height = geometry(rec)
  if not place then return end
  local x0, y0, x1, y1 = clipOf(rec, width, height)
  local changed = false

  local layers = prop(rec, "layers")
  local present, order = {}, {}
  -- Qt holds each picture made, hidden or not, as two pixels to the point and four bytes to the pixel.
  local room = { left = HIDDEN_BYTES }
  for _, item in pairs(c.layers) do
    if item.made and item.off then room.left = room.left - item.pw * item.ph * 16 end
  end
  for i, l in ipairs(type(layers) == "table" and layers or {}) do
    if i > 400 then
      degraded("feature", "more than 400 art layers", "limit")
      break
    end
    if type(l) == "table" and tonumber(l.x) and tonumber(l.y) and tonumber(l.w) and tonumber(l.h) then
      local key = tostring(l.key or i)
      local item = c.layers[key]
      if not item then
        item = { obj = Geyser.Label:new({ name = part(rec, "layer"), x = 0, y = 0, width = 1, height = 1 }, rec.obj) }
        item.obj:setStyleSheet("background-color: transparent;")
        c.layers[key] = item
        changed = true
      end
      local x, y, w, h = place(l.x, l.y, l.w, l.h)
      paintLayer(item, l, x, y, w, h, x0, y0, x1, y1, room)
      present[key] = true
      order[#order + 1] = key
    end
  end
  for key, item in pairs(c.layers) do
    if not present[key] then
      dropFile(item)
      trash(item.obj)
      c.layers[key] = nil
    end
  end
  local newOrder = table.concat(order, "\1")
  if newOrder ~= c.orderText then changed = true end
  c.order, c.orderText = order, newOrder

  local hits = prop(rec, "hits")
  hits = type(hits) == "table" and hits or {}
  local count = 0
  for i, h in ipairs(hits) do
    if i > 400 then break end
    if type(h) == "table" and tonumber(h.x) and tonumber(h.y) and tonumber(h.w) and tonumber(h.h) then
      count = count + 1
      local item = c.hits[count]
      if not item then
        item = { obj = Geyser.Label:new({ name = part(rec, "hit"), x = 0, y = 0, width = 1, height = 1 }, rec.obj) }
        item.obj:setStyleSheet("background-color: transparent;")
        item.obj:setClickCallback(function(e)
          local data = item.data
          local px = type(e) == "table" and tonumber(e.x) or 0
          local py = type(e) == "table" and tonumber(e.y) or 0
          dispatch(rec, "hit", { ref = data.ref, key = data.key, value = data.value, ["repeat"] = data.rows,
            x = data.x + px / item.scale, y = data.y + py / item.scale })
        end)
        c.hits[count] = item
        changed = true
      end
      item.data, item.scale = h, scale
      move(item, place(h.x, h.y, h.w, h.h))
      if h.name then setLabelToolTip(item.obj.name, tipText(h.name)) end
    end
  end
  for i = #c.hits, count + 1, -1 do
    trash(c.hits[i].obj)
    c.hits[i] = nil
  end

  local boxes = prop(rec, "boxes")
  -- A pan or a move shifts a box without changing what is over what, so only a new size, a new order or a new
  -- label raises anything.
  for _, s in ipairs(c.slots) do
    local b = s.anchor and type(boxes) == "table" and boxes[s.anchor]
    if four(b) then
      local x, y, w, h = place(b[1], b[2], b[3], b[4])
      local where = x .. " " .. y .. " " .. w .. " " .. h
      if s.where ~= where then
        s.where, s.rect = where, { x, y, w, h }
        s.box:move(at(x), at(y))
        s.box:resize(w, h)
        if s.box.organize then s.box:organize() end
      end
      -- Its pictures are cut against this canvas, so they are placed again whenever it or they moved.
      repaintWithin(s.child)
    end
  end
  if sortSlots(rec, boxes) then changed = true end
  if changed then
    restack(rec)
    restackAbove(rec)
  end
end

local function dropCanvas(rec)
  for _, item in pairs(rec.canvas.layers) do dropFile(item) end
  rec.canvas = nil
end

-- ---------------------------------------------------------------------------------------------
-- Containers. fillBox(rec) creates the children inside rec.obj.

local CONTAINERS = { stack = true, row = true, grid = true, split = true, tabs = true, frame = true, window = true, canvas = true }

local function direction(rec)
  if rec.widget == "row" then return "row" end
  local d = rec.layout.dir or rec.props.dir
  if d == "row" then return "row" end
  if rec.widget == "split" and d ~= "col" and d ~= "column" then return "row" end
  return "col"
end

local function boxOf(dir, cons, parent)
  if dir == "row" then return Geyser.HBox:new(cons, parent) end
  return Geyser.VBox:new(cons, parent)
end

-- A node may be hidden by its layout, or by a binding of "visible" (a layout's show-if).
local function isHidden(rec)
  if rec.layout.hidden then return true end
  local source = rec.binds and rec.binds.visible
  if not source then return false end
  local v = boundValue(rec, source)
  return v == nil or v == false or v == 0 or v == "" or v == "false" or v == "0"
end

local function visible(rec)
  local out = {}
  for _, c in ipairs(rec.children) do
    c.wasHidden = isHidden(c)
    if not c.wasHidden then out[#out + 1] = c end
  end
  return out
end

local function template(rec, text)
  return (tostring(text):gsub("{([%w_%.]+)}", function(n)
    local v = vars(rec, n:match("^[^%.]+"))
    if n:find("%.") then v = walk(v, n:match("%.(.*)$")) end
    return v ~= nil and expr.format(v) or ""
  end))
end

local function band(rec, name, parent, value)
  local text = value
  if type(value) == "table" then
    local parts = {}
    for i, v in ipairs(value) do parts[i] = show(v) end
    text = table.concat(parts, "   ")
  end
  return label(name, parent, template(rec, text), { cons = { height = LINE, v_policy = Geyser.Fixed }, fill = role("p"), color = role("bg") })
end

-- One anchored child of a canvas, put in its place before it is built, so its pictures are made once, at the size
-- they are shown.
local function addSlot(rec, child)
  local anchor = child.layout.anchor
  local name = part(rec, "anchor")
  local slot = { anchor = anchor, name = name, child = child,
    box = Geyser.VBox:new({ name = name, x = 0, y = 0, width = "100%", height = "100%" }, rec.obj) }
  rec.canvas.slots[#rec.canvas.slots + 1] = slot
  local boxes = prop(rec, "boxes")
  local b = type(boxes) == "table" and boxes[anchor]
  local place = geometry(rec)
  if place and four(b) then
    local x, y, w, h = place(b[1], b[2], b[3], b[4])
    slot.where, slot.rect = x .. " " .. y .. " " .. w .. " " .. h, { x, y, w, h }
    slot.box:move(at(x), at(y))
    slot.box:resize(w, h)
  end
  build(child, slot.box, "col")
  if slot.box.organize then slot.box:organize() end
end

-- Takes one anchored child off a canvas, leaving the rest as they are.
local function dropSlot(rec, child)
  local c = rec.canvas
  for i, s in ipairs(c and c.slots or {}) do
    if s.child == child and s.anchor then
      table.remove(c.slots, i)
      c.sorted, c.slotText = nil, nil
      destroy(child, true)
      trash(s.box)
      return true
    end
  end
  return false
end

local function fillBox(rec)
  local obj = rec.obj
  local kids = visible(rec)
  if rec.widget == "canvas" then
    if rec.canvas then dropCanvas(rec) end
    rec.canvas = { layers = {}, hits = {}, slots = {}, order = {} }
    local over = nil
    for _, child in ipairs(kids) do
      if child.layout.anchor then
        addSlot(rec, child)
      else
        if not over then
          local name = part(rec, "anchor")
          over = Geyser.VBox:new({ name = name, x = 0, y = 0, width = "100%", height = "100%" }, obj)
          rec.canvas.slots[#rec.canvas.slots + 1] = { box = over, name = name }
        end
        build(child, over, "col")
      end
    end
    paintCanvas(rec)
  elseif rec.widget == "grid" then
    local cols = max(1, tonumber(rec.layout.cols or rec.props.cols) or 2)
    rec.parts = {}
    local rowBox
    for i, c in ipairs(kids) do
      if (i - 1) % cols == 0 then
        rowBox = Geyser.HBox:new({ name = part(rec, "gridrow") }, obj)
        rec.parts[#rec.parts + 1] = rowBox
      end
      build(c, rowBox, "row")
    end
    -- Pad the last row, so its cells keep the column width.
    local rest = #kids % cols
    if rowBox and rest > 0 then
      for _ = rest + 1, cols do Geyser.Container:new({ name = part(rec, "gridpad") }, rowBox) end
    end
  elseif rec.widget == "tabs" then
    rec.active = max(1, min(rec.active or 1, #kids))
    local bar = Geyser.HBox:new({ name = part(rec, "tabbar"), height = LINE, v_policy = Geyser.Fixed }, obj)
    local titles = type(rec.props.titles) == "table" and rec.props.titles or {}
    rec.tabs = {}
    for i, c in ipairs(kids) do
      local title = titles[i] or c.props.title or c.props.label or ("Tab " .. i)
      rec.tabs[i] = button(part(rec, "tab"), bar, title, function()
        rec.active = i
        rebuild(rec)
        settle(rec.tree)
        dispatch(rec, "change", i)
        dispatch(rec, "select", i)
      end, { fill = i == rec.active and role("a") or role("s"), square = true })
    end
    if kids[rec.active] then build(kids[rec.active], obj, "col") end
  elseif rec.widget == "frame" then
    if rec.props.top ~= nil then rec.top = band(rec, part(rec, "top"), obj, rec.props.top) end
    local nav = rec.props.nav or rec.props.views
    if type(nav) == "table" and #nav > 0 then
      local bar = Geyser.HBox:new({ name = part(rec, "nav"), height = LINE, v_policy = Geyser.Fixed }, obj)
      rec.nav = {}
      for i, n in ipairs(nav) do
        local target = type(n) == "table" and (n.screen or n.view or n.id or n.name) or n
        local text = type(n) == "table" and (n.label or n.title or target) or n
        rec.nav[i] = button(part(rec, "navb"), bar, text, function() dispatch(rec, "select", target) end,
          { fill = target == rec.props.current and role("a") or role("s"), square = true })
      end
    end
    for _, c in ipairs(kids) do build(c, obj, "col") end
    if rec.props.bottom ~= nil then band(rec, part(rec, "bottom"), obj, rec.props.bottom) end
  else
    local dir = direction(rec)
    for _, c in ipairs(kids) do build(c, obj, dir) end
  end
end

-- Binding bookkeeping for gmcp: sources. Mudlet raises "gmcp.A" and "gmcp.A.B" when A.B arrives.
local refreshBindings

local function watchGmcp(path)
  local at = "gmcp"
  for part in path:gmatch("[^%.]+") do
    at = at .. "." .. part
    if not gmcpEvents[at] then
      gmcpEvents[at] = registerAnonymousEventHandler(at, function() refreshBindings() end) or true
    end
  end
end

local function watch(source)
  local path = tostring(source):match("^gmcp:(.+)$")
  if path and (not P or P.lines) then watchGmcp(path) end
end

local function draw(rec)
  if rec.widget == "canvas" then return paintCanvas(rec) end
  if not rec.obj or CONTAINERS[rec.widget] then return end
  local w = widgets[rec.widget]
  if w and w.draw then w.draw(rec) end
end

build = function(rec, parent, dir, cons)
  rec.name = nextName(rec.base .. "_v")
  if cons then cons.name = rec.name else cons = constraints(rec, dir) end
  if rec.widget == "canvas" then
    rec.obj = Geyser.Container:new(cons, parent)
    fillBox(rec)
  elseif CONTAINERS[rec.widget] then
    local boxDir = (rec.widget == "grid" or rec.widget == "tabs" or rec.widget == "frame" or rec.widget == "window") and "col" or direction(rec)
    rec.obj = boxOf(boxDir, cons, parent)
    fillBox(rec)
  else
    local w = widgets[rec.widget]
    if w then
      rec.obj = w.make(rec, cons, parent)
      rec.drawn = nil
      draw(rec)
    else
      degraded("widget", tostring(rec.widget), "unsupported_widget")
      cons.fillBg = 1
      rec.obj = label(cons.name, parent, "[widget " .. tostring(rec.widget) .. " is not supported]", { cons = cons })
    end
  end
end

-- Removes the Geyser objects of a node and its children, keeping what the player typed.
destroy = function(rec, keepObject)
  for _, c in ipairs(rec.children) do destroy(c, true) end
  if rec.obj then
    local w = widgets[rec.widget]
    if w and w.keep then pcall(w.keep, rec) end
    if w and w.release then w.release(rec) end
    if rec.canvas then dropCanvas(rec) end
    if not keepObject then trash(rec.obj) end
    rec.obj = nil
  end
end

-- Deletes everything inside a container and builds its children again.
rebuild = function(rec)
  if not rec.obj then
    if rec.parent then rebuild(rec.parent) end
    return
  end
  for _, c in ipairs(rec.children) do destroy(c, true) end
  local names = {}
  for _, n in ipairs(rec.obj.windows or {}) do names[#names + 1] = n end
  for _, n in ipairs(names) do trash(rec.obj.windowList[n]) end
  fillBox(rec)
  if rec.obj.organize then rec.obj:organize() end
end

-- ---------------------------------------------------------------------------------------------
-- Records.

local function addRecord(tree, spec, parent, index)
  if P then
    local n = 0
    for _ in pairs(tree.nodes) do n = n + 1 end
    if n >= 600 then error("a package window holds at most 600 widgets", 0) end
  end
  local rec = {
    id = spec.id, widget = spec.widget, base = safeName(tree.id) .. "_" .. safeName(spec.id), name = safeName(tree.id) .. "_" .. safeName(spec.id),
    props = {}, layout = {}, children = {}, on = spec.on, binds = {}, parent = parent, tree = tree,
  }
  for k, v in pairs(spec.props or {}) do rec.props[k] = v end
  for k, v in pairs(spec.layout or {}) do rec.layout[k] = v end
  for k, v in pairs(spec.bind or {}) do
    if v ~= "" then
      rec.binds[k] = tostring(v)
      watch(v)
    end
  end
  for _, source in pairs(type(rec.props.scope) == "table" and rec.props.scope or {}) do watch(source) end
  tree.nodes[rec.id] = rec
  if parent then
    if index and index >= 0 and index < #parent.children then
      table.insert(parent.children, index + 1, rec)
    else
      table.insert(parent.children, rec)
    end
  end
  for _, c in ipairs(spec.children or {}) do addRecord(tree, c, rec) end
  return rec
end

local stopAnimationsOf

local function forget(tree, rec)
  stopAnimationsOf(rec)
  for _, c in ipairs(rec.children) do forget(tree, c) end
  tree.nodes[rec.id] = nil
end

local function detach(rec)
  local p = rec.parent
  if not p then return end
  for i, c in ipairs(p.children) do
    if c == rec then
      table.remove(p.children, i)
      break
    end
  end
end

refreshBindings = function()
  for _, tree in pairs(trees) do
    local moved = {}
    for _, rec in pairs(tree.nodes) do
      if rec.binds.visible and rec.parent and rec.wasHidden ~= isHidden(rec) then moved[rec.parent] = true end
    end
    for rec in pairs(moved) do
      if tree.nodes[rec.id] == rec then rebuild(rec) end
    end
    if next(moved) then settle(tree) end
    for _, rec in pairs(tree.nodes) do
      if next(rec.binds) and rec.obj then
        if CONTAINERS[rec.widget] and rec.widget ~= "canvas" then rebuild(rec) else draw(rec) end
      end
    end
  end
end

-- Lists and trees size their rows once their box has its final size.
settle = function(tree)
  for _, rec in pairs(tree.nodes) do
    if rec.canvas then paintCanvas(rec) end
  end
  for _, rec in pairs(tree.nodes) do
    if rec.entries and rec.obj then sizeRows(rec) end
    -- The mapper places its own controls for the size it is given, so give it the final one.
    if rec.mapper and rec.obj then rec.mapper:reposition() end
  end
  -- Whatever the contents did, the line saying whose window it is stays on top.
  for _, name in ipairs(tree.banner or {}) do raiseWindow(name) end
end

-- The main console: cairn can append lines to it, not put widgets in it.
local mainShown = 0
local function patchMain(patches)
  for _, p in ipairs(patches) do
    if p.op == "set_prop" and p.prop == "lines" and type(p.value) == "table" then
      for i = mainShown + 1, #p.value do
        if P then P.log("info", show(p.value[i])) else echo(show(p.value[i]) .. "\n") end
      end
      mainShown = #p.value
    else
      degraded("feature", "widgets in the main window")
    end
  end
end

local function patch(treeId, patches)
  if treeId == "cairn_main" then return patchMain(patches) end
  local tree = trees[treeId]
  if not tree then return end
  local dirty, order = {}, {}
  local redraw, redrawOrder = {}, {}
  local function structural(rec)
    if rec and not dirty[rec] then
      dirty[rec] = true
      order[#order + 1] = rec
    end
  end
  local function touched(rec)
    if not redraw[rec] then
      redraw[rec] = true
      redrawOrder[#redrawOrder + 1] = rec
    end
  end
  local arrived = {}
  for _, p in ipairs(patches) do
    local rec = tree.nodes[p.node]
    if p.op == "insert" then
      if rec then
        local child = addRecord(tree, p.sub, rec, p.index)
        if rec.widget == "canvas" and rec.canvas and rec.obj and child.layout.anchor and not child.layout.hidden
          and not child.binds.visible then
          arrived[#arrived + 1] = child
        else
          structural(rec)
        end
      end
    elseif rec and p.op == "remove" then
      local parent = rec.parent
      local alone = parent and parent.widget == "canvas" and dropSlot(parent, rec)
      if not alone then destroy(rec) end
      forget(tree, rec)
      detach(rec)
      if alone then touched(parent) else structural(parent) end
    elseif rec and p.op == "replace" then
      local parent, index = rec.parent, nil
      if parent then
        for i, c in ipairs(parent.children) do
          if c == rec then index = i - 1 end
        end
        destroy(rec)
        forget(tree, rec)
        detach(rec)
        addRecord(tree, p.sub, parent, index)
        structural(parent)
      end
    elseif rec and p.op == "set_prop" then
      rec.props[p.prop] = p.value
      if p.prop == "value" then rec.drawn = nil end
      if p.prop == "scope" and type(p.value) == "table" then
        for _, source in pairs(p.value) do watch(source) end
      end
      if rec.widget == "canvas" then touched(rec)
      elseif CONTAINERS[rec.widget] then structural(rec) else touched(rec) end
    elseif rec and p.op == "set_layout" then
      local was = rec.layout.hidden and true or false
      rec.layout = {}
      for k, v in pairs(p.layout or {}) do rec.layout[k] = v end
      structural(rec.parent or rec)
      if was ~= (rec.layout.hidden and true or false) then dispatch(rec, rec.layout.hidden and "hide" or "show") end
    elseif rec and p.op == "bind" then
      local source = p.value ~= nil and tostring(p.value) or ""
      if source == "" then
        rec.binds[p.prop] = nil
      else
        rec.binds[p.prop] = source
        watch(source)
      end
      rec.drawn = nil
      if p.prop == "visible" then structural(rec.parent or rec)
      elseif CONTAINERS[rec.widget] then structural(rec) else touched(rec) end
    end
  end
  for _, rec in ipairs(order) do
    if tree.nodes[rec.id] == rec then rebuild(rec) end
  end
  -- after every property is in, so a new child has its box; not those a rebuild has already built
  for _, child in ipairs(arrived) do
    local parent = child.parent
    if tree.nodes[child.id] == child and not child.obj and parent.canvas and not dirty[parent] then
      addSlot(parent, child)
      touched(parent)
    end
  end
  for _, rec in ipairs(redrawOrder) do
    if tree.nodes[rec.id] == rec then draw(rec) end
  end
  if #order > 0 then settle(tree) end
end

-- Builds a tree for a node spec inside a Geyser object.
local function newTree(id, spec, uw, screen, frame)
  local tree = { id = id, nodes = {}, uw = uw, screen = screen,
    banner = frame and frame.banner, offset = frame and frame.offset }
  trees[id] = tree
  tree.background = Geyser.Label:new({ name = nextName(safeName(id) .. "_background"), x = 0, y = 0, width = "100%", height = "100%", fillBg = 1 }, uw)
  tree.background:setStyleSheet(css({ "background-color", role("bg") }))
  local rootSpec = { id = spec and spec.id or "root", widget = "window", layout = spec and spec.layout, props = spec and spec.props, children = spec and spec.children }
  if spec and spec.widget == "frame" then rootSpec = { id = "__host_root", widget = "window", children = { spec } } end
  tree.root = addRecord(tree, rootSpec)
  tree.root.base = safeName(id) .. "_root"
  build(tree.root, uw, "col", fill({}))
  settle(tree)
  return tree
end

local function dropTree(id)
  local tree = trees[id]
  if not tree then return end
  if tree.root then
    destroy(tree.root, true)
    forget(tree, tree.root)
  end
  -- A user window is kept by name after it closes, so its contents go now.
  local names = {}
  for _, n in ipairs(tree.uw.windows or {}) do names[#names + 1] = n end
  for _, n in ipairs(names) do trash(tree.uw.windowList[n]) end
  trees[id] = nil
end

-- ---------------------------------------------------------------------------------------------
-- Windows.

local dockCodes = { left = "l", right = "r", top = "t", bottom = "b" }

local function closeWindow(id, quiet)
  local w = windows[id]
  if not w then return end
  dropTree(w.tree)
  w.uw:delete()
  windows[id] = nil
  for i, x in ipairs(windowOrder) do
    if x == id then
      table.remove(windowOrder, i)
      break
    end
  end
  -- cairn disposes a window when its host says it closed.
  if not quiet then emitWm({ kind = "window", detail = "close", window = id }) end
end

-- ---------------------------------------------------------------------------------------------
-- Windows of a contained package are bounded, carry a line across the top naming the package, and have
-- a button that closes them. The title bar's own button only hides a window in Mudlet and tells no one,
-- so a window found hidden that was not hidden from here is left alone: nothing brings it back.

local BAR = 22

local function pixels(v, total, cell, default)
  local s = v ~= nil and tostring(v) or ""
  local n = tonumber(s:match("^(%d+%.?%d*)"))
  if not n then return default end
  if s:find("%%$") then return floor(total * n / 100) end
  if s:find("c$") then return floor(n * cell) end
  return floor(n)
end

local function bounded(x, y, w, h)
  local mw, mh = getMainWindowSize()
  w = max(200, min(pixels(w, mw, 8, floor(mw * 0.4)), floor(mw * 0.8)))
  h = max(120, min(pixels(h, mh, 18, floor(mh * 0.5)), floor(mh * 0.8)))
  x = max(0, min(pixels(x, mw, 8, floor(mw * 0.15)), mw - w))
  y = max(0, min(pixels(y, mh, 18, floor(mh * 0.1)), mh - h))
  return x, y, w, h
end

-- Mudlet keeps a user window by its name. A package's names carry its own, so no two share one.
local function windowName(id)
  if not P then return safeName(id) end
  local h = 5381
  for i, c in ipairs({ (P.name .. "\0" .. id):byte(1, 400) }) do h = (h * 33 + c + i) % 4294967296 end
  return "cairnpkg_" .. safeName(P.name):sub(1, 40) .. "_" .. safeName(id):sub(1, 40) .. "_" .. string.format("%08x", h)
end

-- A user window, and the object its contents are built in.
local function userWindow(cons, close)
  if not P then
    local uw = Geyser.UserWindow:new(cons)
    return uw, uw
  end
  cons.x, cons.y, cons.width, cons.height = bounded(cons.x, cons.y, cons.width, cons.height)
  cons.restoreLayout = false
  local uw = Geyser.UserWindow:new(cons)
  local bar = label(nextName("bar"), uw, "package " .. P.name, { fill = "#6b5200", color = "#ffffff",
    cons = { x = 0, y = 0, width = "100%-28px", height = BAR } })
  local x = label(nextName("close"), uw, "X", { fill = "#8c2f2f", color = "#ffffff",
    cons = { x = "-28px", y = 0, width = 28, height = BAR } })
  x:setClickCallback(function()
    P.closed()
    close()
  end)
  local content = Geyser.Container:new({ name = nextName("content"), x = 0, y = BAR, width = "100%",
    height = "100%-" .. BAR .. "px" }, uw)
  return uw, content, { banner = { bar.name, x.name }, offset = BAR }
end

-- Whether a package's window may be shown or moved: not when the player has hidden it.
local function ours(w)
  if not P or w.minimised or w.away then return true end
  return windowVisible ~= nil and windowVisible(w.uw.name) ~= false
end

local plainSeq = 0

local function openWindow(spec, node)
  spec = spec or {}
  local id = (spec.id ~= nil and tostring(spec.id) ~= "") and tostring(spec.id) or nil
  if not id then
    if P then
      plainSeq = plainSeq + 1
      id = "window" .. plainSeq
    else
      id = nextName("cairn_window_")
    end
  end
  if windows[id] then closeWindow(id, true) end
  local size, at = spec.size or {}, spec.at or {}
  local docked = spec.surface == "dock"
  local uw, host, frame = userWindow({
    name = windowName(id), titleText = spec.title,
    x = length(at.x) or "15%", y = length(at.y) or "10%",
    width = length(size.w) or "60%", height = length(size.h) or "70%",
    docked = docked, dockPosition = docked and (dockCodes[spec.dock] or "r") or nil,
  }, function() closeWindow(id) end)
  uw:show()
  windowZ = windowZ + 1
  windows[id] = { id = id, title = spec.title or "", surface = spec.surface or "window", screen = currentScreen, z = windowZ, uw = uw, tree = id }
  windowOrder[#windowOrder + 1] = id
  -- Recorded first, so a failure half way through the contents leaves nothing behind.
  local ok, err = pcall(newTree, id, node, host, currentScreen, frame)
  if not ok then
    closeWindow(id, true)
    error(err, 0)
  end
  if spec.surface == "fullscreen" and not P then
    uw:move("0%", "0%")
    uw:resize("100%", "100%")
  elseif spec.surface == "tab" then
    degraded("feature", "tabbed windows")
  end
  if spec.resizable == false or spec.closable == false or spec.minimisable == false then
    degraded("feature", "fixed windows (resizable, closable, minimisable)")
  end
  return { id = id, tree = id }
end

local function floatAt(w, x, y, width, height)
  if not ours(w) then return end
  if P then
    if not width and getUserWindowSize then width, height = getUserWindowSize(w.uw.name) end
    x, y, width, height = bounded(x, y, width, height)
  end
  w.uw:setDockPosition("floating")
  w.uw:move(x, y)
  if width then w.uw:resize(width, height) end
  if w.uw.reposition then
    local tree = trees[w.tree]
    if tree and tree.root.obj then tree.root.obj:reposition() end
  end
end

local function windowOp(id, op, arg)
  local w = windows[id]
  if not w then return nil end
  if op == "close" then
    closeWindow(id)
    return nil
  elseif op ~= "title" and not ours(w) then
    return nil
  elseif op == "title" then
    w.title = arg
    w.uw:setTitle(tostring(arg))
  elseif op == "raise" then
    windowZ = windowZ + 1
    w.z = windowZ
    w.uw:show()
    w.uw:raise()
  elseif op == "minimise" then
    w.uw:hide()
    w.minimised = true
  elseif op == "restore" then
    w.uw:show()
    if w.maximised then floatAt(w, "15%", "10%", "60%", "70%") end
    w.minimised, w.maximised = false, false
  elseif op == "maximise" then
    w.uw:show()
    floatAt(w, "0%", "0%", "100%", "100%")
    w.maximised = true
  elseif op == "dock" then
    w.surface = "dock"
    w.uw:setDockPosition(dockCodes[arg] or "r")
  elseif op == "float" then
    w.surface = "float"
    if type(arg) == "table" then
      floatAt(w, length(arg.x) or "10%", length(arg.y) or "10%")
    else
      w.uw:setDockPosition("floating")
    end
  elseif op == "surface" then
    w.surface = arg
    if arg == "float" or arg == "overlay" or arg == "window" then
      w.uw:setDockPosition("floating")
      if arg == "overlay" then w.uw:raise() end
    elseif arg == "fullscreen" then
      floatAt(w, "0%", "0%", "100%", "100%")
    elseif arg == "dock" then
      w.uw:setDockPosition("r")
    elseif arg == "tab" then
      degraded("feature", "tabbed windows")
    end
  elseif op == "tab" then
    degraded("feature", "tabbed windows")
  elseif op == "spec" and type(arg) == "table" then
    if arg.variants then degraded("feature", "window variants per display") end
    if arg.title then windowOp(id, "title", arg.title) end
  end
  local tree = trees[w.tree]
  if tree and tree.root.obj then tree.root.obj:reposition() end
  return nil
end

-- ---------------------------------------------------------------------------------------------
-- Screens.

-- Shows or hides a window or frame for a screen change. `away` marks what was hidden from here.
local function onScreen(w, here)
  if P then
    if here and w.away then
      w.away = nil
      w.uw:show()
    elseif not here and not w.away and ours(w) then
      w.away = true
      w.uw:hide()
    end
  elseif here then
    w.uw:show()
  else
    w.uw:hide()
  end
end

local function showScreen(name)
  currentScreen = name
  screens[name] = true
  for _, w in pairs(windows) do onScreen(w, w.screen == name and not w.minimised) end
  for screen, f in pairs(frames) do onScreen(f, screen == name) end
  emitWm({ kind = "screen", detail = "show", screen = name })
end

local function setFrame(screen, node)
  local old = frames[screen]
  if old then
    dropTree(old.tree)
    old.uw:delete()
    frames[screen] = nil
  end
  if node == nil then return nil end
  screens[screen] = true
  local id = safeName(screen) .. "_frame"
  local uw, host, frame = userWindow({ name = windowName(id), titleText = P and ("package " .. P.name) or screen,
    docked = false, x = "0%", y = "0%", width = "100%", height = "35%" }, function() setFrame(screen, nil) end)
  uw:show()
  frames[screen] = { tree = id, uw = uw }
  local ok, err = pcall(newTree, id, node, host, screen, frame)
  if not ok then
    setFrame(screen, nil)
    error(err, 0)
  end
  if screen ~= currentScreen then onScreen(frames[screen], false) end
  return id
end

local function tile(screen, dir, ids)
  local n = #ids
  for i, id in ipairs(ids) do
    local w = windows[id]
    if w then
      w.screen = screen
      w.surface = "tile"
      local at, share = (i - 1) * 100 / n, 100 / n
      if dir == "row" then
        floatAt(w, string.format("%.2f%%", at), "0%", string.format("%.2f%%", share), "100%")
      else
        floatAt(w, "0%", string.format("%.2f%%", at), "100%", string.format("%.2f%%", share))
      end
      if screen ~= currentScreen then onScreen(w, false) end
    end
  end
  degraded("feature", "tiled windows the player can resize together")
end

local function redrawAll()
  for _, tree in pairs(trees) do
    if tree.background then tree.background:setStyleSheet(css({ "background-color", role("bg") })) end
    rebuild(tree.root)
    settle(tree)
  end
end

-- ---------------------------------------------------------------------------------------------
-- Animation. Mudlet has no animation engine: numeric props are stepped with timers, and the standard
-- effects flash the widget.

local animations = {}
local ticking = false
local tickTimer = nil

local function crowded()
  if not P then return false end
  local n = 0
  for _ in pairs(animations) do n = n + 1 end
  return n >= 32
end
local NUMERIC = { value = true, max = true, min = true, range = true }

local function finish(a, jump)
  if a.finished then return end
  a.finished = true
  animations[a.id] = nil
  local rec = a.rec
  if rec then
    if a.kind == "effect" then
      rec.fx = nil
    else
      for k, v in pairs(a.to) do
        if rec.anim then rec.anim[k] = nil end
        if jump then rec.props[k] = v end
      end
    end
    draw(rec)
  end
  for _, fn in ipairs(a.done) do pcall(fn) end
end

local function step(a, now)
  local elapsed = (now - a.start) * 1000
  local rec = a.rec
  if a.kind == "effect" then
    if a.ms > 0 and elapsed >= a.ms then return finish(a, true) end
    local on = (elapsed % a.period) < a.period / 2
    if on ~= (rec.fx or false) then
      rec.fx = on or nil
      draw(rec)
    end
    return
  end
  elapsed = elapsed - a.delay
  if elapsed < 0 then return end
  local ms = max(a.ms, 1)
  local run = floor(elapsed / ms)
  if a.loop >= 0 and run > a.loop then return finish(a, true) end
  local t = (elapsed % ms) / ms
  if a.yoyo and run % 2 == 1 then t = 1 - t end
  local k = a.ease(t)
  rec.anim = rec.anim or {}
  for name, to in pairs(a.to) do
    if a.from[name] then rec.anim[name] = a.from[name] + (to - a.from[name]) * k end
  end
  draw(rec)
end

local function tick()
  local now = getEpoch()
  local list = {}
  for _, a in pairs(animations) do list[#list + 1] = a end
  for _, a in ipairs(list) do
    if not a.paused and not a.finished then
      local ok, err = pcall(step, a, now)
      if not ok then
        log("error", "animation: " .. tostring(err))
        finish(a, true)
      end
    end
  end
  ticking = next(animations) ~= nil
  if ticking then tickTimer = tempTimer(0.04, tick) end
end

local function start(a)
  a.id = nextName("cairn_anim_")
  a.start = getEpoch()
  a.done = {}
  animations[a.id] = a
  if not ticking then
    ticking = true
    tickTimer = tempTimer(0.04, tick)
  end
  return a.id
end

local function recordById(id)
  for _, tree in pairs(trees) do
    if tree.nodes[id] then return tree.nodes[id] end
  end
  return nil
end

stopAnimationsOf = function(rec)
  local list = {}
  for _, a in pairs(animations) do
    if a.rec == rec then list[#list + 1] = a end
  end
  for _, a in ipairs(list) do
    a.rec = nil
    finish(a, false)
  end
end

local finished = {}

abi.anim = {
  available = true,
  tween = function(target, to, opts)
    local rec = recordById(target)
    if not rec or crowded() then return nil end
    local from, goal, other = {}, {}, false
    for k, v in pairs(to or {}) do
      if NUMERIC[k] and tonumber(v) then
        goal[k] = tonumber(v)
        from[k] = tonumber(prop(rec, k)) or 0
      else
        other = k
        rec.props[k] = v
      end
    end
    if other then
      degraded("feature", "animating " .. tostring(other) .. " (set at once)")
      draw(rec)
    end
    local id = start({ kind = "tween", rec = rec, from = from, to = goal, ms = opts.ms or 200, delay = opts.delay or 0,
      loop = opts.loop or 0, yoyo = opts.yoyo, ease = ease.easeFn(opts.ease) })
    return id
  end,
  effect = function(target, name, opts)
    local rec = recordById(target)
    if not rec or crowded() then return nil end
    if name ~= "blink" and name ~= "pulse" then degraded("feature", "effect " .. name .. " (drawn as a flash)") end
    return start({ kind = "effect", rec = rec, to = {}, ms = opts.ms or 0, period = max(opts.period or 1000, 100) })
  end,
  stop = function(id, opts)
    local a = animations[id]
    if a then finish(a, not opts or opts.finish ~= false) end
  end,
  pause = function(id)
    local a = animations[id]
    if a and not a.paused then a.paused = getEpoch() end
  end,
  resume = function(id)
    local a = animations[id]
    if a and a.paused then
      a.start = a.start + (getEpoch() - a.paused)
      a.paused = nil
    end
  end,
  done = function(id, fn)
    local a = animations[id]
    if a then a.done[#a.done + 1] = fn else fn() end
  end,
}

-- ---------------------------------------------------------------------------------------------
-- Workspaces: one large window with a menu bar, panes, a status line and a prompt row.

local KEYS = { enter = "Return", esc = "Escape", escape = "Escape", tab = "Tab", space = "Space", delete = "Delete", insert = "Insert", home = "Home", ["end"] = "End" }

local function bindKey(spec, fn)
  local modifier = 0
  local key
  for part in tostring(spec):gmatch("[^%+%-]+") do
    local p = part:lower()
    if p == "ctrl" or p == "control" then modifier = modifier + mudlet.keymodifier.Control
    elseif p == "alt" then modifier = modifier + mudlet.keymodifier.Alt
    elseif p == "shift" then modifier = modifier + mudlet.keymodifier.Shift
    else key = mudlet.key[KEYS[p] or (p:match("^f%d+$") and p:upper()) or (#p == 1 and p:upper())] end
  end
  if not key then
    degraded("feature", "key " .. tostring(spec))
    return nil
  end
  if modifier == 0 then return tempKey(key, fn) end
  return tempKey(modifier, key, fn)
end

local function paneSpec(pane, id)
  if pane.node then return pane.node end
  local children = {}
  for i, c in ipairs(pane.children or {}) do
    local spec = paneSpec(c, id .. "_" .. i)
    local size = pane.sizes and pane.sizes[i]
    local copy = {}
    for k, v in pairs(spec) do copy[k] = v end
    copy.layout = {}
    for k, v in pairs(spec.layout or {}) do copy.layout[k] = v end
    if pane.dir == "row" then copy.layout.w = size else copy.layout.h = size end
    children[i] = copy
  end
  return { id = (pane.id and pane.id ~= "") and pane.id or id, widget = "stack", layout = { dir = pane.dir }, props = {}, children = children }
end

local function workspaceOpen(spec, onEvent)
  local id = (spec.id and spec.id ~= "") and ("ws_" .. safeName(spec.id)) or nextName("cairn_ws_")
  if workspaces[id] then abi.workspace.call(id, "close") end
  local uw, host, frame = userWindow({ name = windowName(id), titleText = spec.title or "", docked = false,
    x = "2%", y = "2%", width = "96%", height = "94%" }, function() abi.workspace.call(id, "close") end)
  uw:show()
  local children = {}
  if spec.menus and #spec.menus > 0 then
    children[#children + 1] = { id = id .. "_menubar", widget = "menubar", props = { menus = spec.menus } }
  end
  children[#children + 1] = paneSpec(spec.panes or { children = {} }, id .. "_panes")
  children[#children + 1] = { id = id .. "_status", widget = "statusbar", props = { segments = spec.status or {} } }
  local ws = { id = id, uw = uw, onEvent = onEvent, keys = {}, disabled = {} }
  workspaces[id] = ws
  local ok, tree = pcall(newTree, id, { id = "__host_root", children = children }, host, currentScreen, frame)
  if not ok then
    dropTree(id)
    uw:delete()
    workspaces[id] = nil
    error(tree, 0)
  end
  ws.tree = tree
  local function command(cmd)
    if cmd and cmd ~= "" and not ws.disabled[cmd] then onEvent({ name = "workspace.command", value = cmd }) end
  end
  local menubar = tree.nodes[id .. "_menubar"]
  if menubar then
    menubar.onCommand = command
    menubar.disabled = ws.disabled
  end
  for key, cmd in pairs(spec.keymap or {}) do
    if P then
      -- A Mudlet key binding takes the key from the whole client.
      degraded("feature", "key bindings in a contained package", "denied")
      break
    end
    local h = bindKey(key, function() command(cmd) end)
    if h then ws.keys[#ws.keys + 1] = h end
  end
  ws.command = command
  return id
end

local function askRow(ws, text, parts)
  local root = ws.tree.root
  if ws.ask then trash(ws.ask.box) end
  local box = Geyser.HBox:new({ name = nextName(ws.id .. "_ask"), height = LINE, v_policy = Geyser.Fixed }, root.obj)
  local ask = { box = box }
  label(nextName(ws.id .. "_question"), box, text, { fill = role("a"), color = role("bg") })
  local function close(...)
    if ws.ask ~= ask then return end
    ws.ask = nil
    trash(box)
    root.obj:organize()
    settle(ws.tree)
    parts.answer(...)
  end
  if parts.input then
    ask.input = Geyser.CommandLine:new({ name = nextName(ws.id .. "_reply") }, box)
    if parts.input ~= "" then ask.input:print(parts.input) end
    ask.input:setAction(function(v) close(v, true) end)
    ask.ok = button(nextName(ws.id .. "_ok"), box, "OK", function() close(ask.input:getText(), true) end, { square = true })
    ask.cancel = button(nextName(ws.id .. "_cancel"), box, "Cancel", function() close("", false) end, { square = true })
  else
    ask.ok = button(nextName(ws.id .. "_yes"), box, "Yes", function() close(true) end, { square = true })
    ask.cancel = button(nextName(ws.id .. "_no"), box, "No", function() close(false) end, { square = true })
  end
  ws.ask = ask
  root.obj:organize()
  settle(ws.tree)
end

local function workspaceCall(id, op, a, b, c)
  local ws = workspaces[id]
  if not ws then return nil end
  if op == "title" then
    ws.uw:setTitle(tostring(a))
  elseif op == "status" then
    local rec = ws.tree.nodes[id .. "_status"]
    local segments, found = {}, false
    for i, s in ipairs(rec.props.segments or {}) do
      segments[i] = { id = s.id, text = s.text }
      if s.id == a then
        segments[i].text, found = b, true
      end
    end
    if not found then segments[#segments + 1] = { id = a, text = b } end
    rec.props.segments = segments
    draw(rec)
  elseif op == "enable" then
    ws.disabled[a] = (not b) or nil
  elseif op == "focus" then
    degraded("feature", "giving a pane the keyboard focus")
    ws.uw:raise()
  elseif op == "close" then
    for _, h in ipairs(ws.keys) do killKey(h) end
    dropTree(id)
    ws.uw:delete()
    workspaces[id] = nil
    ws.onEvent({ name = "workspace.close" })
  elseif op == "prompt" then
    askRow(ws, tostring(a), { input = tostring(b or ""), answer = function(v, ok) c(v, ok) end })
    return true
  elseif op == "confirm" then
    askRow(ws, tostring(a), { answer = function(yes) b(yes) end })
    return true
  end
  return true
end

-- ---------------------------------------------------------------------------------------------
-- The ABI.

local wmEventsOn = false
local handlerIds = {}

abi.wm = {
  op = windowOp,
  info = function()
    local list = {}
    for _, id in ipairs(windowOrder) do
      local w = windows[id]
      list[#list + 1] = { id = w.id, title = w.title, surface = w.surface, z = w.z, screen = w.screen }
    end
    local names = {}
    for name in pairs(screens) do names[#names + 1] = name end
    table.sort(names)
    local width, height = getMainWindowSize()
    return { windows = list, screens = names, current = currentScreen, console = { id = "main", tree = "cairn_main" },
      heads = { { name = "main", w = width, h = height } }, reducedMotion = false }
  end,
  window = openWindow,
  focus = function(id)
    -- Mudlet can raise a window; it has no call that moves the keyboard focus.
    degraded("feature", "moving the keyboard focus (the window is raised)")
    windowOp(id, "raise")
  end,
  frame = setFrame,
  tile = tile,
  show = function(name) if name ~= nil then showScreen(name) end end,
  screen = function(name) if name ~= nil then screens[name] = true end end,
  patch = patch,
  on = function(handler)
    wmHandlers[#wmHandlers + 1] = handler
    if wmEventsOn then return end
    wmEventsOn = true
    handlerIds[#handlerIds + 1] = registerAnonymousEventHandler("sysWindowResizeEvent", function(_, w, h)
      emitWm({ kind = "head", head = "main", detail = "resize", value = { w = w, h = h } })
    end)
    handlerIds[#handlerIds + 1] = registerAnonymousEventHandler("sysUserWindowResizeEvent", function(_, w, h, name)
      for _, win in pairs(windows) do
        if win.uw.name == name and trees[win.tree] then settle(trees[win.tree]) end
      end
      for _, tree in pairs(trees) do
        if tree.uw.name == name then settle(tree) end
      end
      for id, win in pairs(windows) do
        if win.uw.name == name then emitWm({ kind = "window", window = id, detail = "resize", value = { w = w, h = h } }) end
      end
    end)
  end,
  data = {
    get = dataGet,
    set = function(path, value)
      packageData[path] = value
      refreshBindings()
    end,
  },
  theme = {
    get = function(name)
      if name == nil then return { current = currentTheme, state = themeState } end
      return themes[name] or themes.plain
    end,
    set = function(name)
      if not themes[name] or name == currentTheme then return end
      currentTheme = name
      redrawAll()
      emitWm({ kind = "theme", detail = "set", theme = name })
    end,
    register = function(spec)
      local t = { name = spec.name, roles = spec.roles or {}, fonts = spec.fonts or {}, shapes = spec.shapes or {},
        sounds = spec.sounds or {}, states = spec.states or {} }
      themes[spec.name] = t
      if spec.fonts then degraded("feature", "theme fonts") end
      if spec.sounds then degraded("feature", "theme sounds") end
      return spec.name
    end,
    extend = function(base, name, over)
      local from = themes[base] or themes.plain
      local t = { name = name }
      for _, key in ipairs({ "roles", "fonts", "shapes", "sounds", "states" }) do
        local merged = {}
        for k, v in pairs(from[key] or {}) do merged[k] = v end
        for k, v in pairs((over or {})[key] or {}) do merged[k] = v end
        t[key] = merged
      end
      themes[name] = t
      return name
    end,
    state = function(s)
      if s == themeState then return end
      themeState = s
      redrawAll()
      emitWm({ kind = "theme", detail = "state", state = s })
    end,
  },
}

abi.workspace = { open = workspaceOpen, call = workspaceCall }

-- For tests and debugging: the host's record of a node, or of a window.
abi.inspect = {
  node = function(tree, id) return trees[tree] and trees[tree].nodes[id] end,
  window = function(id) return windows[id] end,
  workspace = function(id) return workspaces[id] end,
}

-- SVG art groups cannot be addressed in Mudlet; cairn.layout then uses its own fallbacks.
abi.art = { available = false }

abi.expr = { functions = expr.FUNCTIONS }

abi.gmcp = {
  supportReport = supportReport,
  -- Game data for a layout, and word of its arrival. A contained copy needs the lines permission.
  read = function(path)
    if P and not P.lines then return nil end
    return walk(rawget(_G, "gmcp"), path)
  end,
  watch = function(path, fn)
    if P and not P.lines then return nil end
    local id = registerAnonymousEventHandler("gmcp." .. tostring(path), function() fn() end)
    gmcpEvents[#gmcpEvents + 1] = id
    return id
  end,
  unwatch = function(id)
    for i, v in ipairs(gmcpEvents) do
      if v == id then
        table.remove(gmcpEvents, i)
        killAnonymousEventHandler(id)
        return
      end
    end
  end,
}

local function keys(t)
  local out = {}
  for k in pairs(t) do out[#out + 1] = k end
  return out
end

abi.clean = clean

-- How many windows, frames and workspaces are open.
abi.count = function() return #keys(windows) + #keys(frames) + #keys(workspaces) end

-- Takes down everything this copy made, telling no one.
abi.shutdown = function()
  wmHandlers = {}
  for _, a in pairs(animations) do a.done = {} end
  for _, id in ipairs(keys(workspaces)) do
    workspaces[id].onEvent = function() end
    pcall(workspaceCall, id, "close")
  end
  for _, id in ipairs(keys(windows)) do pcall(closeWindow, id, true) end
  for _, screen in ipairs(keys(frames)) do pcall(setFrame, screen, nil) end
  animations, ticking = {}, false
  if tickTimer then killTimer(tickTimer) end
  for _, id in pairs(gmcpEvents) do
    if id ~= true then killAnonymousEventHandler(id) end
  end
  for _, id in pairs(handlerIds) do killAnonymousEventHandler(id) end
  gmcpEvents, handlerIds, callbacks, packageData = {}, {}, {}, {}
end

-- Seconds of wall time, for work done in slices: os.clock here counts the processor time of every thread, the
-- painting included, so it ends a slice early.
if rawget(_G, "getEpoch") then abi.clock = getEpoch end

-- Pictures at places with click areas: how compiled art is shown (docs/mudart.md).
abi.canvas = true
-- A layer may be `hidden` (made ready, not seen) or `reuse` (its file shared and kept): see paintLayer.
abi.canvasHidden = true
-- Qt draws about SVG Tiny 1.2: compiled art gives its simpler forms.
abi.draws = "simple"

abi.catalogue = function()
  return {
    canvas = { "hit" },
    label = { "click" }, gauge = { "click" }, button = { "click", "toggle" }, input = { "submit" }, list = { "select" },
    tree = { "select", "toggle" }, table = { "select" }, radar = { "pick" }, image = { "click" }, editor = { "submit" },
    menubar = { "select" }, statusbar = { "click" }, frame = { "select" }, tabs = { "select" }, console = {},
  }
end

abi.callback = function(fn)
  local id = nextName("cairn_cb_")
  callbacks[id] = fn
  return id
end

abi.log = log

-- ---------------------------------------------------------------------------------------------
-- Host services (docs/services.md). Everything here is Mudlet's; the library above it is not.

-- maxBytes: Lua work blocks Mudlet, and a SHA-256 written in Lua takes about 5 s per MiB (5.1.2, Apple
-- silicon), so scripts are told to stop at 4 MiB.
local mudletVersion = tostring(getMudletVersion("string")):match("^%d+%.%d+%.%d+")
abi.platform = { name = "mudlet", version = mudletVersion, maxBytes = 4 * 1024 * 1024,
  -- What content is of use in Mudlet: not client extensions, skins or API references.
  accepts = { "world", "library", "doc/package-help" },
  -- Mudlet speaks GMCP, not GMCP+.
  capabilities = { ["lua:5.1"] = true, ["api:mudlet"] = mudletVersion } }

local lfs = rawget(_G, "lfs") or require("lfs")

abi.fs = {
  dataDir = function() return getMudletHomeDir() end,
  read = function(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
  end,
  write = function(path, data)
    local at = path:sub(1, 1) == "/" and "" or nil
    for part in (path:match("^(.*)/[^/]*$") or ""):gmatch("[^/]+") do
      at = at and (at .. "/" .. part) or part
      lfs.mkdir(at)
    end
    -- Written beside and moved over, so an interruption leaves the old file whole.
    local part = path .. ".cairn-new"
    local f = assert(io.open(part, "wb"))
    local ok, why = f:write(data)
    local closed, whyClosed = f:close()
    if not ok or closed == false then
      os.remove(part)
      error("cannot write " .. path .. ": " .. tostring(why or whyClosed), 0)
    end
    if not os.rename(part, path) then
      os.remove(path) -- Windows does not move over a file
      assert(os.rename(part, path))
    end
  end,
  remove = function(path)
    if lfs.attributes(path, "mode") == "directory" then lfs.rmdir(path) else os.remove(path) end
  end,
}

-- Mudlet's own package format, through Mudlet's installer. Mudlet names a package itself (from its
-- config.lua or file name), so the name is whatever appeared in its list.
local function packageSet()
  local out = {}
  for _, name in ipairs(getPackages()) do out[name] = true end
  return out
end

abi.native = {
  mpackage = {
    install = function(path)
      local before = packageSet()
      local _, why = installPackage(path)
      for name in pairs(packageSet()) do
        if not before[name] then return name end
      end
      error("Mudlet did not install it" .. (why and (": " .. tostring(why))
        or " (is a package of the same name already installed?)"), 0)
    end,
    has = function(name) return packageSet()[name] == true end,
    remove = function(name)
      if not packageSet()[name] then return end
      uninstallPackage(name)
      if packageSet()[name] then error("Mudlet did not remove the package " .. name, 0) end
    end,
  },
}

abi.timer = {
  after = function(ms, fn) return tempTimer(ms / 1000, fn) end,
  every = function(ms, fn) return tempTimer(ms / 1000, fn, true) end,
  cancel = function(id) killTimer(id) end,
}

-- True while cairn itself is sending, so its own commands are not reported as input.
local sending = false

local function gameSend(command)
  local before = sending
  sending = true
  local ok, err = pcall(send, command)
  sending = before
  if not ok then error(err, 0) end
end

abi.game = {
  events = { line = true, prompt = true, input = true, connect = true, disconnect = true },
  listen = function(event, fn)
    if event == "line" then
      return { trigger = tempRegexTrigger("^", function() fn(line) end) }
    elseif event == "prompt" then
      return { trigger = tempPromptTrigger(function() fn(line) end) }
    elseif event == "input" then
      -- Mudlet has no event for typing alone: this sees every command on its way to the game,
      -- including other scripts' send(), after aliases (docs/mudlet.md).
      return { handler = registerAnonymousEventHandler("sysDataSendRequest", function(_, command)
        if sending then return end
        local result = fn(command)
        if result == false then
          denyCurrentSend()
        elseif type(result) == "string" then
          -- Send first, then deny: older Mudlets keep one flag for every send in progress.
          gameSend(result)
          denyCurrentSend()
        end
      end) }
    end
    local name = event == "connect" and "sysConnectionEvent" or "sysDisconnectionEvent"
    return { handler = registerAnonymousEventHandler(name, function() fn() end) }
  end,
  unlisten = function(h)
    if h.trigger then killTrigger(h.trigger) end
    if h.handler then killAnonymousEventHandler(h.handler) end
  end,
  send = gameSend,
  feed = function(text) feedTriggers("\n" .. text .. "\n") end,
}

abi.command = {
  -- cairn has checked that the name is letters, digits, "-" and "_".
  add = function(name, fn)
    return tempAlias("^" .. name .. [[(?:\s+(.*))?$]], function() fn(matches[2] or "") end)
  end,
  remove = function(id) killAlias(id) end,
}

abi.overlay = {
  open = function(spec)
    local name = nextName("cairn_overlay_")
    createLabel(name, spec.x, spec.y, spec.w, spec.h, 1)
    setBackgroundColor(name, 20, 20, 60, 230)
    if spec.labelled then
      -- Bordered, and read from the top, so the line saying whose it is cannot be pushed out of view.
      setLabelStyleSheet(name, "background-color: rgba(20,20,60,230); border: 2px solid rgb(220,170,40);"
        .. " qproperty-alignment: 'AlignTop | AlignLeft';")
    end
    showWindow(name)
    return { name = name, align = spec.align }
  end,
  -- Escaped, so text cannot carry markup or links.
  text = function(h, s)
    local tag = h.align == "center" and "center" or "div"
    echo(h.name, "<" .. tag .. ">" .. escape(s) .. "</" .. tag .. ">")
  end,
  close = function(h)
    if deleteLabel then deleteLabel(h.name) else hideWindow(h.name) end
  end,
}

-- Mudlet raises sysDropEvent once per file; files of one drop arrive together, so they are gathered
-- briefly and delivered as one list.
abi.drop = {
  listen = function(fn)
    local waiting = {}
    return registerAnonymousEventHandler("sysDropEvent", function(_, path)
      waiting[#waiting + 1] = path
      if #waiting == 1 then
        tempTimer(0.2, function()
          local paths = waiting
          waiting = {}
          fn(paths)
        end)
      end
    end)
  end,
  unlisten = function(id) killAnonymousEventHandler(id) end,
}

-- The things full-access code may create with Mudlet's own functions: maker -> kill function.
local MAKERS = {
  tempTrigger = "killTrigger", tempRegexTrigger = "killTrigger", tempBeginOfLineTrigger = "killTrigger",
  tempExactMatchTrigger = "killTrigger", tempPromptTrigger = "killTrigger", tempLineTrigger = "killTrigger",
  tempAlias = "killAlias", tempKey = "killKey", tempTimer = "killTimer",
  registerAnonymousEventHandler = "killAnonymousEventHandler",
}

abi.code = {
  -- Mudlet has no sandbox of its own; cairn.scope's restricted environment is what contains.
  contain = true,
  load = function(source, chunkname, env)
    local chunk, err = loadstring(source, chunkname)
    if not chunk then return nil, err end
    setfenv(chunk, env)
    return chunk
  end,
  track = function(add, forget)
    local out = {}
    for maker, killer in pairs(MAKERS) do
      out[maker] = function(...)
        local make, kill = _G[maker], _G[killer]
        local id = make(...)
        add(killer, id, function() kill(id) end)
        return id
      end
      out[killer] = function(id)
        forget(killer, id)
        return _G[killer](id)
      end
    end
    return out
  end,
}

abi.install = function(api)
  if not P then _G.cairn_api = api end
end

return abi
end

local abi = make(nil)
-- A copy for one contained package (cairn.contained).
abi.realm = make
return abi
