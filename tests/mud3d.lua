-- SPDX-License-Identifier: GPL-3.0-or-later
-- cairn.mud3d: the calls to a host renderer (against a test double, with the script cairn-js runs too), the
-- reader and renderer cairn-lua has of its own (shared vectors, for any other implementation), and the sharing,
-- scheduling and cleanup around them.
--   cd tools/luarun && go run . ../.. tests/mud3d.lua        (--write rewrites render.json and host.json's results)

local ROOT = rawget(_G, "CAIRN_ROOT") or "."
local H = dofile(ROOT .. "/tests/harness.lua")
H.installSearcher()
local json = dofile(ROOT .. "/src/json.lua")
local V = ROOT .. "/tests/vectors/mud3d/"
local rewrite = (arg and arg[1]) == "--write"

local passed, failed = 0, 0
local function ok(c, what)
  if c then passed = passed + 1 else failed = failed + 1 print("FAIL " .. what) end
end
local function eq(a, b, what) ok(a == b, what .. ": " .. tostring(a) .. " is not " .. tostring(b)) end

local function read(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("*a")
  f:close()
  return s
end

-- A value as one line of JSON with sorted keys, so that results can be compared as text.
local function line(v)
  if type(v) == "string" then return '"' .. v:gsub('[\\"]', "\\%0") .. '"' end
  if type(v) ~= "table" then return tostring(v) end
  local out = {}
  if #v > 0 then
    for i, x in ipairs(v) do out[i] = line(x) end
    return "[" .. table.concat(out, ",") .. "]"
  end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys)
  for i, k in ipairs(keys) do out[i] = line(k) .. ":" .. line(v[k]) end
  return "{" .. table.concat(out, ",") .. "}"
end

local BOX, SHIP = read(V .. "box.mud3d"), read(V .. "ship.mud3d")

-- ---------------------------------------------------------------------------------------------
-- A stand-in engine: a window manager that keeps the nodes, timers fired by hand, and, when asked, a renderer.

local function engine(opts)
  opts = opts or {}
  local e = { nodes = {}, patched = {}, calls = {}, logs = {}, timers = {}, reads = 0, onWm = nil, trees = {}, loaded = {} }
  local function keep(node, tree)
    e.nodes[node.id] = node
    node.tree = tree
    for _, c in ipairs(node.children or {}) do keep(c, tree) end
  end
  local function forget(id)
    local node = e.nodes[id]
    if not node then return end
    for _, c in ipairs(node.children or {}) do forget(c.id) end
    e.nodes[id] = nil
  end
  local raw = {
    canvas = function() return opts.canvas ~= false end,
    catalogue = function() return {} end,
    callback = function() return "cb" end,
    wm = {
      info = function() return { windows = {}, heads = {}, current = "main" } end,
      window = function(spec, node) keep(node, spec.id) return { id = spec.id, tree = spec.id } end,
      op = function() end,
      on = function(fn) e.onWm = fn end,
      patch = function(_, patches)
        for _, p in ipairs(patches) do
          local node = e.nodes[p.node]
          if p.op == "set_prop" and node then
            node.props[p.prop] = p.value
            e.patched[p.node .. "." .. p.prop] = (e.patched[p.node .. "." .. p.prop] or 0) + 1
          elseif p.op == "set_layout" and node then
            node.layout = p.layout
          elseif p.op == "insert" then
            node.children = node.children or {}
            node.children[#node.children + 1] = p.sub
            keep(p.sub, node.tree)
          elseif p.op == "remove" then
            forget(p.node)
          end
        end
      end,
      data = { set = function() end, get = function() return nil end },
    },
    workspace = { open = function() return "w" end, call = function() end },
  }
  if opts.files then
    raw.read = function(path) e.reads = e.reads + 1 return opts.files[path] end
  end
  if opts.renderer then
    local n = 0
    raw.mud3d = {
      load = function(source)
        e.calls[#e.calls + 1] = "load " .. source
        if source == "bad" then error("mud3d: not JSON", 0) end
        n = n + 1
        e.loaded["m" .. n] = source
        return { id = "m" .. n, hash = "h:" .. source, name = "x", title = "Title of " .. source, zones = { "hull", "pod" },
          palettes = { "karath" }, faces = 12, vertices = 16, view = { heading = 35, elevation = 28 } }
      end,
      unload = function(id) e.calls[#e.calls + 1] = "unload " .. id e.loaded[id] = nil end,
      configure = function(o) e.configured = o end,
    }
  end
  local host = { ui = { _raw = raw }, log = function(text, level) e.logs[#e.logs + 1] = level .. " " .. text end,
    gmcp = { supportReport = function(_, items) e.report = items[1].name end },
    after = function(_, fn) e.timers[#e.timers + 1] = { fn = fn } return #e.timers end,
    timer = function() return 0 end,
    cancel = function(id) if e.timers[id] then e.timers[id].fn = nil end end }
  e.cairn = H.load(host)
  -- Runs the timers that are waiting now, once each: not those they start.
  function e.tick()
    local due = {}
    for _, t in ipairs(e.timers) do
      if t.fn then
        due[#due + 1] = t.fn
        t.fn = nil
      end
    end
    for _, fn in ipairs(due) do fn() end
    return #due
  end
  function e.waiting()
    local n = 0
    for _, t in ipairs(e.timers) do if t.fn then n = n + 1 end end
    return n
  end
  function e.run(max)
    local ticks = 0
    while ticks < (max or 10000) and e.tick() > 0 do ticks = ticks + 1 end
    return ticks
  end
  function e.close(id) e.onWm({ kind = "window", detail = "close", window = id }) end
  return e
end

-- ---------------------------------------------------------------------------------------------
-- The host's renderer: the script of tests/vectors/mud3d/host.json, which cairn-js runs against the same double.

local function snapshot(e)
  local ships = {}
  for id, node in pairs(e.nodes) do
    if node.widget == "mud3d" then
      local p = node.props
      ships[id] = { model = p.model and e.loaded[p.model], heading = p.heading, elevation = p.elevation, pixels = p.pixels,
        palette = p.palette, damage = p.damage, lod = p.lod, step = p.step, anchor = node.layout and node.layout.anchor }
    end
  end
  local stage = e.nodes.s
  local patched = {}
  for k in pairs(e.patched) do
    if not k:find("%.model$") then patched[#patched + 1] = k end
  end
  table.sort(patched)
  return { calls = e.calls, patched = patched, ships = ships, viewBox = stage and stage.props.viewBox,
    boxes = stage and stage.props.boxes }
end

do
  local script = json.decode(read(V .. "host.json"))
  local e = engine({ renderer = true })
  local cairn = e.cairn
  local win = cairn.wm:window({ id = "w" })
  local stage, ships = nil, {}
  local results = {}
  for i, step in ipairs(script.steps) do
    e.calls, e.patched = {}, {}
    cairn.batch(function()
      local ship = step.ship and ships[step.ship]
      if step["do"] == "stage" then
        stage = cairn.mud3d.stage({ id = "s", width = step.width, height = step.height, pixels = step.pixels })
        win:add(stage)
      elseif step["do"] == "add" then
        local spec = { id = step.ship }
        for k, v in pairs(step.spec) do spec[k] = v end
        ships[step.ship] = stage:add(spec)
      elseif step["do"] == "move" then ship:move(step.x, step.y)
      elseif step["do"] == "update" then ship:update(step.changes)
      elseif step["do"] == "resize" then ship:resize(step.size)
      elseif step["do"] == "destroy" then ship:destroy()
      elseif step["do"] == "pan" then stage:pan(step.dx, step.dy)
      elseif step["do"] == "look" then stage:look(step.x, step.y, step.width)
      elseif step["do"] == "close" then e.close("w") end
    end)
    local got = line(snapshot(e))
    results[i] = got
    if not rewrite then eq(got, line(script.expect[i]), "host step " .. i .. " " .. step["do"]) end
  end
  if rewrite then
    local text = read(V .. "host.json")
    local head = text:sub(1, (text:find('\n "expect"', 1, true) or (text:find("\n}%s*$"))) - 1):gsub(",%s*$", "")
    local f = assert(io.open(V .. "host.json", "wb"))
    f:write(head .. ',\n "expect": [\n  ' .. table.concat(results, ",\n  ") .. "\n ]\n}\n")
    f:close()
  end
  eq(cairn.mud3d.stats().models, 0, "closing the window lets go of every model")
  eq(cairn.mud3d.stats().views, 0, "and of every ship")
  eq(next(e.loaded), nil, "the host holds nothing")

  local m = cairn.mud3d.model("models/x.mud3d")
  eq(m.hash, "h:models/x.mud3d", "the host's hash")
  eq(m:info().title, "Title of models/x.mud3d", "the host's info")
  local m2 = cairn.mud3d.model("models/x.mud3d")
  e.calls = {}
  m:release()
  eq(#e.calls, 0, "still held by the other handle")
  m2:release()
  m2:release()
  eq(e.calls[1] and e.calls[1]:sub(1, 6), "unload", "the last release unloads")
  eq(#e.calls, 1, "once")
  local good, err = pcall(cairn.mud3d.model, "bad")
  ok(not good and err.code == "BAD_MODEL", "a refused model raises BAD_MODEL")
  cairn.wm:window({ id = "w2" }, cairn.mud3d.view({ model = "bad" }))
  ok(e.logs[#e.logs]:find("mud3d: not JSON", 1, true) ~= nil, "a refused model in a view is logged")
  cairn.mud3d.limit(5)
  eq(e.configured.limit, 5, "the limit reaches the host")
  cairn.mud3d.view({ model = "models/y.mud3d" })
  eq(cairn.mud3d.stats().models, 0, "a view never shown holds nothing")
  cairn.wm:window({ id = "w3" }, cairn.mud3d.view({ model = "models/y.mud3d" }))
  cairn.mud3d.release()
  eq(next(e.loaded), nil, "release() unloads everything")
  eq(#e.timers, 0, "no timer is used with a host renderer")
end

-- ---------------------------------------------------------------------------------------------
-- cairn-lua's own reader and renderer: the shared vectors.

do
  local e = engine()
  local mud3d = e.cairn.mud3d
  local reader = require("cairn.mud3dmodel")
  local B = json.decode(read(V .. "behaviour.json"))
  for i, c in ipairs(B.hashes) do eq(reader.hash(c.text), c.hash, "hash " .. i) end
  for i, c in ipairs(B.quantise) do eq(mud3d.quantise(c.spec).key, c.key, "rounding " .. i) end
  for _, c in ipairs(B.bad) do
    local good, err = pcall(function() mud3d.model(c.text):info() end)
    eq(good and "accepted" or err.message, c.error, "refused: " .. c.name)
    mud3d.release()
  end
  local cases = json.decode(read(V .. "render.json"))
  local models = { box = mud3d.model(BOX), ship = mud3d.model(SHIP) }
  local out = {}
  for i, c in ipairs(cases) do
    local spec = { model = models[c.model] }
    for k, v in pairs(c.view) do spec[k] = v end
    local r = mud3d.svg(spec)
    out[i] = " " .. line({ model = c.model, view = c.view, key = r.key, faces = r.faces, bytes = #r.svg, svg = reader.hash(r.svg) })
    if not rewrite then
      ok(r.key == c.key and r.faces == c.faces and #r.svg == c.bytes and reader.hash(r.svg) == c.svg,
        "drawing " .. i .. " of " .. c.model .. ": " .. #r.svg .. " bytes, " .. r.faces .. " faces")
    end
    ok(not r.svg:find("<script", 1, true) and not r.svg:find("href", 1, true), "drawing " .. i .. " is self-contained")
  end
  if rewrite then
    local f = assert(io.open(V .. "render.json", "wb"))
    f:write("[\n" .. table.concat(out, ",\n") .. "\n]\n")
    f:close()
  end
  mud3d.release()
  eq(mud3d.stats().bytes, 0, "release empties the cache")

  -- The quick reading of number lists says what the ordinary one says, and refuses what it refuses.
  local J = require("cairn.json")
  for _, text in ipairs({ "[1,-2,0,10]", "[]", "[ 1, 2 ]", "[1.5,2]", "[[1],[2,3]]", '{"a":[-0,7]}', "[1e3]" }) do
    eq(line(J.decode(text, { ints = true })), line(J.decode(text)), "quick " .. text)
  end
  for _, text in ipairs({ "[1,,2]", "[,1]", "[1,]", "[01]", "[-]", "[1-2]", "[--1]", "[1,-01]" }) do
    ok(not pcall(J.decode, text, { ints = true }) and not pcall(J.decode, text), "refused " .. text)
  end
  -- And the reading in steps says the same as the reading at once.
  local function inSteps(text)
    local step = J.steps(text)
    for _ = 1, 10000 do
      local done, value = step(1)
      if done then return value end
    end
    error("never finished", 0)
  end
  for _, text in ipairs({ "[1,-2,0,10]", "[]", "{}", " [ [1], [2,3], [] ] ", '{"a":{"b":[true,false,null,"x\\"y",1.5]},"c":-7}',
    '"s"', "12", '{"a":[1,[2,{"b":[]}]]}' }) do
    eq(line(inSteps(text)), line(J.decode(text)), "steps " .. text)
  end
  local numbers = {}
  for i = 1, 3000 do numbers[i] = (i % 3 == 0 and -i or i * 7) end
  local long = '{"v":[' .. table.concat(numbers, ",", 1, 1500) .. "," .. table.concat(numbers, ",", 1501, 3000) .. '],"x":1}'
  eq(line(inSteps(long)), line(J.decode(long)), "steps through a long list")
  for _, text in ipairs({ "", "[1,,2]", "[1,]", "[1 2]", "{a:1}", '{"a" 1}', '{"a":1,}', "[1]]", "[1", '"x', "tru", "[01]",
    string.rep("[", 300) .. string.rep("]", 300) }) do
    ok(not pcall(inSteps, text) and not pcall(J.decode, text), "steps refuse " .. text:sub(1, 20))
  end

  local order = {}
  local o = J.decode('{"z":1,"a":2,"z":3}', { order = order })
  eq(table.concat(order[o], ""), "za", "key order, first appearance")

  -- Limits that the vectors are too small for.
  local good, err = pcall(mud3d.model, "{" .. string.rep(" ", 1048576) .. "}")
  ok(not good and err.message == "the file is too large", "too many bytes")
  local many = {}
  for i = 1, 12001 do many[i] = "[0,0,4,4,0,1,3,2,0,0,0,0]" end
  local parts = { '"f":[' }
  for i = 1, 12001, 200 do parts[#parts + 1] = table.concat(many, ",", i, math.min(i + 199, 12001)) .. (i + 199 < 12001 and "," or "") end
  local big = BOX:gsub('"f":%[.*%],"bsp"', function() return table.concat(parts) .. '],"bsp"' end)
  good, err = pcall(function() mud3d.model(big):info() end)
  eq(good and "accepted" or err.message, "mud3d: bad faces", "too many faces")
  good, err = pcall(function() mud3d.model((BOX:gsub('"title":"Test box"', '"title":' .. string.rep("[", 300) .. string.rep("]", 300)))):info() end)
  eq(good and "accepted" or err.message, "mud3d: not JSON", "nesting is bounded")
  mud3d.release()
end

-- ---------------------------------------------------------------------------------------------
-- cairn-lua's own drawing: shared, ticked, coalesced, and taken back.

local FILES = { ["box.mud3d"] = BOX, ["copy.mud3d"] = BOX, ["ship.mud3d"] = SHIP, ["junk.mud3d"] = "{junk" }

local function ready()
  local e = engine({ files = FILES })
  local ms = 0
  -- Every look at the clock is a millisecond later, so a tick of budget 15 does 15 slices.
  e.cairn.mud3d.configure({ clock = function() ms = ms + 0.001 return ms end })
  return e, e.cairn, e.cairn.mud3d
end

local function layer(e, view)
  local node = e.nodes[view.id]
  return node and node.props.layers and node.props.layers[1].svg
end

do
  local e, cairn, mud3d = ready()
  local a = mud3d.view({ id = "a", model = "box.mud3d", heading = 40, size = 300 })
  local b = mud3d.view({ id = "b", model = "copy.mud3d", heading = 41, size = 220 })
  eq(mud3d.stats().models, 0, "nothing is held before a view is shown")
  cairn.wm:window({ id = "w" }, a, b)
  local s = mud3d.stats()
  eq(s.models, 1, "the same content under two names is one model")
  eq(s.views, 2, "two ships")
  eq(s.parses, 0, "not parsed in the caller's turn")
  eq(e.reads, 2, "two names, two reads")
  eq(s.queued, 1, "two ships that look alike want one drawing")
  eq(e.waiting(), 1, "one timer")
  e.run()
  s = mud3d.stats()
  eq(s.parses, 1, "parsed once")
  eq(s.draws, 1, "drawn once")
  ok(layer(e, a) ~= nil and layer(e, a) == layer(e, b), "both show the same drawing")
  eq(e.waiting(), 0, "no timer when there is nothing to do")

  e.patched = {}
  a:turn(41.9)
  a:resize(380)
  eq(next(e.patched), nil, "a change within the same rounding does nothing")
  a:turn(80)
  a:turn(90)
  a:turn(100)
  eq(mud3d.stats().queued, 1, "changes that outrun drawing are one drawing")
  e.run()
  eq(mud3d.stats().draws, 2, "only the newest is drawn")
  b:turn(100)
  eq(mud3d.stats().draws, 2, "another ship at that angle takes it from the cache")
  eq(mud3d.stats().hits, 1, "a cache hit")
  ok(layer(e, a) == layer(e, b), "and shows it at once")

  local drawn = layer(e, a)
  a:update({ damage = { "pod" } })
  e.run()
  ok(layer(e, a) ~= drawn, "damage is a new drawing")
  a:update({ damage = false })
  ok(layer(e, a) == drawn, "and undone comes from the cache")
  a:update({ palette = "karath" })
  e.run()
  ok(layer(e, a) ~= drawn, "a palette is a new drawing")
  eq(mud3d.stats().draws, 4, "four drawings in all")
  a:resize(60)
  e.run()
  eq(e.nodes.a.props.viewBox[3], 240, "a small ship is drawn at a low level")

  mud3d.limit(1)
  eq(mud3d.stats().frames, 0, "a limit empties the cache")
  ok(layer(e, a) ~= nil, "what is on screen stays")
  mud3d.limit(nil)

  a:destroy()
  eq(mud3d.stats().models, 1, "the model stays while a ship uses it")
  ok(e.nodes.a == nil, "the node is gone")
  e.close("w")
  s = mud3d.stats()
  eq(s.models, 0, "closing the window frees the model")
  eq(s.views, 0, "and the views")
  eq(s.frames, 0, "and its drawings")
  eq(s.bytes, 0, "all of them")
  eq(s.queued, 0, "and the queue")
end

do -- a held model outlives its ships, and is not parsed again
  local e, cairn, mud3d = ready()
  local held = mud3d.model("box.mud3d")
  eq(held:info().faces, 13, "info parses")
  eq(table.concat(held:info().zones, " "), "hull pod", "zones")
  local v = mud3d.view({ id = "v", model = held })
  local w = cairn.wm:window({ id = "w" }, v)
  e.run()
  w:remove(v)
  eq(mud3d.stats().views, 0, "taken out of the window")
  ok(mud3d.stats().frames == 1, "the held model keeps its drawings")
  w:add(v)
  ok(layer(e, v) ~= nil, "shown again from the cache")
  eq(mud3d.stats().parses, 1, "never parsed twice")
  v:destroy()
  held:release()
  eq(mud3d.stats().models, 0, "released")
  eq(mud3d.stats().frames, 0, "with its drawings")
end

do -- a closed window with work queued leaves no work
  local e, cairn, mud3d = ready()
  cairn.wm:window({ id = "w" }, mud3d.view({ model = "ship.mud3d" }))
  e.close("w")
  eq(mud3d.stats().queued, 0, "queued drawings are dropped")
  e.run()
  eq(mud3d.stats().parses, 0, "and nothing was parsed for them")
  eq(e.waiting(), 0, "no timer left")
end

do -- a ship that never stops turning is still drawn, and a tick is bounded
  local e, cairn, mud3d = ready()
  local v = mud3d.view({ id = "v", model = "ship.mud3d", heading = 0 })
  cairn.wm:window({ id = "w" }, v)
  local seen, n = {}, 0
  for i = 1, 400 do
    v:turn(i * 5)
    e.tick()
    local svg = layer(e, v)
    if svg and not seen[svg] then
      seen[svg] = true
      n = n + 1
    end
  end
  ok(n >= 10, "drawn while turning: " .. n .. " pictures in 400 ticks")
  ok(mud3d.stats().draws < 400, "and the turns between were skipped: " .. mud3d.stats().draws)
  local before = mud3d.stats()
  e.tick()
  ok(mud3d.stats().draws - before.draws <= 1, "one tick does a bounded amount of work")
  mud3d.release()
  eq(e.waiting(), 0, "release stops the timer")
end

do -- fifty ships on a stage: moving and panning draw nothing
  local e, cairn, mud3d = ready()
  local stage = mud3d.stage({ id = "s", width = 1000, height = 750, pixels = 1000 })
  local ships = {}
  cairn.batch(function()
    for i = 1, 50 do
      ships[i] = stage:add({ id = "n" .. i, model = i % 2 == 0 and "ship.mud3d" or "box.mud3d", x = i * 19, y = i * 14,
        size = 80, heading = (i % 5) * 30 })
    end
  end)
  eq(e.reads, 2, "each file is read once, before the stage is even shown")
  cairn.wm:window({ id = "w" }, stage)
  eq(mud3d.stats().views, 50, "fifty ships")
  eq(mud3d.stats().models, 2, "two models")
  e.run()
  local s = mud3d.stats()
  eq(s.draws, 10, "five headings of two models")
  local shown = {}
  for i, v in ipairs(ships) do shown[i] = layer(e, v) end
  ok(shown[50] ~= nil, "all drawn")
  e.patched = {}
  stage:pan(120, -40)
  local keys = {}
  for k in pairs(e.patched) do keys[#keys + 1] = k end
  eq(table.concat(keys, " "), "s.viewBox", "a pan sends one thing")
  e.patched = {}
  cairn.batch(function()
    for i, v in ipairs(ships) do v:move(i * 7, i * 11) end
  end)
  keys = {}
  for k, count in pairs(e.patched) do keys[#keys + 1] = k .. " " .. count end
  eq(table.concat(keys, " "), "s.boxes 1", "fifty moves send the places once")
  cairn.batch(function()
    for _, v in ipairs(ships) do v:resize(90) end
  end)
  local after = mud3d.stats()
  eq(after.draws, s.draws, "a pan, fifty moves and fifty resizes draw nothing")
  eq(after.queued, 0, "and queue nothing")
  eq(after.hits, s.hits, "and look nothing up")
  eq(e.waiting(), 0, "and start no timer")
  for i, v in ipairs(ships) do
    if layer(e, v) ~= shown[i] then ok(false, "ship " .. i .. " kept its picture") break end
  end
  stage:look(0, 0, 300)
  e.run()
  ok(mud3d.stats().draws > s.draws, "zooming in changes the level of detail")
  eq(e.nodes.n1.props.viewBox[3], 640, "to a finer one")
  stage:destroy()
  eq(mud3d.stats().models + mud3d.stats().views + mud3d.stats().frames, 0, "destroying the stage frees all")
end

do -- a model is read in slices: one tick does not read a whole file
  local e, cairn, mud3d = ready()
  cairn.wm:window({ id = "w" }, mud3d.view({ model = "ship.mud3d" }))
  e.tick()
  eq(mud3d.stats().parses, 0, "not read in the first tick")
  local held = mud3d.model("ship.mud3d")
  eq(held:info().faces, 1502, "a script that asks now gets it now")
  e.run()
  eq(mud3d.stats().parses, 1, "and it is not read again")
  eq(mud3d.stats().draws, 1, "the ship is drawn")
  mud3d.release()
end

do -- bad files, missing files, no pictures
  local e, cairn, mud3d = ready()
  local good, err = pcall(mud3d.view, { model = "none.mud3d" })
  ok(not good and err.code == "BAD_MODEL", "a missing file raises")
  cairn.wm:window({ id = "w" }, mud3d.view({ id = "j", model = "junk.mud3d" }))
  e.run()
  ok(e.logs[#e.logs]:find("mud3d: not JSON", 1, true) ~= nil, "a bad file is logged when drawn")
  eq(mud3d.stats().queued, 0, "and dropped")
  e.close("w")
  eq(mud3d.stats().models, 0, "and freed")

  local t = engine({ canvas = false, files = FILES })
  local v = t.cairn.mud3d.view({ model = "box.mud3d" })
  eq(v.widget, "label", "a terminal shows the alternative text")
  t.cairn.wm:window({ id = "w" }, v)
  eq(t.cairn.mud3d.stats().models, 0, "and reads no model")
  ok(not t.cairn.mud3d.available(), "and says it cannot")
end

do -- cairn's scope takes it back
  local e, cairn, mud3d = ready()
  local s = cairn.scope({ name = "guest", contain = false })
  local w = cairn.wm:window({ id = "w" })
  w:add(s:own(mud3d.view({ model = "box.mud3d" })))
  s:own(mud3d.model("ship.mud3d"))
  eq(mud3d.stats().models, 2, "owned by the scope")
  s:release()
  eq(mud3d.stats().models + mud3d.stats().views + mud3d.stats().queued, 0, "release frees them")
  ok(not pcall(s.own, s, mud3d), "a stopped scope takes nothing")
end

print(string.format("cairn mud3d: %d passed, %d failed", passed, failed))
if failed > 0 then error("failures") end
