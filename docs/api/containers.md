# containers

Source: `src/containers.lua`.

## `Stack`

*function*

A stack: children in a column, or in a row with `dir = "row"`.

- `props`: table|nil Layout and style props, plus `dir`.
- `...`: Element|string|nil The children.
- Returns: Container The container.

```lua
function M.Stack(props, ...)
```

## `Canvas`

*function*

Pictures at places (docs/mudart.md, "The canvas"): `viewBox` and `layers`, each `{ key, x, y, w, h, svg | png }`,
with click areas (`hits`, which raise "hit") and boxes for anchored children. Change any of them with `set`; a
layer that keeps its `key` and picture is only moved.

- `props`: table|nil `viewBox`, `layers`, `hits`, `boxes`, `alt`, and layout and style props.
- `...`: Element|nil Children; one whose layout has `anchor = id` fills `boxes[id]`.
- Returns: Container The canvas.
- **Degrades:** Its alternative text, on a host without pictures.
```lua
local c = cairn.Canvas({ viewBox = { 0, 0, 100, 100 }, alt = "plot" })
window:add(c)
c:set({ layers = { { key = "dot", x = 10, y = 10, w = 20, h = 20, svg = svg } } })
```

```lua
function M.Canvas(props, ...)
```

## `Grid`

*function*

A grid: children flow into columns.

- `props`: table|nil Layout and style props, plus `cols` (a count, or a template string).
- `...`: Element|string|nil The children.
- Returns: Container The container.

```lua
function M.Grid(props, ...)
```

## `Split`

*function*

Two children side by side or stacked, with a divider between them.

- `props`: table Props, including `dir` (`"row"` or `"column"`).
- `a`: Element|string|nil The first child.
- `b`: Element|string|nil The second child.
- Returns: Container The container.

```lua
function M.Split(props, a, b)
```

## `Tabs`

*function*

Pages of which one is shown at a time.

- `props`: table|nil Props.
- `...`: Element|string|nil The pages, in order.
- Returns: Container The container.

```lua
function M.Tabs(props, ...)
```

## `Frame`

*function*

Themed chrome around a screen: LCARS elbows, bands and nav pills, or a plain border. Strings in
top and bottom are templates: {name} reads the frame's vars (bind("vars", ...)).

- `props`: table|nil Props.
- `...`: Element|string|nil The children.
- Returns: Container The frame.

```lua
function M.Frame(props, ...)
```
