# The host ABI

The library touches the host only through one table, `abi`. A host provides it in a file named
`hosts/cairn.<host>.lua`, which returns it. The WaypointMU file is `hosts/cairn.wpmu.lua`. The
shape is the same as cairn-js's `abi` (`hosts/cairn.wpmu.js`), with Lua's table and function
forms.

Every entry is a function that forwards its arguments unchanged to the host. The library never
depends on what the host does with them, only on the call shape.

## Entries

| Entry | Arguments | Host call | Used for |
|---|---|---|---|
| `abi.wm.op` | `(windowId, op, arg)` | `raw.wm.op` | Window operations: title, surface, minimise, restore, maximise, raise, dock, float, tab, close, spec |
| `abi.wm.info` | `()` | `raw.wm.info` | Window-manager state: windows, screens, current screen, console, heads |
| `abi.wm.window` | `(spec, node)` | `raw.wm.window` | Create a window |
| `abi.wm.focus` | `(windowId, head)` | `raw.wm.focus` | Focus a window on a head |
| `abi.wm.frame` | `(screen, node)` | `raw.wm.frame` | Set a screen's frame |
| `abi.wm.tile` | `(screen, direction, windowIds)` | `raw.wm.tile` | Arrange windows on a screen |
| `abi.wm.show` | `(screen, head)` | `raw.wm.show` | Show a screen on a head |
| `abi.wm.screen` | `(name)` | `raw.wm.screen` | Create or select a screen |
| `abi.wm.patch` | `(tree, patches)` | `raw.wm.patch` | Apply one atomic batch of patches |
| `abi.wm.on` | `(handler)` | `raw.wm.on` | Subscribe to window-manager events |
| `abi.wm.data.get` | `(path)` | `raw.wm.data.get` | Read package data |
| `abi.wm.data.set` | `(path, value)` | `raw.wm.data.set` | Write package data |
| `abi.wm.theme.get` | `(name)` | `raw.wm.theme.get` | A theme by name, or the current one |
| `abi.wm.theme.set` | `(name)` | `raw.wm.theme.set` | Make a theme current |
| `abi.wm.theme.register` | `(spec)` | `raw.wm.theme.register` | Add a theme |
| `abi.wm.theme.extend` | `(base, name, overrides)` | `raw.wm.theme.extend` | A new theme from a base |
| `abi.wm.theme.state` | `(name)` | `raw.wm.theme.state` | Switch the current theme's named state |
| `abi.anim.available` | (a flag) | `type(raw.anim)` | True when the host animates. wpmu does not yet: cairn degrades |
| `abi.anim.tween` | `(targetId, to, opts)` | `raw.anim.tween` | Start a tween; returns the host's animation id |
| `abi.anim.effect` | `(targetId, name, opts)` | `raw.anim.effect` | Start a standard effect; returns its id |
| `abi.anim.stop` | `(animationId, opts)` | `raw.anim.stop` | Stop an animation |
| `abi.anim.pause` / `abi.anim.resume` | `(animationId)` | `raw.anim.pause` / `resume` | Pause or resume |
| `abi.anim.done` | `(animationId, fn)` | `raw.anim.done` | Call `fn` once the animation finishes or stops |
| `abi.workspace.open` | `(spec, onEvent)` | `raw.workspace.open` | Open a workspace |
| `abi.workspace.call` | `(tree, operation, ...)` | `raw.workspace.call` | An operation on an open workspace |
| `abi.catalogue` | `()` | `raw.catalogue` | The event catalogue: widget name to event names |
| `abi.callback` | `(fn)` | `raw.callback` | Register a callback with the host; returns an id |
| `abi.log` | `(level, text)` | `host.log[level]` | Write to the host's log: `error`, `warn` or `info` |
| `abi.install` | `(api)` | copies `api` into `host.ui` | Publish the library's public API on the host global |

## The contract

- The table shape is fixed: the nesting and the names above. A port provides the same shape.
- A port may add entries, but the library uses only these.
- An entry that a host cannot provide follows [stubs.md](stubs.md). It must still exist.
- Arguments are forwarded unchanged. Return values are whatever the host returns, and the library
  validates them where it reads them.
- `abi.anim.available` is a boolean computed once when the host file loads. The library reads it at
  each animation call.
- A `nil` argument is passed as `nil`. The host sees the same call the JavaScript library makes
  with `undefined`, except where docs/conformance.md notes a difference.
