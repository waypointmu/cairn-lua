-- SPDX-License-Identifier: GPL-3.0-or-later
-- The host services (docs/services.md) against stand-in hosts: what a host has is reported, what it
-- lacks raises UNSUPPORTED, and a scope takes back what it made. Run from the repository root:
--   cd tools/luarun && go run . ../.. tests/services.lua

local H = dofile((rawget(_G, "CAIRN_ROOT") or ".") .. "/tests/harness.lua")

local passed, failed = 0, 0
local function ok(cond, name)
  if cond then passed = passed + 1 else
    failed = failed + 1
    print("FAIL " .. name)
  end
end
local function code(fn)
  local good, e = pcall(fn)
  if good then return "no error" end
  return type(e) == "table" and e.code or tostring(e)
end

local function ui()
  return H.recorder("raw", function(path, spec)
    if path == "raw.wm.window" then return { id = spec.id, tree = "tree" } end
    return { windows = {}, heads = {}, current = "main" }
  end)
end

-- A WaypointMU with none of the service functions.
local bare = H.load({ ui = { _raw = ui() }, log = H.quietLog })
local info = bare.client.info()
ok(info.name == "waypointmu-engine", "name: " .. info.name)
ok(bare.client.accepts("extension") and bare.client.accepts("doc", "game-help") and not bare.client.accepts("doc", "api-reference")
  and not bare.client.accepts("skin"), "accepts")
ok(not bare.client.runs("lua") and not bare.client.runs("mpackage") and #info.languages == 0, "no code forms")
ok(code(function() bare.native.install("mpackage", "x") end) == "UNSUPPORTED", "native raises")
ok(bare.client.capability("gmcp-plus") == true and bare.client.capability("sandbox") == nil, "capabilities")
for _, a in ipairs({ "files", "timers", "lines", "input", "send", "commands", "overlay", "drop", "load", "contain" }) do
  ok(info.abilities[a] == false, "no " .. a)
end
ok(code(function() bare.fs.read("x") end) == "UNSUPPORTED", "files raise")
ok(code(function() bare.timer.after(100, function() end) end) == "UNSUPPORTED", "timers raise")
ok(code(function() bare.game.on("line", function() end) end) == "UNSUPPORTED", "events raise")
ok(code(function() bare.game.send("x") end) == "UNSUPPORTED", "send raises")
ok(code(function() bare.command.add("x", function() end) end) == "UNSUPPORTED", "commands raise")
ok(code(function() bare.client.on("drop", function() end) end) == "UNSUPPORTED", "drop raises")
ok(code(function() bare.scope({}) end) == "UNSUPPORTED", "containment is never pretended")
ok(bare.scope({ contain = false }).contained == false, "an uncontained scope exists")

ok(code(function() bare.gmcp.send("Comm.Channel.List") end) == "UNSUPPORTED", "gmcp.send raises without a host")

-- A WaypointMU with them.
local rules, seq, sent, logged = {}, 0, {}, {}
local function add(rule)
  seq = seq + 1
  rules[seq] = rule
  return seq
end
local host = {
  ui = { _raw = ui() },
  log = function(text, level) logged[#logged + 1] = level .. " " .. text end,
  send = function(c)
    sent[#sent + 1] = c
    return true
  end,
  on = function(event, fn) return add({ event = event, fn = fn }) end,
  alias = function(spec) return add({ alias = spec.match, fn = spec.fn }) end,
  after = function(s, fn) return add({ after = s, fn = fn }) end,
  timer = function(spec) return add({ every = spec.every, fn = spec.fn }) end,
  cancel = function(id) rules[id] = nil end,
}
local function find(key, value)
  for _, r in pairs(rules) do
    if r[key] ~= nil and (value == nil or r[key] == value) then return r end
  end
end
local function count()
  local n = 0
  for _ in pairs(rules) do n = n + 1 end
  return n
end

local gmcpSent = {}
host.gmcp = { send = function(name, data) gmcpSent[#gmcpSent + 1] = { name, data } end }
local cairn = H.load(host)
cairn.gmcp.send("Comm.Channel.List")
cairn.gmcp.send("Comm.Channel.Redirect", { channel = "x" })
ok(#gmcpSent == 2 and gmcpSent[1][1] == "Comm.Channel.List" and gmcpSent[1][2] == nil
  and gmcpSent[2][1] == "Comm.Channel.Redirect" and gmcpSent[2][2].channel == "x", "gmcp.send forwards name and data")
host.gmcp = nil
cairn = H.load(host)
cairn.log("warn", "careful")
ok(logged[1] == "warn careful", "wpmu.log as a function: " .. tostring(logged[1]))
ok(cairn.client.can("lines") and cairn.client.can("timers") and cairn.client.can("commands"), "abilities appear")
ok(not cairn.client.can("files") and not cairn.client.can("contain"), "files and containment stay absent")

local heard = {}
local first = cairn.game.on("line", function(t) heard[#heard + 1] = "a " .. t end)
local second = cairn.game.on("line", function(t) heard[#heard + 1] = "b " .. t end)
ok(count() == 1, "one host handler per event")
find("event", "line").fn({ text = "hi" })
ok(table.concat(heard, ",") == "a hi,b hi", "listeners run in order")
cairn.game.off(first)
cairn.game.off(second)
ok(count() == 0 and cairn.game.off(second) == false, "the last off removes the host handler")

cairn.game.on("input", function(c) if c == "n" then return "north" end end)
cairn.game.on("input", function(c) if c == "north" then return false end end)
local input = find("event", "input").fn
ok(input({ text = "look" }) == nil, "input left alone")
ok(input({ text = "n" }) == true and #sent == 0, "a replacement then a drop sends nothing")
rules = {}

cairn = H.load(host)
local errors = {}
local scope = cairn.scope({ name = "s", contain = false, log = function(_, t) errors[#errors + 1] = t end })
local ran, after = 0, 0
scope:on("line", function() error("boom") end)
scope:after(100, function() after = after + 1 end)
local every = scope:every(100, function() ran = ran + 1 end)
local commanded
scope:command("go", function(rest) commanded = rest end)
scope:send("hello")
ok(sent[#sent] == "hello", "send")
local panel = scope:overlay({ x = 0, y = 0, w = 80, h = 32, text = "t" })
ok(type(panel.text) == "function" and type(panel.close) == "function", "a panel degrades to a window")
find("alias", nil).fn({ [1] = "north" })
ok(commanded == "north", "command arguments")
for i = 1, 4 do find("event", "line").fn({ text = "x" }) end
ok(#errors == 4 and errors[4]:find("turned off", 1, true) ~= nil, "three errors turn a callback off: " .. #errors)
local once = find("after", 0.1)
once.fn()
ok(after == 1, "after")
ok(scope:off(every) == true and scope:off(every) == false and scope:off(9999) == false, "off removes only its own, once")
ok(code(function() scope:after(10, function() end) end):find("at least 50") ~= nil, "short timers refused")
ok(scope:release() == 3, "release: listener, command, panel")
ok(scope:release() == 0, "release twice")
once.fn()
ok(after == 1, "nothing runs after release")
ok(code(function() scope:send("x") end):find("stopped") ~= nil, "a stopped scope refuses")

print(string.format("cairn services: %d passed, %d failed", passed, failed))
if failed > 0 then error(tostring(failed) .. " service test(s) failed") end
