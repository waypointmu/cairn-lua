-- SPDX-License-Identifier: GPL-3.0-or-later
-- mudart: reads compiled art (<name>.mudart, gmcpkg standard document 14) and works out what to draw.
--
-- Self-contained: it needs only the pure Lua libraries and no other part of cairn, so it can be used, or
-- shipped, on its own. It draws nothing. `frame` turns a document and the changes made to its parts into a
-- list of layers (complete SVG documents or pictures, each with a rectangle), the click areas and the places
-- of the named groups. Whoever shows them needs only to put a picture in a rectangle and report clicks.
-- The exact rules are in docs/mudart.md, and tests/vectors/mudart holds the expected results.

local M = {}

--- Limits on one drawing.
M.MAX_LAYERS, M.MAX_ROWS = 2000, 200

local ATTRS = { fill = true, stroke = true, opacity = true, text = true, x = true, y = true, rotate = true, scale = true,
  visible = true, width = true, height = true }

--- A value as it is written into SVG: numbers as %.14g.
local function text(v)
  if type(v) == "number" then return string.format("%.14g", v) end
  if v == nil then return "" end
  return tostring(v)
end

--- Text made safe to stand inside an SVG element or attribute.
function M.escape(v)
  local s = text(v):gsub("[%z\1-\8\11\12\14-\31]", "")
  return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"):gsub("'", "&#39;"))
end

local function numbers(v, n)
  if type(v) ~= "table" then return false end
  for i = 1, n do
    if type(v[i]) ~= "number" or v[i] ~= v[i] or v[i] > 1e9 or v[i] < -1e9 then return false end
  end
  return true
end

local function fail(why) error("mudart: " .. why, 0) end

--- Reads a document.
--- @param source table|string The decoded table, or its JSON text.
--- @param decode function|nil Reads JSON text; needed for a string.
--- @return table The document, checked, for `frame`.
--- @raise A string starting "mudart:" for anything that is not a compiled drawing.
function M.read(source, decode)
  local doc = source
  if type(source) == "string" then
    if not decode then fail("no JSON reader was given") end
    local ok, result = pcall(decode, source)
    if not ok then fail("not JSON") end
    doc = result
  end
  if type(doc) ~= "table" or doc.format ~= 1 then fail("not a compiled drawing of format 1") end
  if not numbers(doc.viewBox, 4) or doc.viewBox[3] <= 0 or doc.viewBox[4] <= 0 then fail("bad viewBox") end
  if type(doc.layers) ~= "table" or #doc.layers > M.MAX_LAYERS then fail("bad layers") end
  local layers, byId = {}, {}
  for i, l in ipairs(doc.layers) do
    if type(l) ~= "table" or not numbers(l.box, 4) then fail("layer " .. i .. " has no box") end
    if type(l.svg) ~= "string" and type(l.png) ~= "string" then fail("layer " .. i .. " has neither svg nor png") end
    local layer = { index = i, id = type(l.id) == "string" and l.id or nil, box = l.box, svg = type(l.svg) == "string" and l.svg or nil,
      png = type(l.png) == "string" and l.png or nil, slots = type(l.slots) == "table" and l.slots or {},
      origin = numbers(l.origin, 2) and l.origin or nil, transform = numbers(l.transform, 6) and l.transform or nil,
      parent = type(l.parent) == "string" and l.parent or nil, repeated = l["repeat"] == true,
      clip = numbers(l.clip, 4) and l.clip or nil, visible = l.visible ~= false }
    layers[i] = layer
    if layer.id and not byId[layer.id] then byId[layer.id] = layer end
  end
  -- Each layer's enclosing parts, outermost first.
  for _, layer in ipairs(layers) do
    local chain, at = { layer }, layer
    while at.parent do
      local up = byId[at.parent]
      if not up then break end
      if #chain > 16 then fail("parts nested too deeply at " .. tostring(layer.id)) end
      table.insert(chain, 1, up)
      at = up
    end
    layer.chain = chain
    for _, l in ipairs(chain) do
      if l.repeated then layer.template = l break end
    end
  end
  return { viewBox = doc.viewBox, defs = type(doc.defs) == "string" and doc.defs or "", layers = layers, byId = byId }
end

-- Affine matrices { a, b, c, d, e, f }, as SVG writes them.
local IDENTITY = { 1, 0, 0, 1, 0, 0 }
local function times(m, n)
  return { m[1] * n[1] + m[3] * n[2], m[2] * n[1] + m[4] * n[2], m[1] * n[3] + m[3] * n[4], m[2] * n[3] + m[4] * n[4],
    m[1] * n[5] + m[3] * n[6] + m[5], m[2] * n[5] + m[4] * n[6] + m[6] }
end
local function inverse(m)
  local det = m[1] * m[4] - m[2] * m[3]
  if det == 0 then return IDENTITY end
  return { m[4] / det, -m[2] / det, -m[3] / det, m[1] / det,
    (m[3] * m[6] - m[4] * m[5]) / det, (m[2] * m[5] - m[1] * m[6]) / det }
end

local function number(v, default)
  local n = tonumber(v)
  if n == nil or n ~= n or n > 1e9 or n < -1e9 then return default end
  return n
end

local function round(v)
  local r = math.floor(v * 10000 + 0.5) / 10000
  if r == 0 then return 0 end
  return r
end

-- The values of one layer now: its slots, then what `part` set, then what a row set.
local function valuesOf(layer, parts, extra)
  local out, set = {}, {}
  for k, v in pairs(layer.slots) do out[k] = v end
  local function over(t)
    if type(t) ~= "table" then return end
    for k, v in pairs(t) do
      if ATTRS[k] then out[k], set[k] = v, true end
    end
  end
  over(layer.id and parts[layer.id])
  over(extra and layer.id and extra[layer.id])
  return out, set
end

-- Whether a layer shows, its transforms, its opacity, and where its box has moved to.
local function placed(layer, parts, extra)
  local transforms, opacity = {}, 1
  local now, authored = IDENTITY, IDENTITY
  for _, l in ipairs(layer.chain) do
    local v = valuesOf(l, parts, extra)
    local shown = v.visible
    if shown == nil then shown = l.visible end
    if shown == false or shown == "false" or shown == 0 then return nil end
    opacity = opacity * math.max(0, math.min(1, number(v.opacity, 1)))
    local m = l.transform
    if m then
      transforms[#transforms + 1] = "matrix(" .. text(m[1]) .. " " .. text(m[2]) .. " " .. text(m[3]) .. " " .. text(m[4])
        .. " " .. text(m[5]) .. " " .. text(m[6]) .. ")"
      now, authored = times(now, m), times(authored, m)
    end
    local x, y = number(v.x, 0), number(v.y, 0)
    if x ~= 0 or y ~= 0 then
      transforms[#transforms + 1] = "translate(" .. text(x) .. " " .. text(y) .. ")"
      now = times(now, { 1, 0, 0, 1, x, y })
    end
    local turn, scale = number(v.rotate, 0), number(v.scale, 1)
    if turn ~= 0 or scale ~= 1 then
      local o = l.origin
      if not o then
        -- Without one, the centre of the box taken back into the parent's coordinates.
        local back = inverse(authored)
        local cx, cy = l.box[1] + l.box[3] / 2, l.box[2] + l.box[4] / 2
        o = { back[1] * cx + back[3] * cy + back[5], back[2] * cx + back[4] * cy + back[6] }
      end
      local parts_ = { "translate(" .. text(o[1]) .. " " .. text(o[2]) .. ")" }
      now = times(now, { 1, 0, 0, 1, o[1], o[2] })
      if turn ~= 0 then
        parts_[#parts_ + 1] = "rotate(" .. text(turn) .. ")"
        local c, s = math.cos(math.rad(turn)), math.sin(math.rad(turn))
        now = times(now, { c, s, -s, c, 0, 0 })
      end
      if scale ~= 1 then
        parts_[#parts_ + 1] = "scale(" .. text(scale) .. ")"
        now = times(now, { scale, 0, 0, scale, 0, 0 })
      end
      parts_[#parts_ + 1] = "translate(" .. text(-o[1]) .. " " .. text(-o[2]) .. ")"
      now = times(now, { 1, 0, 0, 1, -o[1], -o[2] })
      transforms[#transforms + 1] = table.concat(parts_, " ")
    end
  end
  -- The authored box, moved by the difference between the transforms now and as authored.
  local d = times(now, inverse(authored))
  local b = layer.box
  local xs, ys = {}, {}
  for _, c in ipairs({ { b[1], b[2] }, { b[1] + b[3], b[2] }, { b[1], b[2] + b[4] }, { b[1] + b[3], b[2] + b[4] } }) do
    xs[#xs + 1] = d[1] * c[1] + d[3] * c[2] + d[5]
    ys[#ys + 1] = d[2] * c[1] + d[4] * c[2] + d[6]
  end
  local x1, y1 = math.min(xs[1], xs[2], xs[3], xs[4]), math.min(ys[1], ys[2], ys[3], ys[4])
  local x2, y2 = math.max(xs[1], xs[2], xs[3], xs[4]), math.max(ys[1], ys[2], ys[3], ys[4])
  return {
    transform = table.concat(transforms, " "),
    opacity = opacity,
    box = { round(x1), round(y1), round(x2 - x1), round(y2 - y1) },
  }
end

local function compose(doc, layer, parts, extra, where)
  local rect = layer.clip or doc.viewBox
  if layer.png then
    local b = where.box
    return { png = layer.png, x = b[1], y = b[2], w = b[3], h = b[4] }
  end
  local v, set = valuesOf(layer, parts, extra)
  local used = {}
  local body = layer.svg:gsub("{{([%a_]+)}}", function(name)
    used[name] = true
    return M.escape(v[name])
  end)
  local attrs = ""
  if where.transform ~= "" then attrs = attrs .. ' transform="' .. where.transform .. '"' end
  if where.opacity < 1 then attrs = attrs .. ' opacity="' .. text(round(where.opacity)) .. '"' end
  -- A colour set on a part that has no placeholder for it is inherited by what does not state its own.
  for _, name in ipairs({ "fill", "stroke" }) do
    if set[name] and not used[name] then attrs = attrs .. " " .. name .. '="' .. M.escape(v[name]) .. '"' end
  end
  if attrs ~= "" then body = "<g" .. attrs .. ">" .. body .. "</g>" end
  local view = text(rect[1]) .. " " .. text(rect[2]) .. " " .. text(rect[3]) .. " " .. text(rect[4])
  return {
    svg = '<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="' .. view .. '">'
      .. doc.defs .. body .. "</svg>",
    x = rect[1], y = rect[2], w = rect[3], h = rect[4],
  }
end

local function merge(a, b)
  local out = {}
  for k, v in pairs(a or {}) do out[k] = v end
  for k, v in pairs(b or {}) do out[k] = v end
  return out
end

--- What to draw now.
--- @param doc table From `read`.
--- @param state table|nil `parts` (id to attributes), `rows` (template id to rows `{ key, value, self, parts = {
--- { ref, attrs } }, clickable }`) and `hits` (id to `{ value, name }`, the parts that can be clicked).
--- @return table `viewBox`; `layers` in painting order, each `{ key, x, y, w, h, svg | png }` in drawing units;
--- `hits` in the same order, each `{ ref, key, x, y, w, h, value, name, rows }`; `boxes`, id to `{ x, y, w, h }`.
function M.frame(doc, state)
  state = state or {}
  local parts, rows, hits = state.parts or {}, state.rows or {}, state.hits or {}
  local out = { viewBox = { doc.viewBox[1], doc.viewBox[2], doc.viewBox[3], doc.viewBox[4] }, layers = {}, hits = {}, boxes = {} }

  local function hit(ref, key, where, more)
    local h = { ref = ref, key = key, x = where.box[1], y = where.box[2], w = where.box[3], h = where.box[4] }
    for k, v in pairs(more or {}) do h[k] = v end
    out.hits[#out.hits + 1] = h
  end

  local function draw(layer, extra, suffix, row, template)
    local where = placed(layer, parts, extra)
    if not where then return end
    local item = compose(doc, layer, parts, extra, where)
    item.key = (layer.id or ("#" .. layer.index)) .. suffix
    out.layers[#out.layers + 1] = item
    if layer.id and suffix == "" then out.boxes[layer.id] = where.box end
    local h = layer.id and hits[layer.id]
    if row and layer == template then
      if row.clickable then
        hit(template.id, row.key, where, { value = row.value, rows = template.id, name = h and h.name })
      end
    elseif h then
      hit(layer.id, row and row.key or (h.value ~= nil and h.value or layer.id), where, { name = h.name, rows = row and template.id })
    end
  end

  for _, layer in ipairs(doc.layers) do
    local template = layer.template
    if not template then
      draw(layer, nil, "", nil, nil)
    elseif layer == template then
      -- The template and what is inside it, once for each row.
      local inside = {}
      for _, l in ipairs(doc.layers) do
        if l.template == template then inside[#inside + 1] = l end
      end
      for i, row in ipairs(rows[template.id] or {}) do
        if i > M.MAX_ROWS then break end
        local extra = {}
        extra[template.id] = row.self
        for _, p in ipairs(row.parts or {}) do
          if p.ref then extra[p.ref] = merge(extra[p.ref], p.attrs) end
        end
        local r = { key = row.key ~= nil and row.key or tostring(i - 1), value = row.value, clickable = row.clickable }
        for _, l in ipairs(inside) do draw(l, extra, "@" .. text(r.key), r, template) end
      end
    end
  end
  return out
end

return M
