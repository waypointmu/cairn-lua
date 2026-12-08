# json

Source: `src/json.lua`.

## `null`

*value*

The value a JSON null has inside an array.


```lua
M.null = setmetatable({}, { __tostring = function() return "null" end })
```

## `arrayMeta`

*value*

The metatable that marks a table as a JSON array, so that `[]` and `{}` stay different.


```lua
M.arrayMeta = { __jsonarray = true }
```

## `array`

*function*

Marks a table as a JSON array.

- `t`: table|nil The items; a new table when nil.
- Returns: table The same table, marked.

```lua
function M.array(t) return setmetatable(t or {}, M.arrayMeta) end
```

## `isArray`

*function*

Whether a table is encoded as a JSON array: it is marked, or it is a non-empty sequence.

- `t`: table The table.
- Returns: boolean

```lua
function M.isArray(t)
```

## `decode`

*function*

Decodes JSON text.

- `s`: string The JSON text.
- `opts`: table|nil `exact = true` marks every array (see `array`), keeps an object's null as `json.null`,
and refuses numbers that are not integers within 2^53 and keys that repeat, so that re-encoding is faithful.
`ints = true` reads flat arrays of integers in one step, which is many times faster for large number lists
(not with `exact`). `order = {}` is filled with each object's keys in the order they first appear.
- Returns: any The value: a table, string, number, boolean or nil.
- Raises: A string error for text that is not valid JSON.
```lua
local v = cairn.json.decode('{"a":[1,2]}')
```

```lua
function M.decode(s, opts)
```

## `steps`

*function*

Decodes JSON text a little at a time, for a text too large to read in one turn. It takes and refuses what
`decode` does with `ints`; arrays of integers and other single values are read whole.

- `s`: string The JSON text.
- `order`: table|nil Filled with each object's keys in the order they first appear.
- Returns: function `step(units)` reads about `units` values and returns true and the value when the text is done,
else false. It raises a string error for text that is not valid JSON.

```lua
function M.steps(s, order)
```

## `encode`

*function*

Encodes a value in the canonical form of RFC 8785, for integers only.

- `v`: any A table, string, integer, boolean or `json.null`.
- Returns: string The JSON text.
- Raises: A string error for a value that is not an integer, or of another type.
```lua
local text = cairn.json.encode({ b = 1, a = cairn.json.array() }) -- {"a":[],"b":1}
```

```lua
function M.encode(v)
```
