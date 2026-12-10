# cairn.mud3d: 3D models (experimental)

Ships and other solids, seen from any angle, drawn as flat vector pictures. **Neither `.mud3d` nor `.m3b` is part of
any package standard**; the formats, these calls and the host ABI below may change.

A model has two forms: `.mud3d` (JSON, what a project edits) and `.m3b` (binary, what a package ships: `gmcpkg pack`
compiles one to the other; the format is `gmcpkg/mud3d/FORMAT.md`). Either is accepted everywhere, as a path or as the
file's content, and a path ending `.mud3d` that is not there is looked for as `.m3b`.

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
| `view(spec)` | A ship: `model` (path, file content or handle), `heading`, `elevation`, `size` (width on screen in pixels, default 320), `palette`, `damage` (zone names), `lod`, `step`, `ring`, plus element props and layout hints |
| `view:turn(heading, elevation)`, `view:update(changes)` | `false` puts one back to its default |
| `view:resize(size)`, `view:destroy()` | |
| `view:ring(true)` | Keep the pictures all round this one ship ready (below) |
| `stage(spec)` | `width`, `height` (its units, default 1000 by 750), `pixels` (its width on screen), `backdrop` |
| `stage:add(spec)` | A ship with `x`, `y` (centre) and `size` (width) in stage units |
| `view:move(x, y)` | Stage ships only |
| `view:depth(z)` | -1000 to 1000, default 0: a higher ship is painted over a lower one, and drawn first |
| `stage:backdrop(spec)` | A picture behind the ships: `svg` or `png`, with `x`, `y`, `w`, `h` in stage units (default the whole stage) or `fixed = true` to stay still while the stage pans; nil removes it |
| `stage:pan(dx, dy)`, `stage:look(x, y, width)`, `stage:screen(pixels)`, `stage:destroy()` | |
| `model(source)` then `:info()`, `:ready(fn)`, `:release()` | `info()` reads now and gives name, title, zones, palettes, faces, vertices, view; `ready(fn)` reads in ticks and calls `fn(info)` or `fn(nil, message)` |
| `preload(sources, { read, done })` | Reads models in idle ticks and holds them until `:release()`; `done(handles, errors)` |
| `release()` | Frees every ship, model and drawing and stops the timer |
| `limit(bytes)` | Optional limit on cached drawings; **none by default** |
| `configure({ budget, interval, paint, coarse, ahead })` | Milliseconds of work a tick (15) and between ticks (50); characters of new pictures a tick (150000); no plain first picture; no early next angle |
| `stats()`, `available()` | |
| `svg(spec)`, `quantise(spec)` | cairn-lua only: a drawing as text; the rounding rule |

`heading` 0 sees the model from ahead, 90 from starboard; `elevation` 90 is from above. In Lua, wrap several moves
in `cairn.batch` so the places are sent once (cairn-js does this by itself).

A canvas of a script's own pictures is `cairn.Canvas({ viewBox, layers })`.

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

All of this section is cairn-lua's own renderer; none of it runs on a host with one.

Nothing is read or drawn in the caller's turn except one read and hash of each new file (`preload` does not even do
that). The rest runs in client timer ticks of `budget` milliseconds: reading a model in steps, then drawing 100 faces
at a time. A tick also ends when it has made `paint` characters of new pictures, because the client has to take them
in. A drawing not yet started is replaced when its ship changes again; one already started is finished and shown, so a
ship that never stops turning is still drawn. A client without timers draws at once. Coroutines are not used: on
WaypointMU one cannot be carried between timers.

What is drawn first:

1. Ships showing nothing. At level 2 or 3 they first get a plain picture of the same view (level 0).
2. Ships that have turned or changed.
3. The full picture of ships showing a plain one.
4. The next angle of a ship that has turned twice the same way.
5. The ring of a ship asked for with `ring`.
6. Models read ahead with `preload`.

Within each, the nearest first: a ship with a ring, then by depth, then by size. Work that has waited 20 ticks goes
first whatever is nearer.

**A ring** is for the one ship being looked at: every angle at its elevation (72 pictures at a 5 degree step; give
`step` to have fewer), drawn in idle ticks, widest gaps first. It is expensive. On Mudlet each picture is kept ready
in a hidden label, two pixels to the point, up to 160 MiB for a ship (a 400 pixel wide one fits all 72); angles
beyond that are cached as text and rasterised when turned to.

## Model files are untrusted

Checked before use (`src/mud3dmodel.lua`, both forms; a `.m3b`'s CRC-32 is not computed, as its format allows): at most 1 MiB, 20,000 vertices, 12,000 normals and faces, 100,000
corners, 64 sides a face, 24,000 BSP nodes, 512 parts and glows, 64 slots, 16 palettes; every index in range; the
BSP must account for every face; no recursion. The only text from a file that reaches a drawing is a colour that
matched `#rrggbb` (file titles reach only the alternative text). Nothing in a file is run.

## Where it shows

| Host | |
|---|---|
| With a host renderer (`abi.mud3d`) | cairn only calls it; the WaypointMU client's is in development |
| WaypointMU client without one | cairn-lua draws SVG on canvas nodes (verified on the headless engine). cairn-js raises `UNSUPPORTED` |
| Mudlet | cairn-lua draws SVG on its canvas (tried in Mudlet 5.1.2 on macOS) |
| A terminal | the alternative text; no model is read |

## On Mudlet

Each ship is a canvas of its own, its picture a label with the SVG file as its stylesheet's `border-image`.

- Files are named by picture and size and shared; those no ship shows are kept (400 files, 48 MiB) so that Qt can
  show them again from memory.
- A ship keeps its previous picture, and the next one of a turn, in hidden labels: going there only swaps which is
  seen (a few milliseconds, against tens to rasterise it again).
- Pictures are cut at the stage's edge (negative stylesheet margins; Geyser does not clip).
- A ship resized by up to an eighth keeps its file, stretched.

## Host ABI

What a host implements to draw models itself. WaypointMU would offer it as `wpmu.ui._raw.mud3d`; `hosts/cairn.wpmu.*`
passes it on as `abi.mud3d` when `load` and `unload` are functions. `tests/vectors/mud3d/host.json` is the script
both libraries run against a test double of it.

**`load(source) -> info`**. `source` is a path in the calling package, or the file's content: a `.mud3d`'s text (it
starts with `{`) or a `.m3b`'s bytes (they start `89 4D 33 42`). A path ending `.mud3d` that is not there means the
`.m3b` beside it.
Returns `{ id, hash, name, title, zones, palettes, faces, vertices, view = { heading, elevation } }`: `id` a string
naming this load, `hash` the content's, `zones` and `palettes` sorted names. Raises (message starting `mud3d:`) for
a file that is missing or is not a model within the limits above; `tests/vectors/mud3d/behaviour.json` lists files
that must be refused. The host keeps **one parsed model for each content across the whole client**, so packages and
windows share it, and counts loads; it may parse lazily if it can still refuse a bad file here.

**`unload(id)`**. Gives up one load. The model and its drawings may be freed when no load of that content is left. An
unknown id does nothing. Everything a package loaded is unloaded when it stops.

**`configure(options)`** (optional). `limit` (bytes of cached drawings, 0 for none), `budget`, `interval`. The last
two are for a renderer that works in the script's ticks; another ignores them.

**The `mud3d` widget**: one node is one ship. The host adds it to its catalogue (no events needed). Props:

| Prop | | Absent |
|---|---|---|
| `model` | the `id` from `load` | nothing is drawn: show `alt` |
| `heading`, `elevation` | degrees, any number | 35, 28 |
| `pixels` | the width the ship should expect on screen; chooses the level of detail | 320 |
| `palette` | a name; one the model lacks is ignored | the model's own |
| `damage` | sorted zone names; unknown ones are ignored | none |
| `lod` | 0 to 3 | the host chooses |
| `step` | 1 to 45 degrees angles are rounded to | the host chooses |
| `alt` | alternative text, and what a terminal shows | |

The host must:

1. Draw each node as its own picture in a 4:3 box fitted into the node. Never put several ships in one picture.
2. Round angle and detail itself, and draw again only when the rounded angle, level, palette or damage changes. cairn
   sends `lod` and `step` only when the script set them, and then they are followed (`quantise` is the rule:
   `behaviour.json` "quantise"). Otherwise the choice is the host's: one fast enough draws full detail to the degree,
   which looks better than cairn-lua's own levels and steps.
3. Draw on demand, cache by (content hash, rounded view, level, palette, damage) and share between nodes.
4. Keep the previous picture until the new one is ready, off the interface thread, coalescing changes.
5. Move and scale without drawing: ships on a stage are children of a `canvas` node, placed by its `boxes` and each
   child's `layout.anchor`; a pan changes the canvas's `viewBox`. (The canvas does this today; the `mud3d` widget
   only has to fill the box it is given.)
6. Free a node's state when the node is removed.

When several ships wait, draw the nearest first: the higher depth, then the larger `pixels`.

**The stage's canvas** carries two things more:

- **Depth**: a box may have a fifth number, `{ x, y, w, h, z }`. Children with a higher `z` are painted over those with
  a lower one; without it `z` is 0, and equal ones keep the order of the children. A change of `z` alone draws nothing.
- **Backdrop**: the canvas's own `layers`, below the children, as for any canvas: `{ key = "backdrop", x, y, w, h,
  svg | png }` in stage units. A `fixed` one is sent again with the new rectangle when the stage pans or zooms.

A ring is not part of the ABI: `ring` stays in the script.

Not specified: how the picture is made (SVG, a bitmap, the GPU). cairn-lua's renderer and `render.json` are a
reference for what it looks like, not a requirement.

## `.m3b`, the shipped model (the container)

A package ships a model as one `.m3b` (format: `gmcpkg/mud3de/M3B.md`, reader: `src/m3b.lua`, cairn-js has the same).
It holds the recipe (`.mud3de`), baked views (compiled art), a thumbnail, maps for planets and stars, and a manifest.
The earlier compiled-faces `.m3b` (magic `89 4D 33 42`) is a different, older format and is being retired.
Scripts do not change: the calls above take a `.m3b` as a path or as bytes, and the backend decides how to show it.

### Backends, best first

| Backend | Draws | Detail levels | Where |
|---|---|---|---|
| `host` | the real 3D renderer: the recipe, any angle, damage, palettes, stages | 0 to 3 | a client that offers the ABI (WaypointMU: its Go engine and WebGL) |
| `mesh` | a baked low-detail mesh, any angle, plain Lua or JS | 0 | other clients; JS with WebGL may use more levels when the file carries them |
| `views` | the baked view nearest the angle (`nearest`), with damage as zone layers | none | other clients, and the dependable fallback |
| `text` | `alt` and, where the client can, the thumbnail | none | a model with no view, or a client that shows no picture |

`cairn.mud3d.capabilities()` says which backend is active and how far it goes:
`{ backend = "host" | "mesh" | "views" | "text", max_level = 0..3, angles = "any" | "baked" }`. A script may look and
choose, or simply call: the same calls work on every backend.

### The host replaces the backend wholesale

When the host offers `abi.mud3d`, it supplies **every** backend call (`load`, `unload`, the widget, `configure`), not
some of them, and the library's own backends are not used. The library never mixes: a host that routes to a real
renderer, or a stage drawn on the GPU, looks the same to the script. The library's own backends are for platforms
without the ABI, and they must look like the host's: the shared test vectors hold both to the same results.

### The reader

`m3b.parse(bytes, { decode = json.decode, verify = false, understands = nil })` returns a file. A bad file raises an
error starting `m3b: `.

| Call | |
|---|---|
| `file:info()` | name, title, kind, alt, zones, palettes, slots, counts of views and meshes, thumbnail, minor |
| `file:views()`, `file:view(name)`, `file:nearest(heading, elevation, palette)` | baked views; a view is compiled art (`mudart.read` takes it) |
| `file:recipe()`, `file:thumbnail()`, `file:map(path)` | the recipe text (raises when the file holds none this reader understands), PNG bytes or nil, a map's bytes |
| `file:meshes()`, `file:mesh(level)` | the baked mesh sections, and one decoded: `positions` (x, y, z per vertex, a flat array), `normals` or nil, `slot` and `zone` (0-based indexes into the manifest's `slots` and `zones`), `indices` (three 0-based vertex numbers per triangle), `ramps`, `colours`, `glows`; nil when the file has none of that level |
| `file:plan(caps)`, `m3b.plan_from_header(bytes, caps, opts)` | how the file is drawn: `{ kind, ways = { {style, version, level, count} }, unusable = { {style, feature, since, why} } }` in the order recipe, mesh, views, text; and an error string only when nothing at all can be shown. `caps`: `recipe3d`, `recipe_level`, `mesh`, `mesh_level`, `views`, `text`, `render_api`, `understands`. The second form reads only the first `20 + manifest length` bytes |
| `file:capabilities(caps)` | with the library's own abilities (`m3b.LIBRARY_CAPS`: mesh at level 0, views, text): `{ backend = "mesh" or "views" or "text", max_level, angles = "any" or "baked" or "none" }` |
| `file:check()` | reads every section and mesh as a client would: a stale mesh (made from another recipe), bad counts, a map the recipe names that is missing |
| `file:skipped_sections()` | the optional sections this reader does not understand and passed over |

It checks the header, the manifest checksum, sections' bounds, codecs and sizes, the flags (the low byte is required,
the high byte advisory) and the features the file requires (refused by name when unknown); it accepts any minor
version, ignores unknown manifest and section fields, and skips an unknown optional section. SHA-256 of the file and
sections is checked only with `verify = true` (plain Lua has no fast bit operations, so hashing a large file takes
seconds; the package's signature already vouches for it).
