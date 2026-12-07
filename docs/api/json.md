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
- Returns: any The value: a table, string, number, boolean or nil.
- Raises: A string error for text that is not valid JSON.
```lua
local v = cairn.json.decode('{"a":[1,2]}')
```

```lua
function M.decode(s, opts)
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
