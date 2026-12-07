# cairn on Mudlet

The host is `hosts/cairn.mudlet.lua`. `src/host.lua` picks it when it finds Mudlet. Developed and tested
against Mudlet 5.1.2 on macOS; Windows and Linux have not been tried.

## Try it

In Mudlet's command line, with your own path:

```
lua dofile("/path/to/cairn-lua/examples/mudlet-demo.lua")
```

It opens a window with every widget in tabs. `cairndemo` opens it again. Its list commands are caught by a
temporary alias, so nothing goes to the game.

## Support

**Full** works as in the cairn API. **Approximate** works another way. **None** is not available. Anything
approximate or missing is announced once in the main window and, to a game that speaks GMCP+, in
`GNext.Support.Report`; the list for a session is `require("cairn.host").reports`.

| Area | Item | Support | Notes |
|---|---|---|---|
| Widgets | Label, Button, Toggle, Gauge, Bar, Input, List, Tree, Table, Menubar, Statusbar, Console, Log | Full | Table rows are links in a console. Tree branches open on click. |
| | Elbow, Band | Full | |
| | Map | Approximate | Mudlet's own mapper. A profile has one: a second map says so. |
| | Image | Full | A path in the profile folder, or absolute. A missing file shows its alt text. |
| | Editor | Approximate | No event for typing: a Submit button sends `change` and `submit`. No syntax highlighting. |
| | Radar | Approximate | Drawn in text, with a clickable legend. |
| | Viewscreen | Approximate | A table of the contacts. |
| | Joystick, Lights, Graph | Approximate | Text. |
| | Slider | Full | Two buttons and the value. |
| | Scene | Approximate | Shows its description only. |
| | Textport | Approximate | A console of its own, not the game's text pane. |
| Containers | Stack, Grid, Split, Tabs, Frame | Full | |
| | `gap`, `pad`, min and max sizes | None | |
| Windows | open, title, float, dock, raise, minimise, restore, maximise, close, resize events | Full | A window the player closes with its close button is not reported by Mudlet. |
| | tabbed windows, per-display variants, fixed (not resizable or closable) | None | |
| | keyboard focus | None | Mudlet has no call for it; `focus` raises the window. |
| | widgets in the main game window | None | |
| Screens | show, current, frames with navigation | Full | A screen frame is its own window. |
| | tiling | Approximate | Windows are placed once; resizing one does not resize its neighbour. |
| Data | `data:`, `var:`, `gmcp:` and computed (`=`) bindings | Full | Computed values use `src/expr.lua`. |
| | `cmcp:` | None | |
| Commands | verbs (`verbFor`, `cairn.verb`) | Full | Run as typed input. Values are stripped of control characters and the command separator. |
| Themes | roles, states, `plain`, `lcars`, register, extend | Full | |
| | fonts, sounds | None | |
| Animation | tween of `value`, `min`, `max`, `range`; blink and pulse; pause, stop, done | Full | Timer driven, about 25 steps a second. |
| | other properties (opacity, position) | None | Set at once. |
| | sweep, scan, shimmer, flicker | Approximate | A flash. |
| Workspaces | menus, panes with sizes, status, keys, prompt, confirm, enable | Full | A large window, not full screen. |
| | giving a pane the focus | None | |
| Layouts | art parts, rows, clicks and anchors | Full | From `.mudart` files, on a canvas ([mudart.md](mudart.md)). Without one, cairn's own fallbacks apply. |
| | art effects | Approximate | The part's opacity, redrawn on a timer. |
| Services | files, timers, lines, prompt, connection, commands, panels, send | Full | [services.md](services.md). A panel is a label on the main window. |
| | `input` | Approximate | Mudlet has no event for typing alone. It reports every command about to be sent to the game, including other scripts' `send()`, after aliases; a command an alias handles is not seen. So a listener may see more than the player typed, possibly a password a script sends. Mudlet 5.1.2's source withholds the event for hidden (password) input. |
| | dropped files | Full | `sysDropEvent`. Tested by raising the event, not with a real mouse drag. |
| | contained code | Approximate | A restricted environment, not a Mudlet sandbox, with windows of its own ([contained.md](contained.md)). No time or memory limits. |

## Tests

`tests/mudlet.sh` starts a real Mudlet, offline, with a throwaway `HOME`, and runs `tests/mudlet.lua`. It
checks what the host builds and does, including the services (`tests/mudlet-services.lua`). It does not
check appearance, and being offline it does not see what a replaced or dropped command does on the wire.
