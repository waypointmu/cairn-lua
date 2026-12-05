# widgets

Source: `src/widgets.lua`.

## `ConsoleElement`

*class*

A console element. Adds `append` and `clear` to the base element.


```lua
class ConsoleElement
```

### `ConsoleElement:append`

Appends a line. Spans and links are kept by the renderer.

- `line`: string The line.
- Returns: ConsoleElement This console.

```lua
function ConsoleElement:append(line)
```

### `ConsoleElement:clear`

Removes every line.

- Returns: ConsoleElement This console.

```lua
function ConsoleElement:clear()
```

## `Console`

*function*

A scrolling text console.

- `p`: table|nil Props: `max` (lines kept), `follow`, `wrap`, `scrollback`.
- Returns: ConsoleElement The console.

```lua
function M.Console(p)
```

## `Label`

*function*

A line of text.

- `p`: table|nil Props: `text`, `align`, `valign`.
- Returns: Element The label.

```lua
function M.Label(p)
```

## `Gauge`

*function*

A gauge: a value against a range.

- `p`: table|nil Props: `value`, `min`, `max`, `text`, `vertical`.
- Returns: Element The gauge.

```lua
function M.Gauge(p)
```

## `Button`

*function*

A pressable button.

- `p`: table|nil Props: `text`, `toggle`, `state`, `command` and `role`.
- Returns: Element The button.

```lua
function M.Button(p)
```

## `Input`

*function*

A single-line input.

- `p`: table|nil Props: `value`, `placeholder` and `prompt`.
- Returns: Element The input.

```lua
function M.Input(p)
```

## `List`

*function*

A list. `item` is a field name (for bound items the engine shows it) or a function (static
items).

- `p`: table|nil Props: `items`, `item`, `verbFor` (a template such as `"look {id}"`), `title`.
- Returns: Element The list.
- Raises: A string error when `verbFor` is a function: it runs natively, not as code.

```lua
function M.List(p)
```

## `Tree`

*function*

A tree of expandable items.

- `p`: table|nil Props, including `items` and `item`.
- Returns: Element The tree.

```lua
function M.Tree(p)
```

## `Table`

*function*

A table of rows and columns.

- `p`: table|nil Props: `items` (the rows), `columns`, `selectable`.
- Returns: Element The table.

```lua
function M.Table(p)
```

## `Map`

*function*

A map of the game's world.

- `p`: table|nil Props.
- Returns: Element The map.

```lua
function M.Map(p)
```

## `Radar`

*function*

A radar: contacts around a point.

- `p`: table|nil Props, such as `range` and `contacts`.
- Returns: Element The radar.

```lua
function M.Radar(p)
```

## `Image`

*function*

A picture from the package.

- `p`: table Props: `src` and `alt` (required).
- Returns: Element The image.
- Raises: A string error when `alt` is missing.

```lua
function M.Image(p)
```

## `Scene`

*function*

A drawn scene, such as a sky or a starfield.

- `p`: table|nil Props.
- Returns: Element The scene.

```lua
function M.Scene(p)
```

## `Editor`

*function*

A multi-line text editor.

- `p`: table|nil Props: `value`, `lang`, `readonly`.
- Returns: Element The editor.

```lua
function M.Editor(p)
```

## `Menubar`

*function*

A menu bar.

- `menus`: table The menus.
- Returns: Element The menu bar.

```lua
function M.Menubar(menus)
```

## `Statusbar`

*function*

A status bar of segments.

- `segments`: table The segments.
- Returns: Element The status bar.

```lua
function M.Statusbar(segments)
```

## `Elbow`

*function*

The themed corner of a frame.

- `p`: table|nil Props, such as `corner`.
- Returns: Element The elbow.

```lua
function M.Elbow(p)
```

## `Band`

*function*

A themed band across a frame.

- `p`: table|nil Props, such as `role`.
- Returns: Element The band.

```lua
function M.Band(p)
```

## `Bar`

*function*

A horizontal bar: one value against a maximum. A horizontal gauge on the host.

- `p`: table|nil Props: `value`, `min` (default 0), `max` (default 100), `label`.
- Returns: Element The bar.

```lua
function M.Bar(p)
```

## `Toggle`

*function*

A two-state toggle: a button with its toggle flag set.

- `p`: table|nil Props: `text`, `value` and the rest of the button's props.
- Returns: Element The toggle.

```lua
function M.Toggle(p)
```

## `Log`

*function*

A scrolling log of lines: a console on the host.

- `p`: table|nil Props, as `Console`.
- Returns: ConsoleElement The log.

```lua
function M.Log(p)
```

## `Textport`

*function*

The player's text pane. The client owns it (GMCP+ section 3.2.13): a package may give it
placement hints, not change its behaviour. A console with the id `textport`.

- `p`: table|nil Props, as `Console`.
- Returns: ConsoleElement The textport.

```lua
function M.Textport(p)
```

## `GraphElement`

*class*

A line graph of recent samples. There is no native graph on the host, so it draws as a line of
block characters, with the newest sample last.

- **Degrades:** Draws as a label of block characters when the host has no graph.

```lua
class GraphElement
```

### `GraphElement:push`

Appends a sample and drops the oldest when the graph is full.

- `value`: number The sample.
- Returns: GraphElement This graph.

```lua
function GraphElement:push(value)
```

### `GraphElement:set`

Replaces the samples.

- `samples`: table The samples, oldest first.
- Returns: GraphElement This graph.

```lua
function GraphElement:set(samples)
```

## `Graph`

*function*

A line graph of recent samples.

- `p`: table|nil Props: `samples` (kept, default 60), `min` and `max`.
- Returns: GraphElement The graph.
- **Degrades:** Draws as a label of block characters when the host has no graph.

```lua
function M.Graph(p)
```

## `SliderElement`

*class*

A slider: a value in a range, with a minus button, the value and a plus button. Drawn from
buttons and a label, so it works on any host.

- **Degrades:** Built from a row of buttons and a label, so it always draws.

```lua
class SliderElement
```

### `SliderElement:set`

Sets the value, clamped to the range, and tells the listeners if it changed.

- `v`: number The new value.
- Returns: SliderElement This slider.

```lua
function SliderElement:set(v)
```

### `SliderElement:onChange`

Calls `fn` with the new value whenever it changes.

- `fn`: function The listener, called with the value.
- Returns: SliderElement This slider.

```lua
function SliderElement:onChange(fn)
```

### `SliderElement.value`

The current value. Read-only: change it with `set`.


```lua
SliderElement._getters.value = function(self) return self._value end
```

## `Slider`

*function*

A slider.

- `p`: table|nil Props: `value`, `min` (default 0), `max` (default 100), `step` (default 1), `onChange`.
- Returns: SliderElement The slider.
- **Degrades:** Built from a row of buttons and a label, so it always draws.

```lua
function M.Slider(p)
```

## `JoystickElement`

*class*

A two-axis joystick. There is no native joystick on the host, so it draws its two readings as
text. A package that needs a real joystick must give it a fallback (GMCP+ section 3.2.4).

- **Degrades:** Draws as the two axis readings as text.

```lua
class JoystickElement
```

### `JoystickElement:set`

Sets both readings. Each is rounded and clamped to -100 to 100.

- `x`: number The horizontal reading.
- `y`: number The vertical reading.
- Returns: JoystickElement This joystick.

```lua
function JoystickElement:set(x, y)
```

### `JoystickElement.x`

The horizontal reading, from -100 to 100.


```lua
JoystickElement._getters.x = function(self) return self._x end
```

### `JoystickElement.y`

The vertical reading, from -100 to 100.


```lua
JoystickElement._getters.y = function(self) return self._y end
```

## `Joystick`

*function*

A joystick.

- `p`: table|nil Props, such as `label`.
- Returns: JoystickElement The joystick.
- **Degrades:** Draws as the two axis readings as text.

```lua
function M.Joystick(p)
```

## `LightsElement`

*class*

A panel of named lights, each on or off. There is no native lights widget, so it draws each
light as a text marker.

- **Degrades:** Draws each light as `●` (on) or `○` (off) in a label.

```lua
class LightsElement
```

### `LightsElement:set`

Turns a light on or off, adding it if it is new.

- `name`: string The light's name.
- `on`: boolean Whether it is on.
- Returns: LightsElement This panel.

```lua
function LightsElement:set(name, on)
```

### `LightsElement:get`

Whether a light is on.

- `name`: string The light's name.
- Returns: boolean True if the light is on.

```lua
function LightsElement:get(name)
```

## `Lights`

*function*

A panel of named lights.

- `p`: table|nil Props: `names`, the lights to start with, all off.
- Returns: LightsElement The panel.
- **Degrades:** Draws each light as `●` (on) or `○` (off) in a label.

```lua
function M.Lights(p)
```

## `Viewscreen`

*function*

A forward view of contacts: a table of the contacts a view's data package provides. There is no
native viewscreen, so the contacts draw as a table, which every host can show.

- `p`: table|nil Props: `contacts` (the rows), plus the table's props.
- Returns: Element The viewscreen.
- **Degrades:** Draws the contacts as a table (`contacts` rows), not as a drawn view.

```lua
function M.Viewscreen(p)
```
