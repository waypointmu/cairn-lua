-- SPDX-License-Identifier: GPL-3.0-or-later
-- A stand-in for the parts of Mudlet and Geyser the Mudlet host calls, so the host itself can be tested
-- headless. It draws nothing; it records what exists and what was asked for.
--   local M = dofile("tests/fakemudlet.lua")()     sets the globals, returns the record

return function()
  local M = { live = {}, sheets = {}, echoes = {}, tips = {}, sent = {}, aliases = {}, gmcpSent = {}, keys = {},
    timers = {}, handlers = {}, main = {}, hidden = {}, count = 0, fail = nil }
  local seq = 0
  local function id() seq = seq + 1 return seq end

  local methods = {}
  local function new(class, cons, parent)
    if M.fail == class then error("the client could not make a " .. class, 0) end
    local o = setmetatable({ class = class, name = cons.name or ("anon" .. id()), cons = cons, parent = parent,
      windows = {}, windowList = {} }, { __index = methods })
    o.get_x = function() return 0 end
    o.get_y = function() return o.cons.y == 22 and 22 or 0 end
    o.get_width = function() return 400 end
    o.get_height = function() return 300 end
    if parent then
      if not parent.windowList[o.name] then parent.windows[#parent.windows + 1] = o.name end
      parent.windowList[o.name] = o
    end
    M.live[o.name] = o
    M.count = M.count + 1
    return o
  end

  function methods:delete()
    local names = {}
    for _, n in ipairs(self.windows) do names[#names + 1] = n end
    for _, n in ipairs(names) do
      if self.windowList[n] then self.windowList[n]:delete() end
    end
    M.live[self.name] = nil
    local p = self.parent
    if p then
      p.windowList[self.name] = nil
      for i, n in ipairs(p.windows) do
        if n == self.name then table.remove(p.windows, i) break end
      end
    end
  end
  function methods:setStyleSheet(s) M.sheets[#M.sheets + 1] = s self.sheet = s end
  function methods:echo(s) M.echoes[#M.echoes + 1] = tostring(s) self.text = tostring(s) end
  function methods:clear() self.text = "" self.lines = {} end
  function methods:echoLink(s, fn) M.echoes[#M.echoes + 1] = tostring(s) self.links = self.links or {} self.links[#self.links + 1] = fn end
  function methods:setClickCallback(fn) self.click = fn end
  function methods:setClickFunction(fn) self.click = fn end
  function methods:setState() if self.class == "Button" then M.echoes[#M.echoes + 1] = tostring(self.msg) self.text = self.msg M.sheets[#M.sheets + 1] = self.style end end
  function methods:setValue(_, _, text) M.echoes[#M.echoes + 1] = tostring(text) self.text = text end
  function methods:setToolTip(s) M.tips[#M.tips + 1] = s end
  function methods:setAction(fn) self.action = fn end
  function methods:print(s) self.typed = s end
  function methods:getText() return self.typed or "" end
  function methods:setText(s) self.typed = s end
  function methods:setReadOnly() end
  function methods:setColor() end
  function methods:hide() M.hidden[self.name] = true end
  function methods:show() M.hidden[self.name] = nil end
  function methods:move(x, y) self.cons.x, self.cons.y = x, y end
  function methods:resize(w, h) self.cons.width, self.cons.height = w, h end
  function methods:setTitle(t) self.cons.titleText = t end
  function methods:setDockPosition(p) M.hidden[self.name] = nil self.dock = p end
  function methods:raise() end
  function methods:reposition() end
  function methods:organize() end

  local Geyser = { Fixed = "fixed", Color = { parse = function() return 0, 0, 0 end } }
  for _, class in ipairs({ "Label", "Button", "HBox", "VBox", "Container", "ScrollBox", "MiniConsole", "CommandLine",
    "TextEdit", "Mapper" }) do
    Geyser[class] = { new = function(_, cons, parent) return new(class, cons, parent) end }
  end
  Geyser.Gauge = { new = function(_, cons, parent)
    local g = new("Gauge", cons, parent)
    g.front, g.back = new("Label", { name = g.name .. "_front" }, g), new("Label", { name = g.name .. "_back" }, g)
    return g
  end }
  Geyser.UserWindow = { new = function(_, cons) M.hidden[cons.name] = nil return new("UserWindow", cons) end }

  local g = _G
  g.wpmu = nil
  g.Geyser = Geyser
  g.getMudletVersion = function() return "5.1.2" end
  M.home = "/mudlet/home"
  g.getMudletHomeDir = function() return M.home end
  g.getMainWindowSize = function() return 1200, 800 end
  g.getUserWindowSize = function(n) local o = M.live[n] return o.cons.width, o.cons.height end
  g.getEpoch = function() return os.clock() end
  g.getCommandSeparator = function() return ";;" end
  g.windowVisible = function(n) return M.live[n] ~= nil and not M.hidden[n] end
  g.windowType = function(n) return M.live[n] and M.live[n].class:lower() or nil end
  g.cecho = function(a, b) M.main[#M.main + 1] = tostring(b or a) end
  g.echo = function(a, b) if b then local o = M.live[a] if o then o.text = b end M.echoes[#M.echoes + 1] = b else M.main[#M.main + 1] = tostring(a) end end
  g.send = function(c) M.sent[#M.sent + 1] = c end
  g.expandAlias = function(c) M.aliases[#M.aliases + 1] = c end
  g.sendGMCP = function(c) M.gmcpSent[#M.gmcpSent + 1] = c end
  g.yajl = { to_string = function() return "{}" end }
  g.tempTimer = function(s, fn, again) local i = id() M.timers[i] = { s = s, fn = fn, again = again } return i end
  g.killTimer = function(i) M.timers[i] = nil end
  g.registerAnonymousEventHandler = function(n, fn) local i = id() M.handlers[i] = { name = n, fn = fn } return i end
  g.killAnonymousEventHandler = function(i) M.handlers[i] = nil end
  g.tempKey = function(...) M.keys[#M.keys + 1] = { ... } return id() end
  g.killKey = function() end
  g.tempAlias = function() return id() end
  g.killAlias = function() end
  g.tempRegexTrigger = function() return id() end
  g.tempPromptTrigger = function() return id() end
  g.killTrigger = function() end
  g.setLabelToolTip = function(_, s) M.tips[#M.tips + 1] = s end
  g.raiseWindow = function() end
  g.setFgColor = function() end
  g.setBgColor = function() end
  g.createLabel = function(n) new("Label", { name = n }) end
  g.setBackgroundColor = function() end
  g.setLabelStyleSheet = function() end
  g.showWindow = function() end
  g.hideWindow = function() end
  g.deleteLabel = function(n) if M.live[n] then M.live[n]:delete() end end
  g.getPackages = function() return {} end
  g.lfs = { mkdir = function() end, attributes = function() return nil end, rmdir = function() end }
  g.mudlet = { key = setmetatable({}, { __index = function() return 1 end }), keymodifier = { Control = 1, Alt = 2, Shift = 4 } }
  g.gmcp = {}

  function M.raise(event)
    local list = {}
    for _, h in pairs(M.handlers) do if h.name == event then list[#list + 1] = h.fn end end
    for _, fn in ipairs(list) do fn(event) end
  end

  function M.tick()
    local due = {}
    for i, t in pairs(M.timers) do due[i] = t end
    for i, t in pairs(due) do
      if not t.again then M.timers[i] = nil end
      t.fn()
    end
  end

  -- Objects whose shown text contains `text` (plain), live ones only.
  function M.find(text, class)
    local out = {}
    for _, o in pairs(M.live) do
      if o.text and tostring(o.text):find(text, 1, true) and (not class or o.class == class) then out[#out + 1] = o end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
  end

  function M.of(class)
    local out = {}
    for _, o in pairs(M.live) do if o.class == class then out[#out + 1] = o end end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
  end

  function M.size()
    local n = 0
    for _ in pairs(M.live) do n = n + 1 end
    return n
  end

  return M
end
