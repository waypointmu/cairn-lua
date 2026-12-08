-- SPDX-License-Identifier: GPL-3.0-or-later
-- mud3d: 3D models on screen (experimental: .mud3d is not part of any package standard and may change).
--
-- Load once, share everything:
--   * A model is read once for each content, however many ships, windows or paths name it. It is parsed only when
--     first drawn and never changed. Mounted views and `mud3d.model` handles hold it; the last to let go frees it
--     and its drawings.
--   * A view is one ship: angle, size, palette and damage. It holds no geometry.
--   * A drawing is cached by model, rounded angle, level of detail, palette and damage. Views that look the same
--     show the same text. Moving, panning or resizing within a level draws nothing.
--   * Drawing happens in client timer ticks of a bounded length, so many ships never stall input. A view that
--     changes again before its drawing has started gets only the newest.
--
-- Two backends, one set of calls:
--   * a host with its own renderer offers `abi.mud3d` (docs/mud3d.md, "Host ABI"): cairn only calls it. A ship is a
--     `mud3d` node; reading, checking, drawing and sharing are the host's.
--   * otherwise, on a host that shows pictures (abi.canvas), cairn reads and draws the model here, as below.
--
-- Here, sharing is within one copy of cairn: a client gives each package its own, so two packages cannot share a
-- model. Only a host's renderer can share one between packages.

local abi = require("cairn.host")
local core = require("cairn.core")
local element = require("cairn.element")
local errors = require("cairn.errors")
local report = require("cairn.report")
local client = require("cairn.client")
local reader = require("cairn.mud3dmodel")
local draw = require("cairn.mud3ddraw")

local M = {}

local floor, max, min = math.floor, math.max, math.min

local CHUNK = 100 -- faces between two looks at the clock
local READ = 150 -- items of a model file between two looks at the clock
local PARKED = 8 -- files read for views not yet shown, kept so that they are not read again

local entries = {} -- hash -> { hash, text, model, error, refs, paths }; for the host's renderer { hash, source, host, info }
local byPath = {} -- path -> entry, for the entries in use
local parked = {} -- paths of entries nothing holds yet, oldest first, with the entry under each
local frames = {} -- key -> { svg, width, height, faces, bytes, used, hash }
local frameBytes, stamp, limit = 0, 0, nil
local queue, jobs = {}, {} -- drawings wanted, oldest first; and by key
local ticking, running = nil, false
local mounted, handles = {}, {} -- views on screen, model handles not yet released
local counts = { parses = 0, draws = 0, hits = 0, ticks = 0 }

local settings = { budget = 15, interval = 50, clock = os and os.clock or nil }

-- ---------------------------------------------------------------------------------------------
-- Models, shared by content.

local function badModel(why) error(errors.CairnError("BAD_MODEL", why), 0) end

-- The entry for a path, a file's text or a handle: the one in use when there is one, else a new one that holds
-- only the text until something takes it. With a host renderer the host reads the file, so only its name is kept;
-- `here` asks for cairn's own reading whatever the host has.
local function resolve(source, read, here)
  if type(source) == "table" and source._entry then
    if here and source._entry.host then badModel("the host holds this model; give its path or text") end
    return source._entry
  end
  if type(source) ~= "string" then badModel("a model is a path, a file's text or a mud3d.model") end
  if abi.mud3d and not here then
    local name = "host:" .. source
    return entries[name] or { hash = name, source = source, host = true, refs = 0, paths = {} }
  end
  local path, text = nil, source
  if not string.find(source, "^%s*{") then
    if byPath[source] then return byPath[source] end
    if parked[source] then return parked[source] end
    path = source
    local ok, bytes = pcall(read or client.fs.read, path)
    if not ok or type(bytes) ~= "string" then badModel("cannot read " .. path) end
    text = bytes
  end
  if #text > reader.LIMITS.bytes then badModel("the file is too large") end
  local hash = reader.hash(text)
  local entry = entries[hash]
  if entry then
    if path then
      entry.paths[path] = true
      byPath[path] = entry
    end
    return entry
  end
  entry = { hash = hash, text = text, refs = 0, paths = {} }
  if path then
    entry.paths[path] = true
    parked[path] = entry
    parked[#parked + 1] = path
    if #parked > PARKED then parked[table.remove(parked, 1)] = nil end
  end
  return entry
end

local function unpark(entry)
  for i = #parked, 1, -1 do
    local path = parked[i]
    if entry.paths[path] then
      parked[path] = nil
      table.remove(parked, i)
    end
  end
end

-- Raises when the host refuses a model.
local function acquire(entry)
  local shared = entries[entry.hash]
  if not shared then
    if entry.host then
      local ok, info = pcall(abi.mud3d.load, entry.source)
      if not ok then badModel(client.text(type(info) == "table" and info.message or info)) end
      if type(info) ~= "table" or info.id == nil then badModel("the host did not load the model") end
      entry.info = info
    end
    shared = entry
    entries[entry.hash] = entry
  elseif shared ~= entry then
    for path in pairs(entry.paths) do shared.paths[path] = true end
  end
  for path in pairs(shared.paths) do byPath[path] = shared end
  unpark(shared)
  shared.refs = shared.refs + 1
  return shared
end

local function forget(hash)
  for key, f in pairs(frames) do
    if f.hash == hash then
      frames[key] = nil
      frameBytes = frameBytes - f.bytes
    end
  end
end

local function drop(entry)
  entry.refs = entry.refs - 1
  if entry.refs > 0 then return end
  entries[entry.hash] = nil
  for path in pairs(entry.paths) do byPath[path] = nil end
  forget(entry.hash)
  if entry.info then
    pcall(abi.mud3d.unload, entry.info.id)
    entry.info = nil
  end
end

local function finished(entry, ok, result)
  counts.parses = counts.parses + 1
  entry.text, entry.reading = nil, nil
  if not ok then
    entry.error = errors.CairnError("BAD_MODEL", tostring(result))
    error(entry.error, 0)
  end
  entry.model = result
  return result
end

-- Reads a model at once, for a script that asks for it now.
local function parsed(entry)
  if entry.model then return entry.model end
  if entry.error then error(entry.error, 0) end
  return finished(entry, pcall(reader.parse, entry.text))
end

-- Reads some more of a model, so that a large file never holds the client.
local function readMore(entry)
  if entry.error then error(entry.error, 0) end
  local ok, done, model = pcall(function()
    entry.reading = entry.reading or reader.reading(entry.text)
    return entry.reading(READ)
  end)
  if not ok then
    finished(entry, false, done)
  elseif done then
    finished(entry, true, model)
  end
end

-- ---------------------------------------------------------------------------------------------
-- What a view asks for, rounded.

local function finite(v, default)
  v = tonumber(v)
  if v == nil or v ~= v or v > 1e9 or v < -1e9 then return default end
  return v
end

local function isName(v) return type(v) == "string" and #v <= 64 and string.find(v, "^[A-Za-z0-9_%.%-]+$") ~= nil end

--- The drawing a view stands for.
--- @param spec table `heading`, `elevation` (degrees), `size` (width on screen in pixels), `palette`, `damage`
--- (zone names), and to override what the size chooses `lod` (0 to 3) and `step` (1 to 45 degrees).
--- @return table `az`, `el`, `lod`, `palette`, `damage` (sorted zone names) and `key`, the part of a cache key
--- that follows the model's hash.
function M.quantise(spec)
  spec = spec or {}
  local lod = finite(spec.lod, nil)
  if lod then
    lod = max(0, min(3, floor(lod)))
  else
    local size = finite(spec.size, 320)
    lod = 0
    for i = 1, 3 do
      if size >= draw.LEVELS[i].from then lod = i end
    end
  end
  local step = finite(spec.step, nil)
  step = step and max(1, min(45, floor(step))) or draw.LEVELS[lod].turn
  local heading = finite(spec.heading, 35)
  heading = heading - floor(heading / 360) * 360 -- as cairn-js writes it
  local az = floor(heading / step + 0.5) * step
  az = (az - floor(az / 360) * 360) + 0
  local el = floor(max(-90, min(90, finite(spec.elevation, 28))) / step + 0.5) * step
  el = max(-90, min(90, el)) + 0
  local palette = isName(spec.palette) and spec.palette or nil
  local damage, seen = {}, {}
  if type(spec.damage) == "table" then
    for _, zone in ipairs(spec.damage) do
      if isName(zone) and not seen[zone] and #damage < 64 then
        seen[zone] = true
        damage[#damage + 1] = zone
      end
    end
  end
  table.sort(damage)
  return { az = az, el = el, lod = lod, palette = palette, damage = damage,
    key = core.numstr(az) .. "|" .. core.numstr(el) .. "|" .. lod .. "|" .. (palette or "") .. "|" .. table.concat(damage, ",") }
end

local function drawing(q)
  local damage = {}
  for _, zone in ipairs(q.damage) do damage[zone] = true end
  return { az = q.az, el = q.el, lod = q.lod, palette = q.palette, damage = damage }
end

-- ---------------------------------------------------------------------------------------------
-- Drawings, shared by key. No limit unless one is set; then the least recently used go first. A view keeps what
-- it shows whether or not the cache still has it.

local function trim()
  while limit and frameBytes > limit do
    local oldest, key = nil, nil
    for k, f in pairs(frames) do
      if not oldest or f.used < oldest.used then oldest, key = f, k end
    end
    if not oldest then return end
    frames[key] = nil
    frameBytes = frameBytes - oldest.bytes
  end
end

local function touch(f)
  stamp = stamp + 1
  f.used = stamp
end

local function store(key, entry, result)
  local f = { svg = result.svg, width = result.width, height = result.height, faces = result.faces, bytes = #result.svg,
    hash = entry.hash }
  touch(f)
  if entries[entry.hash] then
    frames[key] = f
    frameBytes = frameBytes + f.bytes
    trim()
  end
  return f
end

-- ---------------------------------------------------------------------------------------------
-- The queue.

local function remove(job)
  jobs[job.key] = nil
  for i, j in ipairs(queue) do
    if j == job then
      table.remove(queue, i)
      return
    end
  end
end

local function detach(view)
  local job = view._job
  if not job then return end
  view._job = nil
  for i, v in ipairs(job.waiters) do
    if v == view then
      table.remove(job.waiters, i)
      break
    end
  end
  if #job.waiters == 0 then remove(job) end
end

local function show(view, key, f)
  view._shown = key
  core.batch(function()
    view:_set("viewBox", { 0, 0, f.width, f.height })
    view:_set("layers", { { key = "m", x = 0, y = 0, w = f.width, h = f.height, svg = f.svg } })
  end)
end

local request, schedule

-- One slice of the oldest drawing: reading its model, starting it, or some faces of it.
local function work(job)
  local entry = job.entry
  if not entry.model then
    readMore(entry)
  elseif not job.state then
    job.state = draw.begin(entry.model, job.view)
  elseif draw.step(job.state, CHUNK) then
    local f = store(job.key, entry, draw.result(job.state))
    counts.draws = counts.draws + 1
    remove(job)
    for _, view in ipairs(job.waiters) do
      view._job = nil
      show(view, job.key, f)
      -- It may have turned again while this one, already started, was being finished.
      if view._want ~= job.key then
        view._want = nil
        request(view)
      end
    end
  end
end

local function slice()
  local job = queue[1]
  local ok, err = pcall(work, job)
  if ok then return end
  remove(job)
  for _, view in ipairs(job.waiters) do view._job = nil end
  client.log("error", "cairn.mud3d: " .. client.text(type(err) == "table" and err.message or err))
end

local function tick()
  ticking = nil
  counts.ticks = counts.ticks + 1
  local clock = settings.clock
  local start, spent = clock and clock(), 0
  running = true
  core.batch(function()
    while queue[1] do
      slice()
      if clock then
        spent = (clock() - start) * 1000
      else
        spent = spent + 3
      end
      if spent >= settings.budget then break end
    end
  end)
  running = false
  schedule()
end

schedule = function()
  if ticking ~= nil or running or not queue[1] then return end
  if client.client.can("timers") then
    ticking = client.timer.after(settings.interval, tick)
  else
    running = true
    while queue[1] do slice() end
    running = false
  end
end

-- Brings a mounted view up to date: nothing when its rounded view has not changed.
request = function(view)
  local q = M.quantise(view:_asked())
  local entry = view._entry
  local key = entry.hash .. "|" .. q.key
  if key == view._want then return end
  view._want = key
  if key == view._shown then
    detach(view)
    return
  end
  local f = frames[key]
  if f then
    detach(view)
    counts.hits = counts.hits + 1
    touch(f)
    show(view, key, f)
    return
  end
  -- A drawing already started is finished and shown first, so a ship that never stops turning is still drawn.
  if view._job and view._job.state then return end
  detach(view)
  local job = jobs[key]
  if not job then
    job = { key = key, entry = entry, view = drawing(q), waiters = {} }
    jobs[key] = job
    queue[#queue + 1] = job
  end
  job.waiters[#job.waiters + 1] = view
  view._job = job
  schedule()
end

-- ---------------------------------------------------------------------------------------------
-- Views.

local OWN = { "model", "heading", "elevation", "size", "palette", "damage", "lod", "step", "x", "y", "read" }
local CHANGES = { "heading", "elevation", "size", "palette", "damage", "lod", "step" }

local function backend()
  if abi.mud3d then return "host", "mud3d" end
  if abi.canvas then return "svg", "canvas" end
  return "text", "label"
end

--- One ship on screen. Make one with `mud3d.view`, or `stage:add`.
local View = core.class(element.Element)
M.View = View

function View:_init(spec, stage)
  local kind, widget = backend()
  local entry = resolve(spec.model, spec.read)
  local rest = core.omit(spec, "model", "heading", "elevation", "size", "palette", "damage", "lod", "step", "x", "y", "read")
  rest.alt = rest.alt or (entry.model and entry.model.title) or "3D model"
  if kind == "text" then
    report.reportDegraded("widget", "mud3d", "unsupported_widget")
    rest.text = rest.alt
    rest.alt = nil
  end
  element.Element._init(self, "mud3d", widget, rest)
  self._kind, self._entry, self._stage = kind, entry, stage
  self._look = {}
  for _, k in ipairs(CHANGES) do self._look[k] = spec[k] end
  if stage then
    self._x, self._y = finite(spec.x, 0), finite(spec.y, 0)
    self._across = max(0, finite(spec.size, stage._box[3] / 8))
    self:_set("anchor", self.id)
  end
  if kind == "svg" then
    local level = draw.LEVELS[M.quantise(self:_asked()).lod]
    self:_set("viewBox", { 0, 0, level.width, level.height })
  end
end

--- @internal What is asked for now: on a stage the size on screen follows the stage's scale.
function View:_asked()
  local look, stage = self._look, self._stage
  if not stage then return look end
  local out = core.copy(look)
  out.size = self._across * stage._pixels / stage._box[3]
  return out
end

-- Sends one prop of a `mud3d` node, only when it changes.
local function put(view, prop, value)
  local old = view._props[prop]
  if type(value) == "table" and type(old) == "table" and table.concat(value, ",") == table.concat(old, ",") then return end
  if old ~= value then view:_set(prop, value) end
end

--- @internal
function View:_refresh()
  if not self._held then return end
  if self._kind == "svg" then
    request(self)
  elseif self._kind == "host" then
    -- The host rounds the view and picks the level of detail; cairn passes on what was asked.
    local look = self:_asked()
    local q = M.quantise(look)
    local lod = finite(look.lod, nil)
    local step = finite(look.step, nil)
    core.batch(function()
      put(self, "model", self._entry.info.id)
      put(self, "heading", finite(look.heading, nil))
      put(self, "elevation", finite(look.elevation, nil))
      put(self, "pixels", finite(look.size, 320))
      put(self, "palette", q.palette)
      put(self, "damage", q.damage[1] and q.damage or nil)
      put(self, "lod", lod and q.lod or nil)
      put(self, "step", step and max(1, min(45, floor(step))) or nil)
    end)
  end
end

--- Changes how the ship looks. Only a change of the rounded angle, level of detail, palette or damage draws
--- anything.
--- @param changes table Any of `heading`, `elevation`, `size`, `palette`, `damage`, `lod`, `step`. `false` puts
--- one back to its default. On a stage `size` is in the stage's units.
--- @return View This view.
function View:update(changes)
  for _, k in ipairs(CHANGES) do
    local v = changes[k]
    if v ~= nil then
      if v == false then v = nil end
      if k == "size" and self._stage then
        self._across = max(0, finite(v, self._across))
        self._stage:_place()
      else
        self._look[k] = v
      end
    end
  end
  self:_refresh()
  return self
end

--- Turns the ship: `heading` 0 is seen from ahead, 90 from starboard; `elevation` 90 from above.
--- @return View This view.
function View:turn(heading, elevation)
  return self:update({ heading = heading, elevation = elevation })
end

--- Moves a ship on its stage. Nothing is drawn again.
--- @param x number The ship's centre, in the stage's units.
--- @param y number
--- @return View This view.
function View:move(x, y)
  if not self._stage then error(errors.CairnError("BAD_ARGUMENT", "only a ship on a stage can be moved"), 2) end
  self._x, self._y = finite(x, self._x), finite(y, self._y)
  self._stage:_place()
  return self
end

--- Sets the ship's width: on a stage in its units, else in screen pixels. Drawn again only when that crosses
--- into another level of detail.
--- @return View This view.
function View:resize(size)
  return self:update({ size = size })
end

--- Removes the ship and lets go of its model. A destroyed view cannot be shown again.
function View:destroy()
  self._destroyed = true
  self:dispose()
end

--- @internal
function View:_hold()
  if self._held or self._destroyed or self._kind == "text" then return end
  local ok, entry = pcall(acquire, self._entry)
  if not ok then
    client.log("error", "cairn.mud3d: " .. client.text(type(entry) == "table" and entry.message or entry))
    return
  end
  self._entry = entry
  self._held = true
  mounted[self] = true
  self:_refresh()
end

--- @internal
function View:_mount(tree)
  element.Element._mount(self, tree)
  core.registry[self.id] = self
  self:_hold()
end

--- @internal
function View:_unmount()
  element.Element._unmount(self)
  core.registry[self.id] = nil
  if not self._held then return end
  detach(self)
  self._held, self._want, self._shown = false, nil, nil
  self._props.layers = nil
  self._props.model = nil
  mounted[self] = nil
  drop(self._entry)
end

--- Whether this host can show models: with its own renderer, or as pictures cairn draws.
--- @return boolean
function M.available()
  return abi.mud3d ~= nil or abi.canvas == true
end

--- A ship to put in any window or container.
--- @param spec table `model` (a path, a file's text or a `mud3d.model`), `heading`, `elevation`, `size` (its
--- width on screen in pixels, which chooses the level of detail; default 320), `palette` (a faction the model
--- has), `damage` (zone names), `lod`, `step`, `read` (as for `mudart.load`), and element props and layout hints.
--- @return View The view. Its model is read when it is shown and freed when it is closed.
--- @raise `BAD_MODEL` when the file cannot be read. A file that proves not to be a model is logged when drawn.
--- @degrades A label with the alternative text, on a host that cannot show pictures.
--- @usage local ship = cairn.mud3d.view({ model = "models/cruiser.mud3d", heading = 40, size = 400 })
--- window:add(ship)
--- ship:turn(55)
function M.view(spec)
  return View.new(spec or {})
end

-- ---------------------------------------------------------------------------------------------
-- A stage: many ships, each its own picture at a place.

--- A flat space with ships in it. Each ship is a picture of its own, so moving one, or panning them all, only
--- places pictures that are already drawn. Make one with `mud3d.stage`.
local Stage = core.class(element.Container)
M.Stage = Stage

function Stage:_init(spec)
  local width, height = max(1, finite(spec.width, 1000)), max(1, finite(spec.height, 750))
  local canvas = abi.canvas == true
  element.Container._init(self, "mud3dstage", canvas and "canvas" or "stack", core.omit(spec, "width", "height", "pixels"))
  self._canvas = canvas
  self._box = { 0, 0, width, height }
  self._ratio = height / width
  self._pixels = max(1, finite(spec.pixels, width))
  if canvas then
    self:_set("viewBox", { 0, 0, width, height })
    self:_set("boxes", {})
  else
    self._layout.dir = "col"
  end
end

--- @internal Sends the ships' places, once for all the changes of a turn.
function Stage:_place()
  if not self._canvas or self._placing then return end
  self._placing = true
  core.defer(function()
    self._placing = false
    local boxes = {}
    for _, v in ipairs(self.children) do
      if v._stage == self then
        local w = v._across
        local h = w * 0.75
        boxes[v.id] = { v._x - w / 2, v._y - h / 2, w, h }
      end
    end
    self:_set("boxes", boxes)
  end)
end

--- Puts a ship on the stage.
--- @param spec table As for `mud3d.view`, with `x` and `y` (its centre) and `size` (its width), in the stage's
--- units.
--- @return View The ship.
function Stage:add(spec)
  if core.isa(spec, element.Element) or type(spec) == "string" then return element.Container.add(self, spec) end
  local view = View.new(spec or {}, self)
  element.Container.add(self, view)
  self:_place()
  return view
end

--- Takes a ship off the stage.
--- @return Stage This stage.
function Stage:remove(view)
  element.Container.remove(self, view)
  self:_place()
  return self
end

--- Shows another part of the stage. A change of `width` is a zoom, which may change ships' level of detail.
--- @param x number The left edge, in the stage's units.
--- @param y number The top edge.
--- @param width number|nil The width shown; the height keeps the stage's proportions.
--- @return Stage This stage.
function Stage:look(x, y, width)
  local box = self._box
  local w = max(1e-3, finite(width, box[3]))
  local zoomed = w ~= box[3]
  self._box = { finite(x, box[1]), finite(y, box[2]), w, w * self._ratio }
  core.batch(function()
    if self._canvas then self:_set("viewBox", core.copy(self._box)) end
    if zoomed then
      for _, v in ipairs(self.children) do
        if v._stage == self then v:_refresh() end
      end
    end
  end)
  return self
end

--- Moves what is shown by (`dx`, `dy`). No ship is drawn or placed again.
--- @return Stage This stage.
function Stage:pan(dx, dy)
  return self:look(self._box[1] + finite(dx, 0), self._box[2] + finite(dy, 0))
end

--- Says how wide the stage now is on screen, in pixels, which chooses the ships' level of detail.
--- @return Stage This stage.
function Stage:screen(pixels)
  self._pixels = max(1, finite(pixels, self._pixels))
  core.batch(function()
    for _, v in ipairs(self.children) do
      if v._stage == self then v:_refresh() end
    end
  end)
  return self
end

--- Removes the stage and every ship on it.
function Stage:destroy()
  local ships = {}
  for i, v in ipairs(self.children) do ships[i] = v end
  core.batch(function()
    for _, v in ipairs(ships) do
      if v.destroy then v:destroy() end
    end
  end)
  self:dispose()
end

--- @internal
function Stage:_mount(tree)
  core.registry[self.id] = self
  element.Container._mount(self, tree)
end

--- @internal
function Stage:_unmount()
  element.Container._unmount(self)
  core.registry[self.id] = nil
end

--- A stage for many ships.
--- @param spec table `width` and `height` (its units; default 1000 by 750), `pixels` (its width on screen;
--- default `width`), and element props and layout hints.
--- @return Stage The stage.
--- @usage local s = cairn.mud3d.stage({ width = 1000, height = 750 })
--- window:add(s)
--- local enemy = s:add({ model = "models/karath-raider.mud3d", x = 300, y = 200, size = 120, heading = 210 })
--- enemy:move(320, 200) -- nothing is drawn again
--- s:pan(50, 0)
function M.stage(spec)
  return Stage.new(spec or {})
end

-- ---------------------------------------------------------------------------------------------
-- Models held by a script, and the library's own settings.

--- A model a script holds on to, so that it stays read while no ship shows it. Make one with `mud3d.model`.
local Model = core.class(nil)
M.Model = Model

function Model:_init(entry)
  self._entry = entry
  self.hash = entry.info and entry.info.hash or entry.hash
end

--- Reads the model now, if it has not been, and tells what is in it.
--- @return table `name`, `title`, `zones` and `palettes` (sorted names), `faces`, `vertices` and `view`
--- (`heading`, `elevation` the file suggests).
--- @raise `BAD_MODEL`
function Model:info()
  local entry = self._entry
  if not entry then badModel("the model was released") end
  if entry.host then
    local i = entry.info
    return { name = i.name, title = i.title, zones = core.copy(i.zones or {}), palettes = core.copy(i.palettes or {}),
      faces = i.faces, vertices = i.vertices, view = core.copy(i.view or { heading = 35, elevation = 28 }) }
  end
  local m = parsed(entry)
  return { name = m.name, title = m.title, zones = core.copy(m.zones), palettes = core.copy(m.paletteNames), faces = m.faces,
    vertices = m.vertices, view = { heading = m.view[1], elevation = m.view[2] } }
end

--- Lets go. The model and its drawings are freed when no view shows it. Safe to call twice.
function Model:release()
  local entry = self._entry
  if not entry then return end
  self._entry = nil
  handles[self] = nil
  drop(entry)
end

--- Holds a model. The same content is held once, whatever it is called.
--- @param source string A path or the file's text.
--- @param opts table|nil `read(path)`.
--- @return Model The handle; give it as `model` to views, and `release` it when done.
--- @raise `BAD_MODEL`
--- @usage local cruiser = cairn.mud3d.model("models/cruiser.mud3d")
function M.model(source, opts)
  local handle = Model.new(acquire(resolve(source, opts and opts.read)))
  handles[handle] = true
  return handle
end

--- The drawing of one view, made now by cairn's own renderer, for a script that shows SVG itself. It is cached
--- while the model is held. cairn-lua only.
--- @param spec table As for `mud3d.view`.
--- @return table `svg`, `width`, `height`, `faces` and `key`.
--- @raise `BAD_MODEL`
function M.svg(spec)
  local entry = acquire(resolve(spec.model, spec.read, true))
  local ok, out = pcall(function()
    local q = M.quantise(spec)
    local key = entry.hash .. "|" .. q.key
    local f = frames[key]
    if f then
      counts.hits = counts.hits + 1
      touch(f)
    else
      local state = draw.begin(parsed(entry), drawing(q))
      while not draw.step(state, 1000) do end
      f = store(key, entry, draw.result(state))
      counts.draws = counts.draws + 1
    end
    return { svg = f.svg, width = f.width, height = f.height, faces = f.faces, key = key }
  end)
  drop(entry)
  if not ok then error(out, 0) end
  return out
end

--- Sets a limit, in bytes, on cached drawings. There is none to begin with.
--- @param bytes number|nil The limit, or nil for none.
function M.limit(bytes)
  limit = tonumber(bytes)
  trim()
  if abi.mud3d and abi.mud3d.configure then abi.mud3d.configure({ limit = limit or 0 }) end
end

--- Tunes the drawing ticks.
--- @param opts table `budget` (milliseconds of drawing a tick, default 15), `interval` (milliseconds between
--- ticks, default 50, the shortest a client's timer is) and `clock` (a function giving seconds).
function M.configure(opts)
  settings.budget = max(0, finite(opts.budget, settings.budget))
  settings.interval = max(1, finite(opts.interval, settings.interval))
  if opts.clock then settings.clock = opts.clock end
  if abi.mud3d and abi.mud3d.configure then
    abi.mud3d.configure({ budget = settings.budget, interval = settings.interval })
  end
end

--- What is held and what has been done: `models`, `views`, `frames`, `bytes` (of cached drawings), `queued`, and
--- counts since the start of `parses`, `draws`, `hits` (drawings shared from the cache) and `ticks`.
function M.stats()
  local out = { models = 0, views = 0, frames = 0, bytes = frameBytes, queued = #queue }
  for _ in pairs(entries) do out.models = out.models + 1 end
  for _ in pairs(mounted) do out.views = out.views + 1 end
  for _ in pairs(frames) do out.frames = out.frames + 1 end
  for k, v in pairs(counts) do out[k] = v end
  return out
end

--- Frees everything: every view is destroyed, every handle released, the cache emptied and the timer stopped. A
--- package that stops need not call it: its client removes its windows and timers.
function M.release()
  local views = {}
  for v in pairs(mounted) do views[#views + 1] = v end
  core.batch(function()
    for _, v in ipairs(views) do v:destroy() end
  end)
  local held = {}
  for h in pairs(handles) do held[#held + 1] = h end
  for _, h in ipairs(held) do h:release() end
  if ticking ~= nil then
    client.timer.cancel(ticking)
    ticking = nil
  end
  queue, jobs, frames, parked, frameBytes = {}, {}, {}, {}, 0
end

return M
