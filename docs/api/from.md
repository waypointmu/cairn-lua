# from

Source: `src/from.lua`.

## `from`

*function*

Builds objects from a plain table tree, such as
`{ window = {...}, children = { { label = {...} } } }`, and returns the root.

- `spec`: table The tree. A `window` key makes a window; a kind key (`stack`, `label`, ...)
makes an element; `children` are the child specs; `bind` maps props to sources.
- Returns: Element|Window The root.
- Raises: A string error for an unknown kind.
```lua
local root = cairn.from({ window = { id = "map", title = "Map" },
  children = { { label = { text = "Hello" } } } })
```

```lua
function M.from(spec)
```
