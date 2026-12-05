# window

Source: `src/window.lua`.

## `Window`

*class*

A window: a container with a surface, z-order and focus, managed by the WindowManager.
Fields: `windowId` (its id in the window manager). Properties: `title`, `surface` (read and
write), `z` (read).


```lua
class Window
```

### `Window:minimise`

Minimises the window.


```lua
function Window:minimise()
```

### `Window:restore`

Restores a minimised or maximised window.


```lua
function Window:restore()
```

### `Window:maximise`

Maximises the window.


```lua
function Window:maximise()
```

### `Window:raise`

Raises the window above the others.


```lua
function Window:raise()
```

### `Window:focus`

Gives the window the focus on a head.

- `head`: string|nil The head, optional.

```lua
function Window:focus(head)
```

### `Window:dockTo`

Docks the window to an edge of its screen.

- `edge`: string `"left"`, `"right"`, `"top"` or `"bottom"`.

```lua
function Window:dockTo(edge)
```

### `Window:float`

Floats the window at a position, or where it is.

- `at`: table|nil The position `{ x = ..., y = ... }`, or nil to float where it is.

```lua
function Window:float(at)
```

### `Window:tabWith`

Puts the window in a tab group with another window.

- `other`: Window The other window.

```lua
function Window:tabWith(other)
```

### `Window:close`

Closes the window.


```lua
function Window:close()
```

### `Window:variants`

Window variants change its surface, dock or size per display.

- `v`: table Variant name to window options.
- Returns: Window This window.

```lua
function Window:variants(v)
```

### `Window.title`

The window's title. Setting it changes the title bar.


```lua
Window._getters.title = function(self) return self:_info().title end
```

### `Window.surface`

The window's surface: tile, dock, float, tab, overlay, fullscreen or window.


```lua
Window._getters.surface = function(self) return self:_info().surface end
```

### `Window.z`

The window's stacking order. Read-only.


```lua
Window._getters.z = function(self) return self:_info().z end
```
