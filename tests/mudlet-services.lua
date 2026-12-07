-- SPDX-License-Identifier: GPL-3.0-or-later
-- The host services (docs/services.md) inside a real Mudlet; run by tests/mudlet.lua.
--   dofile(".../tests/mudlet-services.lua")(cairn, ok, done)
-- The client is offline: what a replaced or dropped command does on the wire is not observed.

return function(cairn, ok, done)
  local info = cairn.client.info()
  ok(info.name == "mudlet" and info.version:match("^%d+%.%d+%.%d+$") ~= nil, "client info: " .. tostring(info.version))
  ok(cairn.client.can("contain") and cairn.client.can("drop") and not cairn.client.can("nonsense"), "abilities")
  ok(cairn.client.accepts("world") and cairn.client.accepts("doc", "package-help") and not cairn.client.accepts("doc", "client-help")
    and not cairn.client.accepts("extension") and not cairn.client.accepts("skin"), "accepts")
  ok(cairn.client.runs("lua") and cairn.client.runs("mpackage") and not cairn.client.runs("js"), "code forms")
  ok(not pcall(cairn.native.install, "mpackage", cairn.fs.dataDir() .. "/no-such.mpackage"), "a missing mpackage is an error")
  local errors = {}
  local failing = cairn.scope({ name = "e", log = function() end, onError = function(what) errors[#errors + 1] = what end })
  failing:guard(function() error("x") end, "boom")()
  ok(errors[1] == "boom", "scope reports callback errors")
  failing:release()
  ok(cairn.client.capability("api:mudlet") == info.version and cairn.client.capability("sandbox") == true
    and cairn.client.capability("gmcp-plus") == nil, "capabilities")

  local path = cairn.fs.dataDir() .. "/cairn-services/a/b.txt"
  cairn.fs.write(path, "bytes\0here")
  ok(cairn.fs.read(path) == "bytes\0here", "write and read a file")
  cairn.fs.write(path, "again")
  ok(cairn.fs.read(path) == "again" and cairn.fs.read(path .. ".cairn-new") == nil, "write replaces a file whole")
  cairn.fs.remove(path)
  ok(cairn.fs.read(path) == nil, "remove a file")

  -- Contained code, including Mudlet's own additions to the standard libraries.
  local log = {}
  local scope = cairn.scope({ name = "t", allow = { lines = true, input = true, commands = true },
    log = function(_, t) log[#log + 1] = t end })
  local env = scope:env()
  local escaped = {}
  for _, name in ipairs({ "io", "os", "send", "tempTrigger", "loadstring", "getfenv", "debug", "package", "Geyser" }) do
    if env[name] ~= nil then escaped[#escaped + 1] = name end
  end
  for _, name in ipairs({ "save", "load", "pickle", "unpickle" }) do
    if env.table[name] ~= nil then escaped[#escaped + 1] = "table." .. name end
  end
  ok(table.save ~= nil, "Mudlet does add table.save")
  ok(#escaped == 0, "nothing reachable: " .. table.concat(escaped, " "))
  ok(not pcall(scope.send, scope, "x"), "send without permission")
  ok(not pcall(scope.load, scope, string.dump(function() end), "@x", env), "bytecode refused")
  ok(scope:load("return type(_G), type(table.insert)", "@x", env)() == "table", "source runs")

  local lines, ticks, commands = {}, 0, {}
  local line = scope:on("line", function(t) lines[#lines + 1] = t end)
  cairn.game.feed("a services line")
  ok(table.concat(lines, "|"):find("a services line", 1, true) ~= nil, "line event")

  local sent = {}
  local inputs = 0
  scope:on("input", function(c)
    inputs = inputs + 1
    if c == "swap" then return "swapped" end
    if c == "hush" then return false end
  end)
  local watcher = registerAnonymousEventHandler("sysDataSendRequest", function(_, c) sent[#sent + 1] = c end)
  expandAlias("swap", false)
  expandAlias("hush", false)
  ok(inputs == 2, "input sees commands on their way out: " .. inputs)
  ok(table.concat(sent, " "):find("swapped", 1, true) ~= nil, "a replacement is sent: " .. table.concat(sent, " "))
  inputs = 0
  cairn.game.send("by cairn")
  ok(inputs == 0, "cairn's own sends are not input")
  killAnonymousEventHandler(watcher)

  scope:command("svc-cmd", function(rest) commands[#commands + 1] = rest end)
  ok(not pcall(cairn.command.add, "svc-cmd", function() end), "a command name is taken once")
  expandAlias("svc-cmd one two", false)
  expandAlias("svc-cmd", false)
  ok(#commands == 2 and commands[1] == "one two" and commands[2] == "", "typed command: " .. table.concat(commands, ","))

  scope:every(100, function() ticks = ticks + 1 end)
  local labels = {}
  local realCreate = createLabel
  createLabel = function(name, ...)
    labels[#labels + 1] = name
    return realCreate(name, ...)
  end
  local panel = scope:overlay({ x = 5, y = 5, w = 100, h = 30, text = '<a href="send:x">no link</a>' })
  createLabel = realCreate
  ok(#labels == 1 and windowType(labels[1]) == "label", "overlay is a label")
  panel.text("two")

  -- A contained scope's panels are bounded and say whose they are; its cairn is a copy of its own.
  do
    local made, shown = {}, {}
    local create, say = createLabel, echo
    createLabel = function(name, x, y, w, h, ...)
      made[#made + 1] = { name = name, x = x, y = y, w = w, h = h }
      return create(name, x, y, w, h, ...)
    end
    echo = function(a, b)
      if b then shown[a] = b return say(a, b) end
      return say(a)
    end
    local guest = cairn.scope({ name = "guest" })
    local lib = guest:library("cairn")
    ok(lib.contained and lib.version == cairn.version and lib.wm ~= nil and lib.wm ~= cairn.wm and lib.native.install ~= cairn.native.install,
      "contained code gets a cairn of its own")
    ok(not pcall(lib.game.send, "x") and guest:library("nothing") == nil, "held to what the scope allows")
    lib.overlay({ x = -9, y = 5, w = 100000, h = 100000, text = "mine" })
    for _ = 1, 3 do lib.overlay({ x = 0, y = 0, w = 10, h = 10 }) end
    ok(not pcall(lib.overlay, { x = 0, y = 0, w = 10, h = 10 }), "four panels at most")
    createLabel, echo = create, say
    local first = made[1]
    ok(first.x == 0 and first.w == 480 and first.h == 240, "bounded: " .. first.w .. "x" .. first.h)
    local text = tostring(shown[first.name])
    ok(text:find("[panel of guest]<br>mine", 1, true) ~= nil, "named first: " .. text)
    ok(guest:release() == 5 and windowType(first.name) == nil, "released")
    ok(cairn.client.info().core ~= nil and next(cairn.client.info().core) == nil, "Mudlet declares no core library")
  end

  local dropped
  local drop = cairn.client.on("drop", function(paths) dropped = paths end)
  raiseEvent("sysDropEvent", "/tmp/one.txt", "txt", 1, 1, "main")
  raiseEvent("sysDropEvent", "/tmp/two.txt", "txt", 1, 1, "main")

  tempTimer(0.6, function()
    local good, err = pcall(function()
      ok(ticks >= 2, "timer repeats: " .. ticks)
      ok(dropped and #dropped == 2 and dropped[2] == "/tmp/two.txt", "files dropped together arrive together")
      cairn.client.off(drop)
      local removed = scope:release()
      ok(removed == 5, "release removes listeners, command, timer and panel: " .. removed)
      ok(windowType(labels[1]) == nil, "the label is gone")
      local before, t = #lines, ticks
      inputs = 0
      cairn.game.feed("after release")
      expandAlias("svc-cmd late", false)
      ok(#lines == before and inputs == 0 and #commands == 2, "nothing is called after release")
      tempTimer(0.3, function()
        ok(ticks == t, "the timer is gone")
        ok(#log == 0, "no errors: " .. table.concat(log, "; "))
        done()
      end)
    end)
    if not good then
      ok(false, "services: " .. tostring(err))
      done()
    end
  end)
end
