# core

Source: `src/core.lua`.

## `flush`

*function*

Sends every queued patch now, one batch per tree.

```lua
cairn.flush()
```

```lua
function M.flush()
```

## `batch`

*function*

Runs `fn`, then sends all the changes it queued as one batch per tree. Nests safely.

- `fn`: function The changes to make.
```lua
cairn.wm:batch(function() a.text = "x"; b.text = "y" end)
```

```lua
function M.batch(fn)
```
