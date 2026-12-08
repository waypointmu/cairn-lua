# cairn for contained scripts, and what is the same on each host

## What a contained scope's code gets

`scope:library("cairn")` (what `require("cairn")` gives a contained package) is a copy of the library of its
own, with the ordinary names: windows, screens, frames, every widget and container, menus, workspaces, themes,
data and computed bindings, animation, layouts (XML and compiled) with widget definitions, compiled art
(`cairn.mudart`), `cairn.svg`, 3D models (`cairn.mud3d`, experimental), and `log`, `client`, `timer`, `game`, `command`, `overlay`, `fs.read`.
`cairn.contained` and `cairn.limited` are true. `release()` removes everything it made.

| Call | In a contained scope |
|---|---|
| `fs.read(path)` | a file of its own, by its path in the package; nothing else can be named |
| `fs.write/remove/dataDir`, `native.*`, `scope`, `game.feed`, `client.on` | raise `UNSUPPORTED` |
| `game.send`, verbs, layout `cmd` actions | need `send` |
| `gmcp:` bindings, game data in layouts, `game.on("line")` | need `lines`; without it they are empty |
| `game.on("input")` | needs `input` |
| `command.add` | needs `commands` |

A layout command is sent, where there is no GMCP+ command channel (Mudlet), as the verb followed by the values
of its arguments in the order of their names. `opts.send(verb, args)` replaces that.

## Windows

At most 4 at once (frames and workspaces count), 12 opened in a minute, none for 3 seconds after the player
closes one. A window's title starts `[package <name>]`, and on Mudlet it also has a line across the top naming
the package, with a close button that the package cannot remove. It is at most 80% of the client's width and
height and stays inside it; there is no full screen. A window the player hides with the title bar's button is
never brought back by the package.

## Left out, and reported

Each is reported once through cairn's report path (to the client only, never to the game).

| Left out | Why |
|---|---|
| The map | Mudlet has one mapper; showing it takes it from the player |
| Workspace key bindings | a Mudlet key binding takes the key from the whole client |
| Writing in the main window | it could pose as the game or the client; such lines go to the log under the package's name |
| Full screen and overlay surfaces | a window must be recognisable and closable |
| Anything but plain colours in themes and styles | colours go into Qt style sheets |
| Pictures that are not files of the package; SVG that refers outside itself | no other file is read |
| Verbs through the player's aliases | `expandAlias` would reach `lua` and the package manager |

Limits: 600 widgets a window, 200 rows a list or tree, 1000 console lines, 400 art layers, 32 animations,
strings of 1 MiB. Containment is still isolation of names: there is no time or memory limit.

## How it is held in (for a host author)

The library source is loaded again into an environment of pure Lua functions, so nothing of it is shared. Its
host is a boundary (`src/contained.lua`) that copies every value to plain data without running metamethods,
guards every callback (dead after release, held back while the host is mid-change) and applies the window
limits. A package can change anything in its copy, so the boundary and the host treat each call as the
package's own.

A host offers this by providing `abi.realm(policy)`: a new ABI table with state of its own (windows, screens,
themes, data, callbacks, animations), obeying:

| `policy` | The host must |
|---|---|
| `name` | show it on every window |
| `log(level, text)` | use it for all messages; send no report to the game |
| `send(command)` | send verbs with it, never through aliases |
| `lines` | read game data only when true |
| `file(path)` | show pictures only from what it returns |
| `svg(text)` | show SVG text only when it returns true |
| `closed()` | call it when the player closes a window |

and giving `count()` (open windows), `shutdown()` (remove everything, telling no one), `inspect.window(id)`,
and, for layouts, `gmcp.read/watch/unwatch` and `clean(value)`. A host without `abi.realm` gives contained
code the services alone and reports it. `hosts/cairn.mudlet.lua` has it; `hosts/cairn.wpmu.lua` does not.

## The same script on WaypointMU and Mudlet

The names and their meanings are the same. WaypointMU's engine draws the widgets natively and is the reference;
**these tests do not run its engine**. An installed package's windows follow the same rules there: titled
`[package <name>]`, at most four, no `fullscreen` or `overlay` surface. `hosts/cairn.wpmu.lua` applies them (the
engine keeps packages apart but does not enforce these three); there is no limit on how often one opens.
Mudlet differences:

| Thing | Mudlet |
|---|---|
| Label, Button, Toggle, Gauge, Bar, Slider, List, Table, Tree, Tabs, Stack, Grid, Split, Menubar, Statusbar, Console, Log, Input, Frame, Elbow, Band | same behaviour; looks differ |
| `visible` (set or bound: `show-if`), `weight`/`grow`, `size`, `text`, `value`, `max`, `role`, `style.fill/color`, `tooltip`, `items`, `columns`, button `active` | same |
| rows keyed by id (an object) | shown in key order |
| `gap`, `pad`, min and max sizes | ignored |
| Layout units (`size="34"`) | pixels; a window's `size` numbers are character cells |
| A row of one-line widgets in a column | one line high |
| Editor | a Submit button gives `change`; no highlighting |
| Radar, Viewscreen, Joystick, Lights, Graph | text |
| Scene | its description only |
| Textport | a console of its own, not the game's text |
| Map | not available to contained code |
| Art | `.mudart` drawn on a canvas ([mudart.md](mudart.md)) |
| Package-drawn widgets | drawn from their `.mudart`; without one, their `fallback`. A fallback gets the definition's prop defaults and the props it knows; a label or button without `text` shows `value`, else `label`. A list fallback of a widget whose rows prop has another name (`contacts`) is empty |
| Animation | `value`, `min`, `max`, `range` step; other properties jump |

A portable script uses only `require("cairn")` and the package API: read files with `api.read`, ship art as
`.mudart`, give each package-drawn widget a fallback, and do not rely on spacing or exact text widths.
