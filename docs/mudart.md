# Compiled art (`.mudart`)

The format is the gmcpkg standard, document 14. `art/<name>.mudart` is what is shipped and loaded; the SVG it
was made from stays with the author.

## Using it

    local a = cairn.mudart.load("art/bridge.mudart"):show(window)   -- or cairn.mudart.show(path, window)
    a:part("alert_edge", { stroke = "#cc2222" })
    a:repeatGroup("blip", { { key = "a", clickable = true, parts = { { ref = "blip_name", attrs = { text = "Kestrel" } } } } })
    a:hit("nav2", { value = "engineering" }, function(e) end)       -- e.value: ref, key, value, x, y
    a:remove()

Layouts and widget definitions name the file in `<art src="art/<name>.mudart"/>`; `anchor` and `ref` are layer
ids. `load` reads with `cairn.fs.read` unless `opts.read` is given (a contained package reads only its own).
`cairn.svg(text)` shows a script's own SVG, and `:update(text)` changes it.

## Who draws

1. A host that draws art itself (`abi.art.available`) gets the `.mudart` path as the `src` of an `art` node and
   the `abi.art.part/repeat/hit` calls. cairn's reader is not used.
2. Otherwise a host with `abi.canvas = true` gets a `canvas` node. Its content is worked out by the host's own
   reader when it has one (`abi.mudart`), else by `src/mudart.lua`. WaypointMU (API version 20) has its own, and
   both readers are held to `tests/vectors/mudart`. See "A host's own reader" below.
3. A terminal that draws character art (`abi.cells`, WaypointMU) gets a `canvas` node with the frame's `cells`,
   `viewBox` and `boxes`, for a drawing that carries grids (`info().cells`). The terminal picks the largest grid
   that fits, puts widgets anchored to a part in that part's cells, and draws the node's other children instead
   when none fits: so a package-drawn widget carries its fallback inside. No grids are used without UTF-8 or with
   fewer than 256 colours.
4. Otherwise the element is a plain stack, a package-drawn widget uses its fallback, and it is reported.

## The 0.2 additions

The standard's document 14 describes the file. What cairn does with it:

- **Tags and slots.** `part("tag:<name>", ...)` and `hit("tag:<name>", ...)` reach every layer with the tag. Slot
  names are free.
- **Order of values**, later ones winning: the layer's `slots`, `part`, a row of `repeatGroup`, states in the order
  they were set, running animations (the standard's order). In each, what names a tag comes before what names the
  layer.
- **States.** `setState(name)`, `clearState(name)`, `states()`.
- **Animations.** `play(id)` and `stop(id)`. Numbers and `#` colours move; anything else holds a key until the
  next. One whose `start` is `"load"` is played when the drawing is first shown, one whose `start` is `"click"`
  when its target is clicked (the reader makes a click area for it); either can be stopped or played again. With a host's own reader the host runs them; otherwise cairn does, 20 frames a second
  on the client's timers, and without timers the last key is shown.
- **What a host draws** is `abi.draws`: nil or `"full"`, `"simple"` (Mudlet) or `"pictures"`. A simple host gets
  `basic`, else `png`, else `svg` bare; path clips, masks, filters and click paths it has to leave out are reported
  once. A click path is passed to a full host as `path` (with `transform`) beside the box; a canvas that knows only
  boxes uses the box.
- **Fonts** listed in a drawing are loaded by a host with its own reader (WaypointMU). Elsewhere (Mudlet) they are
  not, and this is reported once.
- A file is never refused for one of these.

## Animations a script makes

The same calls move a part of a drawing as move an element:

    local needle = a:target("needle")                       -- a group, or "tag:<name>"
    needle:animate({ rotate = 90 }, { ms = 600, ease = "outBack", delay = 100, loop = 1, yoyo = true })
    cairn.anim.effect(needle, "pulse", { ms = 2000 })
    a:define({ id = "spin", target = "tag:fan", slot = "rotate", keys = { { 0, 0 }, { 800, 360 } }, loop = true })
    cairn.anim.sequence(
      function() return needle:animate({ x = 40 }) end,     -- a function starts when its turn comes
      function() return a:run("spin") end)                  -- run is play with a handle

- A tween goes from where the part is to the value given and leaves it there. `loop` counts extra passes (-1 for
  ever), and with `yoyo` every other pass goes back. `ms` is 0 to 5000.
- A key of only a time (`{ ms }`) in `define` is the part's own value.
- Replacing a running tween of the same slot starts from where it is when cairn runs the frames, and from where it
  was going when the host does.
- At most 64 animations (defined, tweens and effects) on a drawing, 256 keys each, 50 loops.
- The host runs them where it reads the drawing (no script per frame); elsewhere cairn does, on its timers.
  Without timers, or on a host that takes no definitions, a tween jumps to its end.
- `stop(id)` leaves the part as it was; a handle's `stop({ finish = true })` leaves it at the end.

## A host's own reader

Optional, `abi.mudart`, both functions or none:

| Function | |
|---|---|
| `info(text)` | `{ viewBox, ids, tags, states, animations = { { id, target, slot, duration, repeat } }, fonts, cells, define }`; raises for what is not a drawing |
| `frame(text, state)` | What `reader.frame` gives for the same `state`, and `fonts` |

In `state.animations`, `{ id, play = n }` is run by the host for as long as it is listed (a new `n` starts it again),
`{ id, at = ms }` is a sample, `{ id }` is the last key and `{ id, stop = true }` is not run. A `"load"` animation
that is not listed runs by itself. Where `info().define` is true, `state.define` is a list of the script's own
animations (`id, target, slot, keys, ease, repeat, start`; a key of only a time is the part's own value). A hit with `play` names the animations a click there starts; cairn plays them. A layer may then carry `anim` and `hidden`; cairn hands
layers and hits to the canvas as they are. `frame.fonts` becomes the canvas's `fonts` prop, once, with the first
drawing. Reduced motion is the host's business. A drawing given to `load` as a table is read by `src/mudart.lua`.

## The reader

`src/mudart.lua` depends on nothing else in cairn and can be split off.

    local doc = reader.read(tableOrJsonText, jsonDecode)
    local frame = reader.frame(doc, { parts = {}, rows = {}, hits = {} })

`tests/vectors/mudart/*.json` hold `mudart` (a document), `state` and `expect` (the frame). Another
implementation passes when it gives the same frames (numbers within 1e-6). `bridge.mudart` there is a
hand-made fixture from the GMCP+ bridge example.

### Rules

- Layers are painted in file order. A layer under a `repeat` layer is painted with it, once per row (at most
  200): the template first, then what is inside it, in file order. Keys are the id (`#<n>` for fixed art), with
  `@<row key>` for rows.
- A layer's values are its `slots`, then what `part` set for its id, then the row's.
- `png_box`, where given, is where the picture goes (moved as `box` is); clicks and `boxes` still use `box`.
- It is hidden when it or any enclosing part is not visible. Opacity is the product along the chain.
- Transforms, for each part from the outermost: `matrix(transform)`, `translate(x y)`,
  `translate(origin) rotate() skewX() skewY() scale() translate(-origin)`; only those that do something, joined
  by a space, on one `<g>`. `scaleX` and `scaleY` multiply with `scale`; `scale` is written with one number when
  both directions are the same, else two. Without `origin`, the centre of `box` taken back through the matrices.
- **A part's `transform` is relative to its dynamic parent's own coordinates** (document 14 does not say; a
  compiler must put into it every fixed transform between the two, the parent's own included).
- `{{name}}` is replaced with the escaped value (`& < > " '`), numbers as `%.14g`. `fill` or `stroke` set on a
  part with no placeholder for it goes on the `<g>`.
- An SVG layer is `<svg xmlns xmlns:xlink viewBox="R">` + `defs` + body, where R is `clip` or else the
  drawing's viewBox, and its rectangle is R. A PNG layer's rectangle is its `png_box` (else its box) as moved.
- `boxes` and `hits` are the authored box moved by the same transforms (the surrounding rectangle), to 4
  decimals. Hits exist for the ids given in `state.hits`, for `clickable` rows and for the targets of `"click"`
  animations, which carry `play`, the ids in file order. Its `ref` is the script's if there is one, else the
  animation's target (the part's id before a tag).

## The canvas (what a host implements)

A node with `widget = "canvas"`, which is also a container. `abi.catalogue().canvas = { "hit" }`.

| Prop | |
|---|---|
| `viewBox` | `{ x, y, width, height }`. The drawing is fitted into the node keeping its proportions, centred |
| `layers` | painted in order; each `{ key, x, y, w, h, svg = <whole SVG document> \| png = <package path> }`, the rectangle in drawing units. The SVG's viewBox is that rectangle |
| `hits` | transparent click areas above the layers; each `{ ref, key, value, name, rows, x, y, w, h, play }`. Later is on top. `name` is a tooltip |
| `boxes` | id to `{ x, y, w, h }`: a child whose layout has `anchor = id` fills that box. A fifth number is depth: a higher one is painted over a lower one (`cairn.mud3d` stages) |
| `fonts` | only from a host's own reader: `{ family, file }`, files in the package |

A click raises the node's `hit` event with value `{ ref, key, value, x, y, repeat = rows }`, `x` and `y` in
drawing units. Children are above layers and click areas; children without an anchor stack over the whole
node. The props arrive with the node and by `set_prop`; keep what has the same `key` and unchanged content.
Removing the node removes everything. For a contained package, show SVG only if `policy.svg(text)` and PNG only
from `policy.file(path)`.

## On Mudlet

Each layer is a label; its SVG is written to a file in `cairn-art` in the profile folder (removed with the
layer) and shown as a `border-image`. Found with Mudlet 5.1.2 on macOS:

- `text-anchor` start, middle and end are honoured.
- `font-family` is honoured only as **one installed name**. A list, `monospace` and `serif` fall back to the
  default font. The host therefore resolves a list to the first installed name (or a stand-in for the generic
  ones) before writing the file. A missing font such as Antonio is replaced by a wider one: leave room.
- `clipPath` is ignored; a rectangular `clip` (layer rectangle and viewBox) clips correctly.
- Layers are cut at the canvas's edge, and at the edges of the canvases it stands on.
- A layer may also say `reuse = true` (its file is shared with layers showing the same picture and kept a while, and
  it is not remade for a change of size of an eighth or less) or `hidden = true` (made ready, not seen). Only the
  Mudlet host knows these (`abi.canvasHidden`).
- Rotation and scale about an origin, inside a `transform` matrix, draw where the reader says.
- Qt rasterises an SVG at the size it states, so the host writes the shown size (twice over) into it.
- Speed (Apple silicon, the 30-layer fixture): load and show about 130 ms; one changed part 0.6 to 0.9 ms of
  Lua; five parts in one batch 1.4 ms; about 16 ms a step with Mudlet repainting between.
- A standard effect on a part (`groupEffect`, a layout's `<animate>`) is an animation of the part's opacity. With a
  host's own reader it is added to the drawing's text and the host runs it; otherwise cairn does, on its timers.
