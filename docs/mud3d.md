# cairn.mud3d: 3D models (experimental)

Ships and other solids, seen from any angle, drawn as flat vector pictures. **`.mud3d` is not part of any package
standard**; the format, these calls and the host ABI below may change.

```lua
local cairn = require("cairn")
local m3 = cairn.mud3d

-- one ship in a window
local ship = m3.view({ model = "models/cruiser.mud3d", heading = 40, elevation = 20, size = 420 })
cairn.wm:window({ id = "target", title = "Target" }, ship)
ship:turn(55)
ship:update({ damage = { "port_nacelle" }, palette = "karath" })

-- many ships, each a picture of its own at a place
local stage = m3.stage({ width = 1000, height = 750, pixels = 800 })
cairn.wm:window({ id = "tactical" }, stage)
local raider = stage:add({ model = "models/karath-raider.mud3d", x = 300, y = 200, size = 120, heading = 210 })
cairn.batch(function() raider:move(320, 205) end)  -- places a picture; draws nothing
stage:pan(50, 0)                                    -- sends four numbers
raider:destroy()
```

`require("cairn")` and the calls are the same on every host; cairn-js has the same names.

## What is shared

- A **model** is read once for each content, however many ships, windows or file names use it, and parsed only when
  first drawn. Mounted views and `m3.model(...)` handles hold it; when the last lets go, the model and its drawings
  are freed. Hold a model with a handle to keep it read while no ship shows it.
- A **drawing** is made on demand and cached by model, rounded angle, level of detail, palette and damage set. Ships
  that look the same show the same text. Packages ship models only, never pictures of angles.
- A ship **moves, pans and resizes** without being drawn. It is drawn again only when the rounded angle, level of
  detail, palette or damage changes.
- Sharing is within one copy of cairn. A client gives each package its own copy and sandbox, so **two packages
  cannot share a model**; only a host renderer (below) can.

## Calls

| Call | |
|---|---|
| `view(spec)` | A ship: `model` (path, file text or handle), `heading`, `elevation`, `size` (width on screen in pixels, default 320), `palette`, `damage` (zone names), `lod`, `step`, plus element props and layout hints |
| `view:turn(heading, elevation)`, `view:update(changes)` | `false` puts one back to its default |
| `view:resize(size)`, `view:destroy()` | |
| `stage(spec)` | `width`, `height` (its units, default 1000 by 750), `pixels` (its width on screen) |
| `stage:add(spec)` | A ship with `x`, `y` (centre) and `size` (width) in stage units |
| `view:move(x, y)` | Stage ships only |
| `stage:pan(dx, dy)`, `stage:look(x, y, width)`, `stage:screen(pixels)`, `stage:destroy()` | |
| `model(source)` then `:info()`, `:release()` | `info()` gives name, title, zones, palettes, faces, vertices, view |
| `release()` | Frees every ship, model and drawing and stops the timer |
| `limit(bytes)` | Optional limit on cached drawings; **none by default** |
| `configure({ budget, interval })` | Milliseconds of work a tick (15) and between ticks (50) |
| `stats()`, `available()` | |
| `svg(spec)`, `quantise(spec)` | cairn-lua only: a drawing as text; the rounding rule |

`heading` 0 sees the model from ahead, 90 from starboard; `elevation` 90 is from above. In Lua, wrap several moves
in `cairn.batch` so the places are sent once (cairn-js does this by itself).

Cleanup: closing a window, removing or destroying a ship, and stopping a package all free what is no longer used. A
`cairn.scope` takes charge with `scope:own(view_or_stage_or_model)`; a contained scope's `require("cairn")` needs
nothing.

## Levels of detail (cairn-lua's renderer)

| Level | From (pixels wide) | Angle step | Drawn |
|---|---|---|---|
| 0 | 0 | 15 | flat colours, whole units, no lines |
| 1 | 96 | 10 | flat colours, outline |
| 2 | 200 | 5 | shading, outline and creases |
| 3 | 420 | 5 | everything |

A drawing past 1,000,000 bytes or 15,000 elements is made one level down.

## Work in ticks

Nothing is read or drawn in the caller's turn except one read and hash of each new file. The rest runs in client
timer ticks of `budget` milliseconds: reading a model in steps, then drawing 100 faces at a time. The longest single
step measured is about 30 ms (reading the largest sample model). A drawing not yet started is replaced when its ship
changes again; one already started is finished and shown, so a ship that never stops turning is still drawn. A
client without timers draws at once. Coroutines are not used: on WaypointMU one cannot be carried between timers.

## Model files are untrusted

Checked before use (`src/mud3dmodel.lua`): at most 1 MiB, 20,000 vertices, 12,000 normals and faces, 100,000
corners, 64 sides a face, 24,000 BSP nodes, 512 parts and glows, 64 slots, 16 palettes; every index in range; the
BSP must account for every face; no recursion. The only text from a file that reaches a drawing is a colour that
matched `#rrggbb` (file titles reach only the alternative text). Nothing in a file is run.

## Where it shows

| Host | |
|---|---|
| With a host renderer (`abi.mud3d`) | cairn only calls it; none exists yet |
| WaypointMU client | cairn-lua draws SVG on canvas nodes (verified on the headless engine). cairn-js raises `UNSUPPORTED` |
| Mudlet | cairn-lua draws SVG on its canvas (not tried in Mudlet) |
| A terminal | the alternative text; no model is read |

## Host ABI

What a host implements to draw models itself. WaypointMU would offer it as `wpmu.ui._raw.mud3d`; `hosts/cairn.wpmu.*`
passes it on as `abi.mud3d` when `load` and `unload` are functions. `tests/vectors/mud3d/host.json` is the script
both libraries run against a test double of it.

**`load(source) -> info`**. `source` is a path in the calling package, or the file's text when it starts with `{`.
Returns `{ id, hash, name, title, zones, palettes, faces, vertices, view = { heading, elevation } }`: `id` a string
naming this load, `hash` the content's, `zones` and `palettes` sorted names. Raises (message starting `mud3d:`) for
a file that is missing or is not a model within the limits above; `tests/vectors/mud3d/behaviour.json` lists files
that must be refused. The host keeps **one parsed model for each content across the whole client**, so packages and
windows share it, and counts loads; it may parse lazily if it can still refuse a bad file here.

**`unload(id)`**. Gives up one load. The model and its drawings may be freed when no load of that content is left. An
unknown id does nothing. Everything a package loaded is unloaded when it stops.

**`configure(options)`** (optional). `limit` (bytes of cached drawings, 0 for none), `budget`, `interval`.

**The `mud3d` widget**: one node is one ship. The host adds it to its catalogue (no events needed). Props:

| Prop | | Absent |
|---|---|---|
| `model` | the `id` from `load` | nothing is drawn: show `alt` |
| `heading`, `elevation` | degrees, any number | 35, 28 |
| `pixels` | the width the ship should expect on screen; chooses the level of detail | 320 |
| `palette` | a name; one the model lacks is ignored | the model's own |
| `damage` | sorted zone names; unknown ones are ignored | none |
| `lod` | 0 to 3, overriding `pixels` | |
| `step` | 1 to 45 degrees, overriding the level's step | |
| `alt` | alternative text, and what a terminal shows | |

The host must:

1. Draw each node as its own picture in a 4:3 box fitted into the node. Never put several ships in one picture.
2. Round angle and detail itself (`quantise` is the rule: `behaviour.json` "quantise"), and draw again only when the
   rounded angle, level, palette or damage changes. A change that rounds to the same view costs nothing.
3. Draw on demand, cache by (content hash, rounded view, level, palette, damage) and share between nodes.
4. Keep the previous picture until the new one is ready, off the interface thread, coalescing changes.
5. Move and scale without drawing: ships on a stage are children of a `canvas` node, placed by its `boxes` and each
   child's `layout.anchor`; a pan changes the canvas's `viewBox`. (The canvas does this today; the `mud3d` widget
   only has to fill the box it is given.)
6. Free a node's state when the node is removed.

Not specified: how the picture is made (SVG, a bitmap, the GPU). cairn-lua's renderer and `render.json` are a
reference for what it looks like, not a requirement.
