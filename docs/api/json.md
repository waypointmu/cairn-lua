# json

Source: `src/json.lua`.

## `null`

*value*

The value a JSON null has inside an array.


```lua
M.null = setmetatable({}, { __tostring = function() return "null" end })
```

## `decode`

*function*

Decodes JSON text.

- `s`: string The JSON text.
- Returns: any The value: a table, string, number, boolean or nil.
- Raises: A string error for text that is not valid JSON.
```lua
local v = cairn.json.decode('{"a":[1,2]}')
```

```lua
function M.decode(s)
```
