# widget

Source: `src/widget.lua`.

## `setRegistrar`

*function*

Fills the registration hook (the engine does this): a function that takes the WidgetInfo and returns the manager's
handle (or nothing); nil puts the no-op back.

- `fn`: function|nil The registrar.

```lua
function M.setRegistrar(fn)
```

## `header`

*function*

The `-- @widget {json}` line to put at the top of a script so the widget manager takes its name, icon, dock and
suggestion rules from it (the manager's header route).

- `info`: table A WidgetInfo, or the options of a widget (`title`, `icon`, `dock`, `rules`).
- Returns: string The line, without a newline.

```lua
function M.header(info)
```

## `log`

*value*

Real widgets in a few lines: `log`, `text`, `bars`, `list`, `buttons` and `fromLayout` each build the layout, open a
window, wire the sources and own the lifecycle (the same id again replaces the widget and its listeners).

```lua
cairn.widget.log{ id = "ooc", title = "OOC", dock = "right", match = "^%[OOC%]" }
```

```lua
M.log = make("log")
```

## `text`

*value*

One block of text; `w:set(text)`.


```lua
M.text = make("text")
```

## `bars`

*value*

Gauges; `w:set("hp", 420, 500)`.


```lua
M.bars = make("bars")
```

## `buttons`

*value*

Buttons that send a command: `items = { {label = "Look", send = "look"} }`.


```lua
M.buttons = make("buttons")
```

## `fromLayout`

*value*

The declarative route: layout XML (or `compiled`) with `{@Name:path}` bindings, under the same lifecycle.


```lua
M.fromLayout = make("layout")
```

## `all`

*function*

The widgets this script made, as WidgetInfo.

- Returns: table A list of WidgetInfo.

```lua
function M.all()
```

## `list`

*function*

With options: rows, with optional columns and a click action (`{id, title, dock, columns, send, ...}`), a widget.
With no argument: the widgets this script made, as WidgetInfo (the same as `all`).

- `o`: table|nil The options, or nothing.
- Returns: table The widget, or the list of WidgetInfo.

```lua
function M.list(o)
```

## `get`

*function*

The widget with this id.

- `id`: string The id.
- `world`: string|nil The world, "" for the script's own.
- Returns: table|nil The widget.

```lua
function M.get(id, world)
```

## `onChange`

*function*

Listens to widgets being added, removed or changed: `fn({type, id, world, info, reason})`, `type` being `add`,
`remove`, `info`, `show` or `hide`.

- `fn`: function The listener.
- Returns: function A function that stops it.

```lua
function M.onChange(fn)
```
