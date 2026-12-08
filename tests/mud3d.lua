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
    boxes = stage and stage.props.boxes, layers = stage and stage.props.layers }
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
      elseif step["do"] == "depth" then ship:depth(step.z)
      elseif step["do"] == "ring" then ship:ring(step.on)
      elseif step["do"] == "backdrop" then stage:backdrop(step.spec)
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
  ok(mud3d.stats().frames == 2, "the held model keeps its drawings: the plain one and the full one")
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

-- ---------------------------------------------------------------------------------------------
-- The binary form: the same models, compiled by gmcpkg (box.m3b and ship.m3b are its Convert of the two sources),
-- read into the same arrays; and damaged ones refused.

local BOXB, SHIPB = read(V .. "box.m3b"), read(V .. "ship.m3b")

local function difference(a, b, path)
  if type(a) ~= type(b) then return path end
  if type(a) ~= "table" then
    if a ~= b then return path .. " " .. tostring(a) .. " / " .. tostring(b) end
    return nil
  end
  for k, v in pairs(a) do
    local d = difference(v, b[k], path .. "." .. tostring(k))
    if d then return d end
  end
  for k in pairs(b) do
    if a[k] == nil then return path .. "." .. tostring(k) end
  end
end

do
  local e = engine()
  local reader = require("cairn.mud3dmodel")
  eq(difference(reader.parse(BOX), reader.parse(BOXB), "box"), nil, "box.m3b is box.mud3d")
  eq(difference(reader.parse(SHIP), reader.parse(SHIPB), "ship"), nil, "ship.m3b is ship.mud3d")
  local step, slices = reader.reading(SHIPB), 0
  repeat slices = slices + 1 until step(150)
  ok(slices > 20, "read in slices: " .. slices)

  local function le(n, bytes)
    local out = {}
    for i = 1, bytes do
      out[i] = string.char(n % 256)
      n = math.floor(n / 256)
    end
    return table.concat(out)
  end
  local function at(s, i, with) return s:sub(1, i - 1) .. with .. s:sub(i + #with) end
  local function refused(bytes, want, what)
    local good, err = pcall(reader.parse, bytes)
    eq(good and "accepted" or tostring(err), "mud3d: " .. want, what)
  end
  refused(BOXB:sub(1, 5), "not a compiled model", "cut in the magic")
  refused(BOXB:sub(1, 22), "not a compiled model", "cut in the header")
  refused(at(BOXB, 9, le(2, 2)), "not a version 1 model", "another version")
  refused(at(BOXB, 11, le(2, 2)), "unknown flags", "an unknown flag")
  refused(BOXB:sub(1, #BOXB - 1), "the file is cut short", "cut short")
  refused(BOXB .. "\0", "the file is cut short", "longer than it says")
  refused(at(BOXB .. "\0", 13, le(#BOXB - 19, 4)), "the arrays do not match the counts", "more than a model")
  refused(at(BOXB, 21, le(100000, 4)), "the file is cut short", "a head longer than the file")
  refused(at(BOXB, 25, "["), "not JSON", "a head that is not JSON")
  refused(at(BOXB, #BOXB, "\7"), "bad bsp node", "a bad last node")
  -- Every cut and a change to every byte of the small one ends in a model or a refusal of ours.
  local odd = 0
  for i = 1, #BOXB do
    for _, bytes in ipairs({ BOXB:sub(1, i - 1), at(BOXB, i, "\255"), at(BOXB, i, "\0") }) do
      local good, err = pcall(reader.parse, bytes)
      if not good and not (type(err) == "string" and err:find("^mud3d: ")) then odd = odd + 1 end
    end
  end
  eq(odd, 0, "no other error from damaged bytes")

  -- A path, content, and a .mud3d that a package ships compiled.
  local f = engine({ files = { ["ship.m3b"] = SHIPB } })
  local mud3d = f.cairn.mud3d
  eq(mud3d.model("ship.mud3d"):info().faces, 1502, "a .mud3d that is not there is the .m3b")
  eq(mud3d.model(SHIPB):info().faces, 1502, "the bytes themselves")
  eq(mud3d.svg({ model = "ship.m3b", heading = 35, elevation = 25, lod = 0 }).faces, 439, "and it draws as the source does")
  ok(not pcall(mud3d.view, { model = "none.mud3d" }), "neither form: refused")
  mud3d.release()
  local h = engine({ renderer = true })
  h.cairn.mud3d.model(BOXB)
  eq(h.calls[1], "load " .. BOXB, "a host is given the bytes")
  h.cairn.mud3d.release()
end

-- ---------------------------------------------------------------------------------------------
-- What is drawn first, ahead and ready.

do -- a plain picture first, then the full one; nearer ships first
  local e, cairn, mud3d = ready()
  mud3d.configure({ budget = 1000 })
  local far = mud3d.view({ id = "far", model = "box.mud3d", heading = 10, size = 200 })
  local near = mud3d.view({ id = "near", model = "box.mud3d", heading = 100, size = 600 })
  local front = mud3d.view({ id = "front", model = "box.mud3d", heading = 200, size = 200, depth = 5 })
  cairn.wm:window({ id = "w" }, far, near, front)
  local first = {}
  mud3d.configure({ budget = 0 })
  for _ = 1, 200 do
    e.tick()
    for _, v in ipairs({ far, near, front }) do
      if layer(e, v) and not first[v] then
        first[v] = true
        first[#first + 1] = v.id
      end
    end
    if #first == 3 then break end
  end
  eq(table.concat(first, " "), "front near far", "nearest first: depth, then size")
  eq(e.nodes.near.props.viewBox[3], 240, "the first picture is plain")
  eq(mud3d.stats().draws, 0, "no full one until every ship shows something")
  e.run()
  eq(e.nodes.near.props.viewBox[3], 640, "then the full one")
  eq(mud3d.stats().coarse, 3, "three plain")
  eq(mud3d.stats().draws, 3, "three full")
  mud3d.release()
end

do -- a turning ship's next angle is drawn before it is asked for
  local e, cairn, mud3d = ready()
  local v = mud3d.view({ id = "v", model = "box.mud3d", heading = 0, size = 150 })
  cairn.wm:window({ id = "w" }, v)
  e.run()
  v:turn(10)
  e.run()
  eq(mud3d.stats().ahead, 0, "one turn is not yet a turning ship")
  v:turn(20)
  e.run()
  eq(mud3d.stats().ahead, 1, "the next angle is drawn in idle time")
  local draws = mud3d.stats().draws
  v:turn(30)
  eq(mud3d.stats().draws, draws, "and shown at once")
  ok(layer(e, v) == mud3d.svg({ model = "box.mud3d", heading = 30, size = 150 }).svg, "it is the right one")
  mud3d.release()
  eq(mud3d.stats().queued, 0, "and release leaves nothing")
end

do -- hidden layers, on a host that has them: previous, next and a ring wait out of sight
  local e, cairn, mud3d = ready()
  require("cairn.host").canvasHidden = true
  local function shown()
    local seen, hidden = {}, 0
    for _, l in ipairs(e.nodes.v.props.layers) do
      if l.hidden then hidden = hidden + 1 else seen[#seen + 1] = l end
    end
    return seen, hidden
  end
  local v = mud3d.view({ id = "v", model = "box.mud3d", heading = 0, size = 150 })
  cairn.wm:window({ id = "w" }, v)
  e.run()
  local seen, hidden = shown()
  ok(#seen == 1 and hidden == 0 and seen[1].reuse, "one picture, kept as a file")
  local first = seen[1]
  v:turn(90)
  e.run()
  seen, hidden = shown()
  eq(hidden, 1, "the previous one waits")
  v:turn(0)
  seen = shown()
  eq(seen[1].key, first.key, "going back shows the same layer")
  eq(seen[1].svg, first.svg, "with the same picture")

  v:update({ step = 45 })
  v:ring(true)
  e.run()
  seen, hidden = shown()
  eq(#seen, 1, "a ring: one seen")
  ok(hidden >= 7, "and the rest ready: " .. hidden)
  local draws, ahead = mud3d.stats().draws, mud3d.stats().ahead
  local names = {}
  for _, l in ipairs(e.nodes.v.props.layers) do names[l.svg] = l.key end
  for heading = 45, 315, 45 do
    v:turn(heading)
    seen = shown()
    eq(names[seen[1].svg], seen[1].key, "turning a ringed ship swaps layers: " .. heading)
  end
  eq(mud3d.stats().draws + mud3d.stats().ahead, draws + ahead, "and draws nothing")
  v:ring(false)
  seen, hidden = shown()
  ok(hidden <= 2, "no ring, no ring pictures: " .. hidden)
  v:ring(true)
  e.run()
  require("cairn.host").canvasHidden = nil
  mud3d.release()
  eq(e.waiting(), 0, "release stops the ring")
end

do -- a limit too small to keep anything does not make a ring draw for ever
  local e, cairn, mud3d = ready()
  mud3d.limit(1)
  local v = mud3d.view({ model = "box.mud3d", size = 150, ring = true })
  cairn.wm:window({ id = "w" }, v)
  ok(e.run(2000) < 2000, "the ticks end")
  mud3d.limit(nil)
  mud3d.release()
end

do -- models read ahead, nothing waiting for them
  local e, cairn, mud3d = ready()
  local finished
  local group = mud3d.preload({ "box.mud3d", "ship.mud3d", "junk.mud3d", "none.mud3d" }, {
    done = function(handles, errors) finished = { handles = handles, errors = errors } end })
  eq(e.reads, 0, "preload reads nothing in the caller's turn")
  eq(group.pending, 4, "four to do")
  local ticks = e.run()
  ok(ticks > 1, "in ticks: " .. ticks)
  ok(finished ~= nil, "done is called")
  eq(#finished.errors, 2, "a bad file and a missing one are reported")
  eq(group.pending, 0, "nothing left")
  eq(mud3d.stats().models, 3, "held (the bad one too, until released)")
  local parses = mud3d.stats().parses
  local v = mud3d.view({ id = "v", model = "ship.mud3d", size = 150 })
  cairn.wm:window({ id = "w" }, v)
  eq(e.reads, 5, "a preloaded file is not read again")
  e.run()
  eq(mud3d.stats().parses, parses, "or parsed again")
  group:release()
  group:release()
  v:destroy()
  eq(mud3d.stats().models, 0, "released")

  local info
  local m = mud3d.model("box.mud3d")
  m:ready(function(i) info = i end)
  ok(info == nil, "ready waits for the ticks")
  e.run()
  eq(info and info.faces, 13, "then tells")
  m:release()
  local stopped = mud3d.preload({ "ship.mud3d" })
  stopped:release()
  e.run()
  eq(mud3d.stats().models + mud3d.stats().queued, 0, "a preload released early leaves nothing")
end

do -- depth and backdrop on a stage, and a canvas of a script's own
  local e, cairn, mud3d = ready()
  local stage = mud3d.stage({ id = "s", width = 100, height = 75, backdrop = { svg = "<svg/>" } })
  local a = stage:add({ id = "a", model = "box.mud3d", x = 10, y = 10, size = 20 })
  cairn.wm:window({ id = "w" }, stage)
  e.run()
  eq(e.nodes.s.props.layers[1].key, "backdrop", "a backdrop is the canvas's layer")
  eq(e.nodes.s.props.boxes.a[5], nil, "no depth, four numbers")
  local draws = mud3d.stats().draws
  e.patched = {}
  a:depth(3)
  eq(e.nodes.s.props.boxes.a[5], 3, "depth is a fifth number")
  stage:backdrop({ svg = "<svg></svg>", fixed = true })
  stage:pan(5, 0)
  eq(e.nodes.s.props.layers[1].x, 5, "a fixed backdrop stays in view")
  stage:backdrop(nil)
  eq(#e.nodes.s.props.layers, 0, "removed")
  eq(mud3d.stats().draws, draws, "none of it draws a ship")
  eq(e.patched["a.layers"], nil, "or touches one")
  ok(not pcall(stage.backdrop, stage, {}), "a backdrop needs a picture")
  local c = cairn.Canvas({ id = "c", viewBox = { 0, 0, 10, 10 } })
  cairn.wm:window({ id = "w2" }, c)
  c:set({ layers = { { key = "x", x = 0, y = 0, w = 10, h = 10, svg = "<svg/>" } } })
  eq(e.nodes.c.widget, "canvas", "cairn.Canvas is a canvas")
  eq(e.nodes.c.props.layers[1].key, "x", "with the layers it is given")
  mud3d.release()
end

print(string.format("cairn mud3d: %d passed, %d failed", passed, failed))
if failed > 0 then error("failures") end
