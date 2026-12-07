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

Runs `fn`, then sends all the changes it queued as one batch per tree. Nests safely. Work that
was deferred with `cairn.layout`'s helpers (a layout's refresh, art calls after a mount) runs when
the outermost batch ends, in the order it was deferred, before the last flush.

- `fn`: function The changes to make.
```lua
cairn.wm:batch(function() a.text = "x"; b.text = "y" end)
```

```lua
function M.batch(fn)
```
