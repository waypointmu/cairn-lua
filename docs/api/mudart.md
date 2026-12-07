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

## `frame`

*function*

What to draw now.

- `doc`: table From `read`.
- `state`: table|nil `parts` (id to attributes), `rows` (template id to rows `{ key, value, self, parts = {
{ ref, attrs } }, clickable }`) and `hits` (id to `{ value, name }`, the parts that can be clicked).
- Returns: table `viewBox`; `layers` in painting order, each `{ key, x, y, w, h, svg | png }` in drawing units;
`hits` in the same order, each `{ ref, key, x, y, w, h, value, name, rows }`; `boxes`, id to `{ x, y, w, h }`.

```lua
function M.frame(doc, state)
```
