# mud3d

Source: `src/mud3d.lua`.

## `quantise`

*function*

The drawing a view stands for.

- `spec`: table `heading`, `elevation` (degrees), `size` (width on screen in pixels), `palette`, `damage`
(zone names), and to override what the size chooses `lod` (0 to 3) and `step` (1 to 45 degrees).
- Returns: table `az`, `el`, `lod`, `palette`, `damage` (sorted zone names) and `key`, the part of a cache key
that follows the model's hash.

```lua
function M.quantise(spec)
```

## `View`

*class*

One ship on screen. Make one with `mud3d.view`, or `stage:add`.


```lua
class View
```

### `View:update`

Changes how the ship looks. Only a change of the rounded angle, level of detail, palette or damage draws
anything.

- `changes`: table Any of `heading`, `elevation`, `size`, `palette`, `damage`, `lod`, `step`, `ring`, `depth`.
`false` puts one back to its default. On a stage `size` is in the stage's units.
- Returns: View This view.

```lua
function View:update(changes)
```

### `View:turn`

Turns the ship: `heading` 0 is seen from ahead, 90 from starboard; `elevation` 90 from above.

- Returns: View This view.

```lua
function View:turn(heading, elevation)
```

### `View:move`

Moves a ship on its stage. Nothing is drawn again.

- `x`: number The ship's centre, in the stage's units.
- `y`: number
- Returns: View This view.

```lua
function View:move(x, y)
```

### `View:resize`

Sets the ship's width: on a stage in its units, else in screen pixels. Drawn again only when that crosses
into another level of detail.

- Returns: View This view.

```lua
function View:resize(size)
```

### `View:depth`

Says how near a ship on a stage is: a higher number is drawn over a lower one, and is drawn first when several
wait. Ships of the same depth keep the order they were added in. Nothing is drawn again.

- `depth`: number -1000 to 1000; 0 to begin with.
- Returns: View This view.

```lua
function View:depth(depth)
```

### `View:ring`

Keeps this ship's pictures all round ready, drawn in idle time, so that turning it costs nothing: for the one
ship being looked at. It costs memory and a second or so of idle work, and is dropped by `ring(false)`. A host's
own renderer is not told: it keeps what it keeps.

- `on`: boolean
- Returns: View This view.

```lua
function View:ring(on)
```

### `View:destroy`

Removes the ship and lets go of its model. A destroyed view cannot be shown again.


```lua
function View:destroy()
```

## `available`

*function*

Whether this host can show models: with its own renderer, or as pictures cairn draws.

- Returns: boolean

```lua
function M.available()
```

## `view`

*function*

A ship to put in any window or container.

- `spec`: table `model` (a path, a file's text or a `mud3d.model`), `heading`, `elevation`, `size` (its
width on screen in pixels, which chooses the level of detail; default 320), `palette` (a faction the model
has), `damage` (zone names), `lod`, `step`, `ring`, `read` (as for `mudart.load`), and element props and layout
hints.
- Returns: View The view. Its model is read when it is shown and freed when it is closed.
- Raises: `BAD_MODEL` when the file cannot be read. A file that proves not to be a model is logged when drawn.
- **Degrades:** A label with the alternative text, on a host that cannot show pictures.
```lua
local ship = cairn.mud3d.view({ model = "models/cruiser.mud3d", heading = 40, size = 400 })
window:add(ship)
ship:turn(55)
```

```lua
function M.view(spec)
```

## `Stage`

*class*

A flat space with ships in it. Each ship is a picture of its own, so moving one, or panning them all, only
places pictures that are already drawn. Make one with `mud3d.stage`.


```lua
class Stage
```

### `Stage:backdrop`

A picture behind the ships: a star field, a grid, range rings. Setting, changing and removing it draws no ship.

- `spec`: table|nil `svg` (a whole SVG document) or `png` (a picture file of the package); `x`, `y`, `w`, `h`
in the stage's units (the whole stage), or `fixed = true` to keep it still on screen while the stage pans and
zooms. nil removes it.
- Returns: Stage This stage.
- **Degrades:** Nothing is shown on a host without pictures.

```lua
function Stage:backdrop(spec)
```

### `Stage:add`

Puts a ship on the stage.

- `spec`: table As for `mud3d.view`, with `x` and `y` (its centre) and `size` (its width), in the stage's
units.
- Returns: View The ship.

```lua
function Stage:add(spec)
```

### `Stage:remove`

Takes a ship off the stage.

- Returns: Stage This stage.

```lua
function Stage:remove(view)
```

### `Stage:look`

Shows another part of the stage. A change of `width` is a zoom, which may change ships' level of detail.

- `x`: number The left edge, in the stage's units.
- `y`: number The top edge.
- `width`: number|nil The width shown; the height keeps the stage's proportions.
- Returns: Stage This stage.

```lua
function Stage:look(x, y, width)
```

### `Stage:pan`

Moves what is shown by (`dx`, `dy`). No ship is drawn or placed again.

- Returns: Stage This stage.

```lua
function Stage:pan(dx, dy)
```

### `Stage:screen`

Says how wide the stage now is on screen, in pixels, which chooses the ships' level of detail.

- Returns: Stage This stage.

```lua
function Stage:screen(pixels)
```

### `Stage:destroy`

Removes the stage and every ship on it.


```lua
function Stage:destroy()
```

## `stage`

*function*

A stage for many ships.

- `spec`: table `width` and `height` (its units; default 1000 by 750), `pixels` (its width on screen;
default `width`), `backdrop` (as for `stage:backdrop`), and element props and layout hints.
- Returns: Stage The stage.
```lua
local s = cairn.mud3d.stage({ width = 1000, height = 750 })
window:add(s)
local enemy = s:add({ model = "models/karath-raider.mud3d", x = 300, y = 200, size = 120, heading = 210 })
enemy:move(320, 200) -- nothing is drawn again
s:pan(50, 0)
```

```lua
function M.stage(spec)
```

## `Model`

*class*

A model a script holds on to, so that it stays read while no ship shows it. Make one with `mud3d.model`.


```lua
class Model
```

### `Model:info`

Reads the model now, if it has not been, and tells what is in it.

- Returns: table `name`, `title`, `zones` and `palettes` (sorted names), `faces`, `vertices` and `view`
(`heading`, `elevation` the file suggests).
- Raises: `BAD_MODEL`

```lua
function Model:info()
```

### `Model:ready`

Calls `fn` with what `info` tells once the model has been read, reading it in idle ticks: nothing waits. `fn` gets
nil and the reason for a file that is not a model. A model released first calls nothing.

- `fn`: function `fn(info)` or `fn(nil, message)`.
- Returns: Model This handle.
```lua
cairn.mud3d.model("models/cruiser.mud3d"):ready(function(info) echo(info.title) end)
```

```lua
function Model:ready(fn)
```

### `Model:release`

Lets go. The model and its drawings are freed when no view shows it. Safe to call twice.


```lua
function Model:release()
```

## `model`

*function*

Holds a model. The same content is held once, whatever it is called.

- `source`: string A path or the file's text.
- `opts`: table|nil `read(path)`.
- Returns: Model The handle; give it as `model` to views, and `release` it when done.
- Raises: `BAD_MODEL`
```lua
local cruiser = cairn.mud3d.model("models/cruiser.mud3d")
```

```lua
function M.model(source, opts)
```

## `Preload`

*class*

Models read ahead, held until `release`. Make one with `mud3d.preload`.


```lua
class Preload
```

### `Preload:release`

Stops reading and lets go of every model. Safe to call twice.


```lua
function Preload:release()
```

## `preload`

*function*

Reads models before they are needed, in idle ticks, so that a ship appears at once and nothing waits: do it at
login for the classes that can turn up. Each file is read, and then parsed a little at a time.

- `sources`: table|string Paths or file contents.
- `opts`: table|nil `read(path)`, and `done(handles, errors)` called when every one is read or refused.
- Returns: Preload Holds the models; `release` it to let them go. `pending` counts those not yet read.
```lua
local fleet = cairn.mud3d.preload({ "models/cruiser.m3b", "models/raider.m3b" })
```

```lua
function M.preload(sources, opts)
```

## `svg`

*function*

The drawing of one view, made now by cairn's own renderer, for a script that shows SVG itself. It is cached
while the model is held. cairn-lua only.

- `spec`: table As for `mud3d.view`.
- Returns: table `svg`, `width`, `height`, `faces` and `key`.
- Raises: `BAD_MODEL`

```lua
function M.svg(spec)
```

## `limit`

*function*

Sets a limit, in bytes, on cached drawings. There is none to begin with.

- `bytes`: number|nil The limit, or nil for none.

```lua
function M.limit(bytes)
```

## `configure`

*function*

Tunes the drawing ticks.

- `opts`: table `budget` (milliseconds of drawing a tick, default 15), `interval` (milliseconds between
ticks, default 50, the shortest a client's timer is), `clock` (a function giving seconds), `paint` (characters of
new pictures a tick hands the client, default 150000), `coarse` (false: no plain first picture) and `ahead` (false:
do not draw the next angle of a turning ship early).

```lua
function M.configure(opts)
```

## `stats`

*function*

What is held and what has been done: `models`, `views`, `frames`, `bytes` (of cached drawings), `queued` (jobs
waiting), and counts since the start of `parses`, `draws` (drawings a ship waited for), `coarse` (plain first
pictures), `ahead` (drawn before they were needed), `hits` (drawings shared from the cache) and `ticks`.


```lua
function M.stats()
```

## `release`

*function*

Frees everything: every view is destroyed, every handle released, the cache emptied and the timer stopped. A
package that stops need not call it: its client removes its windows and timers.


```lua
function M.release()
```
