# layout

Source: `src/layout.lua`.

## `renderTemplate`

*function*

Evaluates a filtered binding or a template (amendment A11) in Lua: the reference semantics, used for action
arguments and as the degrade path of a prop the host cannot evaluate natively.

- `v`: table A compiled value: `{ bind, filters }` or `{ tpl }`.
- `read`: function Reads `(pkg, path)` from the data; nil when missing.
- Returns: string The text.
```lua
cairn.layout.renderTemplate({ tpl = { "SHLD ", { bind = { pkg = "S", path = "p" }, filters = { "%d" } }, "%" } }, function(p, x) return doc[p][x] end)
```

```lua
function M.renderTemplate(v, read)
```

## `templateExpr`

*function*

The native expression of a filtered binding or a template, as `load` binds it: `{ expr, vars }` for
`computed(expr, vars)`, or nil when the host's expression language lacks a function the value needs.

- `v`: table A compiled value: `{ bind, filters }` or `{ tpl }`.
- `funcs`: table|nil The function names of the host's expression language (defaults to the base set).
- `source`: function|nil Maps `(pkg, path)` to a source string; defaults to `gmcp:` for every package.
- Returns: table|nil The expression and its vars, or nil.
```lua
cairn.layout.templateExpr({ bind = { pkg = "Space.Power", path = "w" }, filters = { "si:W" } }, { "si" })
```

```lua
function M.templateExpr(v, funcs, source)
```

## `lookup`

*function*

Reads a dotted path (`warp.factor`, `pools.0.name`) from a document. Array indexes count from 0 in a path, as
in cairn-js, and from 1 in the Lua table.

- `doc`: any The document.
- `path`: string The path; an empty path is the document.
- Returns: any The value, or nil.
```lua
local v = cairn.layout.lookup({ pools = { { name = "a" } } }, "pools.0.name")
```

```lua
function M.lookup(doc, path)
```

## `rowList`

*function*

Rows of an array or an object keyed by id, as `{ key, value }`; an array's key is a row's `name`, else its
0-based index as text, as in cairn-js.

- `v`: any The rows.
- Returns: table A sequence of `{ key = text, value = row }`.

```lua
function M.rowList(v)
```

## `publish`

*function*

Publishes a client-local data package (amendment A1): the document is readable by every layout's
bindings as `{ bind = { pkg, path } }` and by functions in their `data` snapshot. It is never sent to the
game. Every live layout recomputes once, after the current turn (the end of the batch, or at once).

- `pkg`: string The package name. It must not be a package the script subscribes to.
- `doc`: any The whole document; it replaces the previous one.
```lua
cairn.layout.publish("View", { hullText = "HULL 92%" })
```

```lua
function M.publish(pkg, doc)
```

## `ui`

*value*

The client's UI state, the local package `UI` (amendment A1). `set` is what the `set` action of a layout does.


```lua
M.ui = {}
```

### `ui.set`

Sets a value of the `UI` package and republishes it.

- `path`: string A dotted path, such as `cid` or `tab.command`.
- `value`: any The value.
```lua
cairn.layout.ui.set("cid", "11")
```

```lua
function M.ui.set(path, value)
```

### `ui.get`

Reads a value of the `UI` package.

- `path`: string A dotted path.
- Returns: any The value, or nil.

```lua
function M.ui.get(path)
```

### `ui.reset`

Clears the UI state.


```lua
function M.ui.reset()
```

## `Palette`

*class*

The token sets of a layout, chosen by a bound value, and the colours resolved from them. Static tokens
apply under every palette; a palette overrides only the tokens it names. `recolour` is the player's
`alert_recolour`: `"full"` applies the whole set, `"edge"` only the tokens marked as edge tokens, `"off"` none.
Fields: `spec` (the compiled `palettes` entry), `tokens` (the static tokens), `recolour`, `key` (the name
of the palette in force).


```lua
class Palette
```

### `Palette:keys`

The palettes' names.

- Returns: table A sequence of names, sorted.

```lua
function Palette:keys()
```

### `Palette:use`

Chooses a palette by name; an unknown name chooses the default.

- `key`: string The palette name, such as `"red"`.
- Returns: boolean True if the colours changed.

```lua
function Palette:use(key)
```

### `Palette:resolved`

Every token with its colour now.

- Returns: table Token names to colours.

```lua
function Palette:resolved()
```

### `Palette:token`

The colour of one token now.

- `name`: string A token name, such as `color.accent`.
- Returns: string|nil The colour.

```lua
function Palette:token(name)
```

### `Palette:follow`

Registers something that follows a token: `apply` is called now and whenever the colour changes.

- `token`: string The token name.
- `apply`: function Called with the colour.

```lua
function Palette:follow(token, apply)
```

### `Palette.key`

The name of the palette in force.


```lua
Palette._getters.key = function(self) return self._key end
```

## `palette`

*function*

Makes a palette from the compiled `palettes` entry.

- `spec`: table `{ by, default, sets, edge }`.
- `tokens`: table|nil The layout's static tokens.
- Returns: Palette The palette.

```lua
function M.palette(spec, tokens)
```

## `PART_ATTRS`

*value*

The attributes a part takes (version 1).


```lua
M.PART_ATTRS = { "fill", "stroke", "opacity", "text", "x", "y", "rotate", "scale", "scaleX", "scaleY", "skewX", "skewY",
```

## `ArtElement`

*class*

An SVG drawing, a container: its children are placed on the drawing's named groups (a child with an
`anchor` takes that group's bounds). On a host that draws art (`abi.art.available`) its groups can be
recoloured with `part`, repeated with `repeatGroup`, made clickable with `hit` and animated with
`groupEffect`. On a host without art it degrades: it is a plain stack, the drawing is not shown, and each
part, hit and effect is kept and reported once (`feature art`, reason `not_implemented`).
Fields: `native` (true when the host draws the art itself).


```lua
class ArtElement
```

### `ArtElement:part`

Sets attributes of the named group `ref`: `fill`, `stroke`, `opacity`, `text`, `x`, `y`, `rotate`, `scale`,
`visible`, `width`, `height`. The call is remembered, so a part set before the element is mounted is applied
at mount.

- `ref`: string The group's id in the drawing.
- `attrs`: table The attributes to set.
- Returns: ArtElement This element.
- **Degrades:** Kept and reported once; nothing is drawn.

```lua
function ArtElement:part(ref, attrs)
```

### `ArtElement:parts`

The attributes set on a group so far (what `part` remembered).

- `ref`: string|nil The group; omit for all groups.
- Returns: table A copy.

```lua
function ArtElement:parts(ref)
```

### `ArtElement:repeatGroup`

Repeats the group `ref` once per row (the group is the template; it is not drawn itself). Each row
carries its key, its value, the attributes of its clone (`self`), attributes of groups inside the clone
(`parts`), and whether a click on it raises a `hit` event. `repeat` is a Lua keyword: the method is also
reachable as `a["repeat"]`.

- `ref`: string The template group's id.
- `rows`: table `{ { key, value, self, parts = { { ref, attrs } }, clickable } }`.
- Returns: ArtElement This element.
- **Degrades:** Reported once; nothing is drawn.

```lua
function ArtElement:repeatGroup(ref, rows)
```

### `ArtElement:hit`

Makes the group `ref` a clickable region with hover feedback and keyboard operation. The handler gets
the `hit` event: `value` is `{ ref, key, value, x, y }` with the click's position in the drawing's units.
A second call for the same `ref` replaces the first.

- `ref`: string The group's id.
- `opts`: table|nil `hoverFill`, `downScale`, `name` (the accessible name), `key` (the keyboard letter), `value` (the key the hit raises).
- `handler`: function|nil Called on a hit.
- Returns: function A function that removes the region.
- **Degrades:** The handler is kept, `fire` can run it, and `hit` is reported once as not implemented.

```lua
function ArtElement:hit(ref, opts, handler)
```

### `ArtElement:fire`

Runs a hit region's handler as if it was clicked: the way a script (or a keyboard fallback on a host
without art) operates a region.

- `ref`: string The group's id.
- `extra`: table|nil Extra fields of the event value, such as `x` and `y`.

```lua
function ArtElement:fire(ref, extra)
```

### `ArtElement:groupEffect`

Plays a standard effect on the group `ref` (`pulse`, `blink`, ...). Named `groupEffect` because `effect`
plays an effect on the element itself.

- `ref`: string The group's id.
- `name`: string One of the six standard effects.
- `opts`: table|nil `period` in milliseconds.
- Returns: function A function that stops the effect.
On a compiled drawing the effect is an animation of the part's opacity.
- **Degrades:** Reported once on a host that draws no art; nothing plays.

```lua
function ArtElement:groupEffect(ref, name, opts)
```

### `ArtElement:setState`

Sets one of the drawing's own states (compiled art, `states`): all its changes at once. States apply over
what `part` set, in the order they were set; a layer whose picture does not change is not drawn again.

- `name`: string The state.
- `on`: boolean|nil False clears it instead.
- Returns: ArtElement This element.
- **Degrades:** Reported once on a drawing cairn does not draw itself.

```lua
function ArtElement:setState(name, on)
```

### `ArtElement:clearState`

Clears a state.

- `name`: string The state.
- Returns: ArtElement This element.

```lua
function ArtElement:clearState(name)
```

### `ArtElement:states`

The states that are set, in the order they were set.

- Returns: table The names.

```lua
function ArtElement:states()
```

### `ArtElement:play`

Runs one of the drawing's own animations (compiled art, `animations`) from its start. One that does not
repeat stays on its last key until `stop`. A host with its own reader of compiled art runs it; elsewhere it
moves on the client's timers, and on a client without timers it is shown on its last key.

- `id`: string The animation.
- Returns: function A function that stops it.
- **Degrades:** Reported once on a drawing cairn does not draw itself.

```lua
function ArtElement:play(id)
```

### `ArtElement:stop`

Stops an animation; what it moved goes back to what it was. A tween stopped this way leaves the part
where it started. Handles waiting on it are done.

- `id`: string|nil The animation; omit to stop all.
- Returns: ArtElement This element.

```lua
function ArtElement:stop(id)
```

### `ArtElement:define`

Makes an animation of the drawing, in the form a compiled file declares them. `play`, `run` and `stop`
take its id; one with the id of a declared animation takes its place. At most 64 per drawing, with the
tweens and effects running, and 256 keys each.

- `spec`: table `id`, `target` (a part, or `tag:<name>`), `slot`, `keys` (`{ { ms, value }, ... }` in time
order; `{ ms }` alone is the part's own value), `ease`, `loop` (or `["repeat"]`) true to run for ever, and
`start` (`"load"` to start now, `"click"` to start when its target is clicked).
- Returns: string The id.
- Raises: `BAD_ART` for a definition that is not one, `LIMIT_EXCEEDED` beyond the limits.
- **Degrades:** Reported once on a drawing cairn does not draw itself.
```lua
a:define({ id = "spin", target = "tag:fan", slot = "rotate", keys = { { 0, 0 }, { 800, 360 } }, loop = true })
```

```lua
function ArtElement:define(spec)
```

### `ArtElement:undefine`

Removes an animation made with `define`.

- `id`: string The animation.
- Returns: ArtElement This element.

```lua
function ArtElement:undefine(id)
```

### `ArtElement:run`

Runs an animation and says when it is over: `play` as a handle, for `cairn.anim.sequence` and `parallel`.

- `id`: string A declared or defined animation.
- `opts`: table|nil `onDone`.
- Returns: AnimHandle The handle.

```lua
function ArtElement:run(id, opts)
```

### `ArtElement:target`

A part of the drawing (a group's id, or `tag:<name>`) as something to animate: it takes `animate` and
`effect` as an element does, and `cairn.anim.tween` and `cairn.anim.effect`.

- `ref`: string The part.
- Returns: table The target.
```lua
a:target("needle"):animate({ rotate = 90 }, { ms = 600, ease = "outBack" })
```

```lua
function ArtElement:target(ref)
```

### `ArtElement:dispose`

Removes the drawing, and stops its animations.


```lua
function ArtElement:dispose()
```

### `ArtElement:show`

Adds the drawing to a container.

- `target`: Container A window, container or slot.
- Returns: ArtElement This element.

```lua
function ArtElement:show(target)
```

### `ArtElement:remove`

With a child, removes that child, as any container does; with none, removes the drawing itself.

- `child`: Element|nil A child, or nil.

```lua
function ArtElement:remove(child)
```

## `art`

*function*

Makes an art element.

- `props`: table|nil `src`, `alt`, and layout hints.
- Returns: ArtElement The element.

```lua
function M.art(props)
```

## `hit`

*function*

Makes a hit region on an art element: sugar for `artElement:hit`.

- `a`: ArtElement The art element.
- `ref`: string The group's id.
- `opts`: table|nil See `ArtElement:hit`.
- `handler`: function|nil Called on a hit.
- Returns: function A function that removes the region.

```lua
function M.hit(a, ref, opts, handler)
```

## `mudart`

*value*

Compiled art: `load`, `show`, and on what they return `part` (a group, or `tag:<name>` for every layer with
that tag), `repeatGroup` (also `["repeat"]`), `hit`, `setState`, `clearState`, `states`, `play`, `stop`,
`show` and `remove`.


```lua
M.mudart = {}
```

### `mudart.load`

Loads a drawing.

- `source`: string|table The path of a `.mudart` file, its JSON text, or the decoded table.
- `opts`: table|nil `read(path)` (default `cairn.fs.read`, which for a contained package reads its own
files), `alt`, `id` and layout hints.
- Returns: ArtElement The drawing, not yet shown.
- Raises: `BAD_ART` when it cannot be read.
- **Degrades:** On a host that draws neither art nor pictures: an empty element, and its changes are reported.
```lua
local a = cairn.mudart.load("art/bridge.mudart"):show(window)
```

```lua
function M.mudart.load(source, opts)
```

### `mudart.show`

Loads a drawing, if it is not one already, and adds it to a container.

- `source`: ArtElement|string|table As for `load`, or a loaded drawing.
- `target`: Container A window, container or slot.
- `opts`: table|nil As for `load`.
- Returns: ArtElement The drawing.

```lua
function M.mudart.show(source, target, opts)
```

## `SvgElement`

*class*

A script's own SVG on screen, made with `cairn.svg`.


```lua
class SvgElement
```

### `SvgElement:update`

Shows other SVG text in place of the old.

- `svg`: string A whole SVG document.
- Returns: SvgElement This element.

```lua
function SvgElement:update(svg)
```

## `svg`

*function*

A picture made of SVG text the script has, kept in proportion.

- `props`: string|table The SVG, or `{ svg = ..., alt = ..., ... }` with layout hints.
- Returns: SvgElement The element; `update(svg)` changes it.
- **Degrades:** A label with the alternative text, on a host that cannot show SVG text.

```lua
function M.svg(props)
```

## `Slot`

*class*

A place in a chrome layout where another layout is drawn (`<slot region>`). `fill` puts a layout's root
inside; `clear` empties it. Fields: `region` (the region this slot shows, `"main"` unless the layout says
otherwise) and `content` (the layout drawn in it, or nil).


```lua
class Slot
```

### `Slot:fill`

Draws a layout inside the slot, replacing what was there.

- `l`: Layout|nil The layout, or nil to empty the slot.
- Returns: Slot This slot.

```lua
function Slot:fill(l)
```

### `Slot.content`

The layout drawn in the slot, or nil.


```lua
Slot._getters.content = function(self) return self._filled end
```

### `Slot.fill`

Draws a layout in the slot: the method `Slot:fill`. Every element has a `fill` colour property, whose getter
would hide the method on a slot; a slot has no colour of its own, so the getter answers with the method.


```lua
Slot._getters.fill = function() return Slot.fill end
```

## `slot`

*function*

Makes a slot.

- `props`: table|nil `region` and layout hints.
- Returns: Slot The slot.

```lua
function M.slot(props)
```

## `defineWidget`

*function*

Registers a package-drawn widget: SVG art with named parts driven by the instance's props, by rows and by
functions. A layout node whose widget name is `def.id` is then drawn from it; on a host without art it is
drawn as the first of `def.fallback` that cairn can draw.

- `def`: table The definition (see docs/layout.md for its fields).
- Raises: `BAD_WIDGET_DEF` when the definition has no id.

```lua
function M.defineWidget(def)
```

## `widgetDefs`

*function*

The registered widget definitions' ids.

- Returns: table The ids, in registration order.

```lua
function M.widgetDefs()
```

## `defineWidgets`

*function*

Registers every definition of a widget-definitions file: its compiled form (`{ kind = "widget-defs", defs }`),
its JSON text, or its XML (parsed in script).

- `src`: table|string The compiled table, its JSON text, or the XML text.
- Returns: table The ids registered.

```lua
function M.defineWidgets(src)
```

## `Layout`

*class*

A loaded layout: the element tree built from a compiled layout, with its bindings, actions, palette, art
and widgets live. Call `refresh` after data changes (or let `watch` do it). Fields: `id`, `root` (the root
element; add it to a window or a slot with `mount`), `reads` (the packages the layout reads), `source` (where
the compiled layout came from: `"native"`, `"compiled"` or `"parsed"`) and `shown` (the view in the slot).


```lua
class Layout
```

### `Layout:snapshot`

The snapshot a function receives: `data[pkg]` is the current document of any package, local or wire. The
packages the layout names are listed up front; any other package is read when the function asks for it.

- Returns: table The snapshot.

```lua
function Layout:snapshot()
```

### `Layout:resolve`

Resolves a compiled value now.

- `v`: any The value: a fixed value or a value table.
- `ctx`: table|nil `{ event, prop, row, key, index, ref }`; the event of an action, or a widget part's context.
- Returns: any The value.

```lua
function Layout:resolve(v, ctx)
```

### `Layout:event`

Runs an element's event programmatically: the same path a host event takes. For scripts, tests, and a
keyboard fallback on a host without hit regions.

- `node`: string The node's id as written in the layout (`hull`), or its path (`0.1`).
- `name`: string The event name.
- `payload`: table|nil `{ key, value, x, y }`.

```lua
function Layout:event(node, name, payload)
```

### `Layout:element`

Finds an element of the layout by the id written in the layout.

- `id`: string The node id.
- Returns: Element|nil The element.

```lua
function Layout:element(id)
```

### `Layout:refresh`

Recomputes everything that depends on data: the palette, colours that follow tokens, the values of
`{ fn }` bindings, package-drawn widgets and effects. It runs once per call; script data changes should call it
once per turn (`watch` does). Values are written only when they changed.

- Returns: Layout This layout.

```lua
function Layout:refresh()
```

### `Layout:watch`

Subscribes the layout to a script's data events: every package the layout reads, and every local one,
refreshes it. Returns a function that removes the subscriptions.

- `g`: table|nil The script's `gnext` object (`gnext:on("data", pkg, fn)`, `gnext:off(handle)`); omitted,
the one the client provides, and nothing is watched where it provides none.
- Returns: function Stops watching.

```lua
function Layout:watch(g)
```

### `Layout:show`

Draws another view in this layout's slot (the slot whose region is `main`) and calls `onShow`. The view
is a layout of `opts.views`; it is loaded once and kept. `Nav:views` is republished with the view marked
active, in the order of `opts.viewOrder` (a list of names; a Lua table has no order, so the default is alphabetical).

- `view`: string The view's name.
- Returns: Layout This layout.

```lua
function Layout:show(view)
```

### `Layout:palette`

The name of the palette in force, or nil if the layout has none.

- Returns: string|nil The palette's name.

```lua
function Layout:palette()
```

### `Layout:mount`

Adds the layout's root to a container (a window or a slot).

- `target`: Container The container.
- Returns: Layout This layout.
- Raises: `TEXTPORT_REQUIRED` for a layout whose screen says `textport="none"` that is not in a slot. On
WaypointMU, which always draws the player's text pane, it is mounted and `TEXTPORT_NONE` is reported.

```lua
function Layout:mount(target)
```

### `Layout:unmount`

Removes the layout's root from its container.

- Returns: Layout This layout.

```lua
function Layout:unmount()
```

### `Layout:destroy`

Stops effects, removes the root and forgets the layout.


```lua
function Layout:destroy()
```

### `Layout.shown`

The name of the view shown in the layout's slot, or nil.


```lua
Layout._getters.shown = function(self) return self._shown end
```

### `Layout.palettes`

The layout's palette object, or nil.


```lua
Layout._getters.palettes = function(self) return self._palette end
```

## `load`

*function*

Builds a layout from its compiled form.

The first screen becomes an element tree: containers (`vbox`, `hbox`, `grid`) become stacks and grids with
their weights, sizes, gaps and padding; widgets are made with cairn's own constructors; bound values are
bound natively (`gmcp:` for wire data, `data:` for local data) or, for `{ fn }`, recomputed by `refresh` and
written to a derived `data:` path; actions become element listeners; a palette, art with parts and hit
regions, package-drawn widgets and slots are wired as described in docs/layout.md.

- `compiled`: table The compiled layout.
- `opts`: table|nil What the layout needs from the script: `data`, `fns`, `send`, `views`, `viewOrder`, `onShow`, `reads`, `themeState`, `recolour`, and `read(path)`, which reads its art files (default `cairn.fs.read`).
- Returns: Layout The loaded layout.
- Raises: `BAD_LAYOUT` for something that is not a compiled layout.
```lua
local l = cairn.layout.load(spec, { fns = { onAlert = onAlert }, views = views })
l:mount(win)
l:watch(gnext)
```

```lua
function M.load(compiled, opts)
```

## `loadSource`

*function*

Loads a layout from whichever form the package has, choosing the cheapest correct one:

1. the host's own parser (`abi.layout.parse`, a proposed ABI entry) if there is XML and the host has one;
2. the compiled form, if both are given and the compiled form's `sourceFnv` equals the FNV-1a of the XML
   (the compiled form is current), or if only the compiled form is given;
3. otherwise the XML is parsed in script (`parseXML`). A compiled form whose hash differs is ignored: the XML
   was edited by hand since it was compiled.

`Layout.source` says which path was taken.

- `src`: table `{ xml, compiled }`; `compiled` may be the table or its JSON text.
- `opts`: table|nil As for `load`.
- Returns: Layout The loaded layout.
- Raises: `BAD_LAYOUT` when neither form is given; `BAD_XML` for malformed XML.

```lua
function M.loadSource(src, opts)
```
