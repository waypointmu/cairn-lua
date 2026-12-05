# data

Source: `src/data.lua`.

## `Computed`

*class*

A computed value: an expression evaluated natively (never Lua). Build one with `computed`.
Fields: `expr` (the expression text) and `vars` (name to source).


```lua
class Computed
```

## `computed`

*function*

A computed value. Names without a source resolve to the element's own props and the vars of
its frame or ancestors.

- `expr`: string The expression, such as `"hp / maxhp * 100"`.
- `vars`: table|nil Name to source, such as `{ hp = "gmcp:Char.Vitals.hp" }`.
- Returns: Computed The computed value.
```lua
el:bind("value", cairn.computed("hp / maxhp * 100", { hp = "gmcp:Char.Vitals.hp", maxhp = "gmcp:Char.Vitals.maxhp" }))
```

```lua
function M.computed(expr, vars)
```

## `Verb`

*class*

A verb: a command sent as player input when pressed. Fields: `template` and `args`.


```lua
class Verb
```

## `verb`

*function*

Makes a verb, a command sent as typed input when pressed.

- `template`: string The command template, with `{name}` placeholders read when pressed.
- `args`: table|nil Values for the placeholders.
- Returns: Verb The verb.
```lua
local v = cairn.verb("look {id}", { id = 7 })
```

```lua
function M.verb(template, args)
```

## `data`

*value*

Package data, bound with "data:" sources. The namespace `cairn.data`.


```lua
M.data = {}
```

### `data.set`

Writes package data at a path.

- `path`: string The data path, such as `"ops.target"`.
- `v`: any The value to store.
```lua
cairn.data.set("ops.target", 7)
```

```lua
function M.data.set(path, v)
```

### `data.get`

Reads package data at a path.

- `path`: string The data path.
- Returns: any The stored value.
```lua
local t = cairn.data.get("ops.target")
```

```lua
function M.data.get(path)
```
