# cairn.widget: real widgets in a few lines

`cairn.widget` builds a widget that behaves like the packages' own: a layout made from the shared parts (the style roles
of the player's theme, accessible labels), a window in the dock, sources that feed it, and a lifecycle that cleans up after
itself. The design is `plans/cairn-widget-set-20261222.md`. cairn-js has the same calls (`cairn.widget.log({...})`, `w.set(...)`),
the same options, and the same WidgetInfo; a contract test (`tests/widget.lua` here, `tests/widget.mjs` there, the vectors in
`tests/vectors/widget`) holds the two to the same window trees and host calls.

```lua
local cairn = require("cairn")
```

## The calls

| Call | What it gives you |
|---|---|
| `cairn.widget.log{id, title, dock, max, match, ...}` | a scrolling list of lines; `match` catches game lines |
| `cairn.widget.text{id, title, dock, text, ...}` | one block of text, `w:set(text)` |
| `cairn.widget.bars{id, title, dock, bars = {{id, label, max, colour, value}}, ...}` | gauges, `w:set("hp", 420, 500)` |
| `cairn.widget.list{id, title, dock, columns, send, ...}` | rows (optionally columns) with a click action, `w:rows({...})` |
| `cairn.widget.buttons{id, title, dock, items = {{label, send, tip}}, ...}` | a row of buttons that send a command |
| `cairn.widget.fromLayout{id, xml, bindings, ...}` | your own layout XML (or `compiled`) with `{@Name:path}` bindings, under the same lifecycle |
| `cairn.widget.list()` / `cairn.widget.all()` | the widgets this script made, as WidgetInfo (`list` with no argument; `all` always) |
| `cairn.widget.get(id, world)` | the widget with this id, or nil |
| `cairn.widget.onChange(fn)` | `fn({type, id, world, info, reason})` when a widget is added, removed, changed, shown or hidden; returns a function that stops listening |
| `cairn.widget.header(info)` | the `-- @widget {json}` line for a widget (see "Reaching the widget manager") |
| `cairn.widget.registerUserWidget(info)` / `setRegistrar(fn)` | the registration hook (see below) |

## Options, common to all

| Option | Meaning |
|---|---|
| `id` | required, stable. The same id again replaces the widget. |
| `title` | shown in the window and to a screen reader; the name in the widget manager. Default: the id. |
| `dock` | `"left"`, `"right"` (default), `"top"`, `"bottom"` or `"float"`. |
| `tab` | a tab group name: the window joins the tabs of that group instead of docking on its own. |
| `size` | `{w, h}` as lengths, such as `{w = "26%", h = "30%"}` (default for a dock) or `{w = "30%", h = "30%"}` (float). |
| `role` | the style role of the widget (lower-case letters, digits, `-`); default: `chat`, the role the desktop renderer gives a body that fills its window (any other role is drawn as a band in the middle of the window, so change it only for a role your theme defines). |
| `world` | the world it belongs to; default: the script's own world (`""`). |
| `show` | `false` creates it closed (`w:show()` opens it). |
| `description`, `icon`, `rules`, `settings`, `version` | what the widget manager shows (see WidgetInfo). |

Bad options raise a cairn error with code `BAD_OPTION`: an unknown dock, a bar id with a space, a `colour` that is a colour value
(`"#ff0000"`; a bar's `colour` is the name of a style role, such as `"mana"` or `"danger"`: the theme draws it), `timer` without `tick`.

Kind options: `log`: `max` (lines kept, default 200), `time` (`true` for the clock time, or a function returning the text),
`gag` (see below); `text`: `text` (initial); `bars`: each bar `{id, label, max (initial, default 100), colour, value, max}`:
for a GMCP source a bar's `value` and `max` may be field names (`value = "hp", max = "maxhp"`); `list`: `columns` `{{key, title}}`
(a table), `send` (a command template such as `"finger {text}"`: a click on a row sends it, with the row's fields filled in);
`buttons`: `items` `{{label, send, tip}}`.

## Methods

`w:show()`, `w:hide()` (closes the window, keeps the widget and its sources), `w:close()` (removes the window and every
listener), `w:set(...)`, `w:rows(rows)` (list), `w:add(line)` and `w:clear()` (log), `w:on(event, fn)`, `w:info()`,
`w:setInfo({...})`, `w:layout()` (the loaded layout while open) and `w:window()`. Every method that changes the widget returns the widget.

- `set`: text `set(text)`; bars `set(id, value, max)` or `set({id = {value =, max =}})`; log `set(lines)`; list `set(rows)`;
  fromLayout `set(name, doc)` republishes the local data package `name`.
- A log line is a string, or `{text, who, before, time}`.
- A list row is a string, or a table with `text` and any other fields (the columns read them).
- `on("click", fn)`: a button (`{index, label, send}`) or a list row (`{index, row}`); `on("close", fn)`: `{reason}`, `"user"` when the
  player closed the window, `"closed"` after `w:close()`; `on("show")`, `on("hide")`. Anything else raises `UNKNOWN_EVENT`.

## Sources

So the common case needs no handler.

| Option | Feeds |
|---|---|
| `match` | game lines (log: adds them; text: shows the last). A list is words (any one, any case); a string is a Lua pattern (case-sensitive); a function takes the line and returns `false`/`nil` (no), `true` (the line), a string, or `{text, who, before}`. Built on `cairn.game.on("line")`, so lines arrive without colour. |
| `gag = true` | with `match`: the matching lines leave the main text. Needs `cairn.triggers`, which this host does not have in Lua: it raises `UNSUPPORTED` (cairn-js can). |
| `gmcp = "Char.Vitals"` | a GMCP message. A string or number is a line (log) or the text; a list is the rows (list); for bars a bar's `value` / `max` field names are read. Anything else needs `format(value, w)` (also `gmcp = {name, format}`): it returns a line or lines (log), the text, the rows, or `{id = {value, max}}` (bars). |
| `store = key` | the widget is backed by the store key: loaded when it is made, saved when it changes (log: the lines; text: the text; list: the rows; bars: `{id = {value, max}}`). |
| `timer = ms, tick = fn` | `fn(w)` every `ms`. |

## Lifecycle

- The same `id` (and world) again replaces the previous widget: its window is closed, its listeners are removed, its
  `close` handlers are not called. Running a script twice leaves one widget.
- `w:close()` removes the window and every listener and frees the id.
- A reconnect keeps the widget; the sources go on.
- A script reload replaces the widget when the library lives on; when the old window of an earlier run still holds the
  window id (`wm: window id "x" is taken`), the widget closes that window and takes the id.
- A window made outside any callback (the top level of a loose script) has no world in the WaypointMU client of today (it
  never renders); the widget is therefore made again at its first callback (game line, GMCP, timer or click), bound.
- When the player closes the window, the widget stays: it is "off" (`info().on == false`) and `w:show()` or the widget manager brings it back.
- Errors on the way (a window that cannot open, a store that fails) are written to the script log (`cairn.log`), never swallowed;
  a handler that raises is logged and does not stop the others.
- `cairn.widget` is not part of the library a contained scope gets.

Docking: a docked widget takes the dock of its edge; two windows on one edge share it by the window manager's dock
policy. Give them the same `tab` group name to put them in one tab strip.

## WidgetInfo

`w:info()` returns this, and it is what the registration hook and `cairn.widget.list()` give. The names are those of the
engine's widget list (`wpmu.widgets.list`: `id, name, package, builtIn, installed, on, onAll, rules`) and of a widget's
descriptor (`id, name, icon, region, when, never`).

| Field | Meaning |
|---|---|
| `id` | the widget's id |
| `name`, `title` | the name the manager shows (the title) |
| `description` | one sentence, or `""` |
| `icon` | one character or short word, or `""` |
| `kind` | `log`, `text`, `bars`, `list`, `buttons` or `layout` |
| `owner`, `source` | `"script"` |
| `package` | `""` (a package owns a package widget) |
| `world` | the world it belongs to; `""` is the script's own |
| `region` | the default dock edge (`left`, `right`, `top`, `bottom`); `""` when it floats. The descriptor's `region` |
| `dock` | the `dock` option as given (`float` kept) |
| `size` | the default size `{w, h}` |
| `version` | the widget definition's version, or `""` |
| `createdBy` | `"you"` |
| `builtIn` | `false` |
| `installed` | `true` (there is nothing to install) |
| `on` | whether the window is open now |
| `onAll` | `false`: a script's widget is switched per world |
| `rules` | `{when, never}`: the suggestion trees as `wpmu.widgets.rules.get` returns them (a group `{op, items}` or a condition `{kind, values}`); a missing tree is absent |
| `settings` | the names of the things the user can change (optional; absent when none) |

`w:setInfo({title, name, description, icon, rules, settings, version})` changes it (anything else raises `BAD_OPTION`), updates
the window's title, tells the registration handle (`update`) and `onChange` listeners (`type = "info"`).

### Reaching the widget manager

1. **The hook.** Every widget is registered with `registerUserWidget(info)`, which returns a handle
   `{onToggle(fn), update(info), remove(), toggle(on, world)}`. The library calls `handle.onToggle(fn)` once; the manager calls
   `fn(on, world)` to switch the widget per world and the library shows or hides it. It calls `handle.update(info)` when
   the info or the visibility changes and `handle.remove()` when the widget is gone. `registerUserWidget` is a no-op until
   the engine calls `cairn.widget.setRegistrar(fn)` with a function that takes the WidgetInfo and returns its own
   `{onToggle, update, remove}`; with no registrar, `handle.toggle(on)` drives the function directly. This one function is where the
   engine plugs in.
2. **The header.** `cairn.widget.header(info)` returns the `-- @widget {"icon":...,"name":...,"region":...,"when":...,"never":...}`
   line (`// @widget` in JavaScript) that the manager reads from the top of a script as the widget's defaults (name, icon, region,
   rules). A loose script that wants to be listed puts it on its first line.
3. **The events.** `cairn.widget.onChange(fn)` reports every add, remove, info change, show and hide.

## Examples

Ship alerts, a log that catches lines:

```lua
cairn.widget.log{ id = "ship-alerts", title = "Ship Alerts", dock = "right",
                  match = {"alert", "battle stations", "condition green"} }
```

An OOC log, caught by a pattern:

```lua
cairn.widget.log{ id = "ooc", title = "OOC", dock = "right", match = "^%[OOC%]" }
```

A vitals widget, fed from GMCP `Char.Vitals`:

```lua
local hp = cairn.widget.bars{ id = "my-vitals", title = "Vitals", dock = "left",
                              bars = { {id = "hp", label = "HP"}, {id = "mana", label = "Mana"} } }
cairn.gmcp.on("Char.Vitals", function(v) hp:set("hp", v.hp, v.maxhp); hp:set("mana", v.mana, v.maxmana) end)
```

(The same three, in JavaScript, are in cairn-js's `docs/widget.md`. The Lua OOC pattern is a Lua pattern and case-sensitive.)

## What it is built from

The layout XML comes from layout-core's widget templates (`widgetXml(kind, spec)`, layout-core 0.1.5); cairn carries a
transcription (cairn is below layout-core and cannot require it) held to layout-core's golden file by `tests/widget.lua`. The
bindings read a local data package `CW_<id>` published with `cairn.layout.publish`. Window id: `widget.<id>`.
