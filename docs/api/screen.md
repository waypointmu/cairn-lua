# screen

Source: `src/screen.lua`.

## `Screen`

*class*

A named arrangement, like a space: an optional frame and a tiling root. Field: `name`.
Property: `frame` (read and write; nil removes it).


```lua
class Screen
```

### `Screen:tile`

Sets the tiling root: windows in a row or a column (the console may be one of them).

- `dir`: string `"row"` or `"column"`.
- `...`: Window The windows, in order.
- Returns: Screen This screen.

```lua
function Screen:tile(dir, ...)
```

### `Screen:dispose`

Removes the screen's frame. The screen and its windows are kept.

```lua
screen:dispose()
```

```lua
function Screen:dispose()
```

### `Screen.frame`

The screen's frame: themed chrome around its panels, or nil. Setting it replaces the frame.


```lua
Screen._getters.frame = function(self) return self._frame end
```

### `Screen.windows`

The windows on this screen, in order. Read-only.


```lua
Screen._getters.windows = function(self)
```
