# mudart

Source: `src/mudart.lua`.

## `escape`

*function*

Text made safe to stand inside an SVG element or attribute.


```lua
function M.escape(v)
```

## `read`

*function*

Reads a document.

- `source`: table|string The decoded table, or its JSON text.
- `decode`: function|nil Reads JSON text; needed for a string.
- Returns: table The document, checked, for `frame`.
- Raises: A string starting "mudart:" for anything that is not a compiled drawing.

```lua
function M.read(source, decode)
```

## `sample`

*function*

The value an animation gives its slot. Numbers and `#` colours move between keys; anything else holds a
key until the next.

- `animation`: table From a document's `animations[id]`.
- `ms`: number|nil Milliseconds since it started; nil is the last key, for what cannot animate.
- `ease`: function|nil `ease(name, f)` for an animation that names an easing; without it, linear.
- Returns: any The value.
- Returns: boolean True once it has finished (never, for one that repeats).

```lua
function M.sample(animation, ms, ease)
```

## `frame`

*function*

What to draw now.

- `doc`: table From `read`.
- `state`: table|nil `parts` (id or `tag:<name>` to slot values), `rows` (template id to rows `{ key, value,
self, parts = { { ref, attrs } }, clickable }`), `hits` (id or `tag:<name>` to `{ value, name }`, the parts
that can be clicked), `states` (names of the document's states, in the order they were set), `animations`
(`{ id, at }`, `at` in milliseconds, nil for the last key, or `{ id, stop = true }`; one that starts on load is
shown without being listed, at its last key), `ease` (see `sample`) and `draws` ("full", the
default, "simple" or "pictures").
- Returns: table `viewBox`; `layers` in painting order, each `{ key, x, y, w, h, svg | png }` in drawing units;
`hits` in the same order, each `{ ref, key, x, y, w, h, value, name, rows }`, with `path` and `transform` where
the click area is a shape and the host draws full SVG, and `play` where a click starts animations; `boxes`, id to `{ x, y, w, h }`; `skipped`, only when
something could not be drawn, the sorted names of what was left out.

```lua
function M.frame(doc, state)
```
