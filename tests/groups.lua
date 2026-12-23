-- SPDX-License-Identifier: GPL-3.0-or-later
-- The service groups of docs/services.md that pass the host's calls through (store, triggers, line, session, gmcp,
-- events, perm, worlds, screens, bar, menu, arrangement, exec, dialog, target, raw): the same checks as
-- cairn-js's tests/services.mjs, against a stand-in wpmu. Run from the repository root:
--   cd tools/luarun && go run . ../.. tests/groups.lua

local H = dofile((rawget(_G, "CAIRN_ROOT") or ".") .. "/tests/harness.lua")

local passed, failed = 0, 0
local function ok(cond, name)
  if cond then passed = passed + 1 else
    failed = failed + 1
    print("FAIL " .. name)
  end
end
local function eq(a, b, name) ok(a == b, name .. " (got " .. tostring(a) .. ")") end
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

-- A WaypointMU without the groups: every one raises UNSUPPORTED, and the ones that answer a question say no.
local bare = H.load({ ui = { _raw = ui() }, log = H.quietLog })
for name, call in pairs({
  ["store.get"] = function() bare.store.get("k") end, ["triggers.add"] = function() bare.triggers.add({}) end,
  ["line.text"] = function() bare.line.text() end, ["session.gameType"] = function() bare.session.gameType() end,
  ["gmcp.get"] = function() bare.gmcp.get("a") end, ["gmcp.supports.add"] = function() bare.gmcp.supports.add("a") end,
  ["events.on"] = function() bare.events.on("a", function() end) end, ["perm.has"] = function() bare.perm.has("a") end,
  ["worlds.list"] = function() bare.worlds.list() end, ["screens.register"] = function() bare.screens.register({}) end,
  ["bar.set"] = function() bare.bar.set("a", {}) end, ["menu.section.set"] = function() bare.menu.section.set({}) end,
  ["arrangement.get"] = function() bare.arrangement.get() end, ["exec.run"] = function() bare.exec.run({}) end,
  ["dialog.readFile"] = function() bare.dialog.readFile("a") end, ["target"] = function() bare.target("a") end,
  ["fs.list"] = function() bare.fs.list("a") end, ["msdp.get"] = function() bare.msdp.get("a") end,
}) do
  eq(code(call), "UNSUPPORTED", name .. " raises on a bare host")
end
ok(bare.screens.available() == false and bare.dialog.available() == false, "available is false on a bare host")
ok(bare.raw() ~= nil, "raw gives the engine's primitives")

-- With them.
local calls, files, kv, trig, seq = {}, {}, {}, {}, 0
local function rec(name, result)
  return function(...)
    calls[#calls + 1] = { name, ... }
    if type(result) == "function" then return result(...) end
    return result
  end
end
local lineCursor = { text = function() return "a line" end, gag = rec("line.gag") }
local host = {
  ui = { _raw = ui(), bar = { set = rec("bar.set"), remove = rec("bar.remove", true) },
    menu = { section = { set = rec("menu.section.set"), remove = rec("menu.section.remove", true) } },
    commands = { set = rec("commands.set"), remove = rec("commands.remove", true) }, chrome = { info = function() return { platform = "windows", menuStyle = "menubar" } end },
    arrangement = { get = rec("arrangement.get", { a = 1 }), set = rec("arrangement.set"), legacy = rec("arrangement.legacy", {}), capabilities = rec("arrangement.capabilities", {}) },
    target = rec("target", function(a) return { address = a } end) },
  log = H.quietLog,
  fs = { read = function(p) if files[p] == nil then error("no file", 0) end return files[p] end,
    write = function(p, d) files[p] = d end, remove = function(p) files[p] = nil end,
    list = function() local t = {} for k in pairs(files) do t[#t + 1] = k end return t end },
  store = { kv = {
    get = function(k, cb) if cb then cb(kv[k]) return end return kv[k] end,
    set = function(k, v) kv[k] = v end, delete = function(k) kv[k] = nil end,
    keys = function() local t = {} for k in pairs(kv) do t[#t + 1] = k end return t end } },
  trigger = {
    add = function(spec) seq = seq + 1 trig[seq] = spec return seq end,
    remove = function(h) trig[h] = nil end, enable = rec("trigger.enable") },
  line = { current = function() return lineCursor end },
  session = { gameType = function() return { type = "mush" } end, character = function() return "Ann" end,
    capture = function(c, _, cb) local r = { "r:" .. c } if cb then cb(r) return end return r end, latency = function() return 7 end },
  gmcp = { on = rec("gmcp.on", function() seq = seq + 1 return seq end), get = function(p) return { p = p } end,
    tree = function() return {} end, replayed = function() return false end,
    supports = { add = rec("supports.add"), remove = rec("supports.remove") } },
  msdp = { on = rec("msdp.on", 1), off = rec("msdp.off"), get = function(n) return { n = n } end, send = rec("msdp.send") },
  pkg = { settings = setmetatable({ open = rec("pkg.settings.open", true) }, { __call = function() return {} end }) },
  events = { on = rec("events.on", 1), off = rec("events.off") },
  perm = { has = function(c) return c == "ok" end, request = function(c, _, cb) if cb then cb(c == "ok") return end return c == "ok" end },
  worlds = { list = function() return { { name = "w" } } end, get = function(n) return { name = n } end,
    getField = function() return "f" end, setField = rec("setField"),
    fields = { register = rec("fields.register"), unregister = rec("fields.unregister") } },
  world = { gplus = function(w) return { active = false, w = w } end },
  screen = { available = function() return true end, register = rec("screen.register"), show = rec("screen.show"),
    post = rec("screen.post"), unregister = rec("screen.unregister") },
  exec = { run = function(s) return { ok = s.path } end },
  dialog = { available = function() return true end, readFile = function(p) return { p = p } end,
    form = setmetatable({ update = rec("form.update"), close = rec("form.close") }, { __call = function(_, spec, cb) local r = { button = "ok", values = { t = spec.title }, cancelled = false } if cb then cb(r) return true end return r end }) },
}
local cairn = H.load(host)

-- the names exist
for _, n in ipairs({ "client", "fs", "store", "game", "command", "overlay", "scope", "native", "svg", "triggers", "line",
  "session", "sessions", "gmcp", "events", "perm", "worlds", "screens", "bar", "menu", "arrangement", "exec", "dialog",
  "target", "raw", "msdp", "pkg", "log", "timer" }) do
  ok(cairn[n] ~= nil, "cairn." .. n .. " exists")
end

-- fs and store
ok(cairn.client.can("files"), "files")
cairn.fs.write("a.json", "{}")
eq(cairn.fs.read("a.json"), "{}", "fs read")
eq(cairn.fs.list("")[1], "a.json", "fs list")
cairn.fs.remove("a.json")
eq(cairn.fs.read("a.json"), nil, "a missing file reads nil")
cairn.store.set("k", { a = 1 })
eq(cairn.store.get("k").a, 1, "store get")
local got
cairn.store.get("k", function(v) got = v end)
eq(got and got.a, 1, "store get with a callback")
eq(cairn.store.keys()[1], "k", "store keys")
cairn.store.delete("k")
eq(cairn.store.get("k"), nil, "store delete")

-- triggers, line
local h = cairn.triggers.add({ pattern = "x", fn = function() end })
ok(trig[h] ~= nil, "trigger added")
cairn.triggers.enable(h, false)
cairn.triggers.remove(h)
ok(trig[h] == nil, "trigger removed")
eq(cairn.line.text(), "a line", "line text")
cairn.line.gag()
eq(calls[#calls][1], "line.gag", "gag reaches the host")

-- session, gmcp, events, perm, worlds, screens, shell
eq(cairn.session.gameType().type, "mush", "gameType")
eq(cairn.session.character(), "Ann", "character")
eq(cairn.session.capture("look")[1], "r:look", "capture waits")
cairn.gmcp.on("Char.Vitals", function() end)
eq(cairn.gmcp.get("Ship.Status").p, "Ship.Status", "gmcp get")
cairn.gmcp.supports.add("Comm.Channel 1")
eq(calls[#calls][2], "Comm.Channel 1", "supports.add reaches the host")
eq(cairn.perm.has("ok"), true, "perm has")
eq(cairn.perm.request("ok", "why"), true, "perm request")
eq(cairn.perm.request("no", "why"), false, "perm request refused")
eq(cairn.worlds.list()[1].name, "w", "worlds list")
eq(cairn.worlds.gplus("w").w, "w", "gplus")
cairn.worlds.fields.register({ id = "layout" })
eq(cairn.screens.available(), true, "screens available")
cairn.screens.post("layouts", { a = 1 }, "w")
eq(calls[#calls][2], "layouts", "screens post")
cairn.bar.set("room", { items = {} })
eq(cairn.bar.remove("room"), true, "bar remove")
cairn.menu.section.set({ id = "s", title = "S", order = 5 })
assert(cairn.menu.section.remove("s") == true)
cairn.chrome.commands.set({ id = "c", items = {} })
assert(cairn.chrome.commands.remove("c") == true)
assert(cairn.chrome.info().menuStyle == "menubar")
eq(cairn.arrangement.get({ world = "w" }).a, 1, "arrangement get")
eq(cairn.exec.run({ path = "/bin/x" }).ok, "/bin/x", "exec run")
eq(cairn.dialog.available(), true, "dialog available")
eq(cairn.dialog.readFile("f").p, "f", "dialog readFile")
eq(cairn.target("client/shell:menu").address, "client/shell:menu", "target")
ok(cairn.raw() ~= nil, "raw")
eq(cairn.dialog.form({ title = "T" }).values.t, "T", "dialog.form")
cairn.dialog.update_form("f", { message = "m" })
eq(calls[#calls][2], "f", "form.update reaches the host")
cairn.dialog.close_form("f")
eq(cairn.msdp.get("X").n, "X", "msdp get")
cairn.msdp.send("A", 1)
eq(calls[#calls][2], "A", "msdp send reaches the host")
ok(cairn.pkg.settings.open("quickbar") == true, "pkg.settings.open returns true")
eq(calls[#calls][2], "quickbar", "pkg.settings.open reaches the host")
for _, a in ipairs({ "store", "triggers", "gmcp", "msdp", "events", "session", "perm", "worlds", "screens", "bar", "menu",
  "arrangement", "exec", "dialog", "target" }) do
  ok(cairn.client.can(a), "can " .. a)
end

-- install does not replace the engine's own bar, menu, arrangement and target
ok(host.ui.bar ~= cairn.bar and host.ui.target ~= cairn.target and host.ui.menu ~= cairn.menu and host.ui.arrangement ~= cairn.arrangement,
  "the engine's own ui.bar, menu, arrangement and target are kept")
ok(host.ui.client == cairn.client and host.ui.store == cairn.store, "the rest is published on wpmu.ui")

print(string.format("cairn lua groups: %d passed, %d failed", passed, failed))
if failed > 0 then os.exit(1) end
