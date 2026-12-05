# wm

Source: `src/wm.lua`.

## `WindowManager`

*class*

The WindowManager: one per world, shared by every display. Its methods are called with a colon,
as `cairn.wm:window(opts, ...)`.


```lua
class WindowManager
```

### `WindowManager:setTheme`

Makes a theme current.

- `t`: Theme|string The theme, or its name.

```lua
function WindowManager:setTheme(t)
```

### `WindowManager:screen`

Creates or returns a screen. `build` runs once, when the screen is created.

- `name`: string The screen's name.
- `build`: function|nil Called with the new screen.
- Returns: Screen The screen.

```lua
function WindowManager:screen(name, build)
```

### `WindowManager:show`

Switches the visible screen, for one display or for all.

- `s`: Screen|string The screen, or its name.
- `head`: string|nil The head, optional.

```lua
function WindowManager:show(s, head)
```

### `WindowManager:window`

Opens a window on the current screen.

- `opts`: table The window options (`id`, `title`, `surface`, `size`, ...).
- `...`: Element|string|nil The window's children.
- Returns: Window The window.

```lua
function WindowManager:window(opts, ...)
```

### `WindowManager:find`

Finds an element or window of this package by id.

- `id`: string The id.
- Returns: Element|Window|nil The element or window, or nil.

```lua
function WindowManager:find(id)
```

### `WindowManager:on`

Subscribes to window-manager events and to element events that bubble up. The events are
`window`, `screen`, `focus`, `theme` and `head`.

- `ev`: string The event name.
- `fn`: function The listener, called with the event table.
- Returns: function A function that removes the listener.

```lua
function WindowManager:on(ev, fn)
```

### `WindowManager:batch`

Runs `fn` and sends its changes as one batch now.

- `fn`: function The changes to make.

```lua
function WindowManager:batch(fn)
```

### `WindowManager.console`

The game text: always present, never removable. Read-only.


```lua
WindowManager._getters.console = function(self)
```

### `WindowManager.theme`

The current theme. Read-only.


```lua
WindowManager._getters.theme = function()
```

### `WindowManager.heads`

The display heads, each with its size. Read-only.


```lua
WindowManager._getters.heads = function()
```

### `WindowManager.current`

The current screen. Read-only.


```lua
WindowManager._getters.current = function()
```

## `wm`

*value*

The window manager: one per world, shared by every display.

```lua
cairn.wm:on("theme", function(e) ... end)
```

```lua
M.wm = WindowManager.new()
```
