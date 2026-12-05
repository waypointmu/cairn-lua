# workspace

Source: `src/workspace.lua`.

## `Workspace`

*class*

A full-screen environment with panes, a status line and menus. Methods are called with a colon.
Field: `elements`, the elements of the workspace's panes. Property: `title` (write).


```lua
class Workspace
```

### `Workspace:on`

Subscribes to the workspace's events.

- `ev`: string The event name.
- `fn`: function The listener.
- Returns: function A function that removes the listener.

```lua
function Workspace:on(ev, fn)
```

### `Workspace:find`

Finds an element of the workspace's package by id.

- `id`: string The element's id.
- Returns: Element|nil The element, or nil.

```lua
function Workspace:find(id)
```

### `Workspace:status`

Sets the status line text for a segment.

- `id`: string The segment id.
- `text`: string The text.

```lua
function Workspace:status(id, text)
```

### `Workspace:enable`

Enables or disables a menu command.

- `command`: string The command.
- `on`: boolean Whether it is enabled.

```lua
function Workspace:enable(command, on)
```

### `Workspace:focus`

Gives a pane the focus.

- `pane`: string The pane's id.

```lua
function Workspace:focus(pane)
```

### `Workspace:close`

Closes the workspace.


```lua
function Workspace:close()
```

### `Workspace:prompt`

Asks the player for a line of text. The answer comes to `callback`, which is called once:
with the text, or with nil if the player cancelled.

- `label`: string The question.
- `def`: string|nil The default answer.
- `callback`: function Called with the answer, or nil.

```lua
function Workspace:prompt(label, def, callback)
```

### `Workspace:confirm`

Asks the player to confirm. The answer comes to `callback`, called once with true or false.

- `text`: string The question.
- `callback`: function Called with the answer, a boolean.

```lua
function Workspace:confirm(text, callback)
```

### `Workspace.title`

Sets the workspace's title.

- `t`: string The title.

```lua
Workspace._setters.title = function(self, t)
```

## `workspace`

*function*

Opens a workspace: full screen on WaypointMU (F2 peeks at the game), a window or tab in a GUI.

- `spec`: table `{ id, title, menus, panes, status, }`. `menus` is a list of
`{ label, items = { { label, key, command, sep } } }`; `panes` is a tree of
`{ id, dir, children = {...}, size }` with `element` on each leaf; `status` is a list of
`{ id, text }` or a status bar element.
- Returns: Workspace The workspace.

```lua
function M.workspace(spec)
```
