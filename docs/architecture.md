# Architecture

Three layers, from the host up:

1. **The host ABI** (`hosts/cairn.<host>.lua`). The only file that names a host. It returns the
   table `abi` (see [abi.md](abi.md)).
2. **The host seam** (`src/host.lua`). One line that chooses the ABI file. Every library module
   reads `abi` through `require("cairn.host")`.
3. **The library** (`src/`). Host-neutral. It builds windows, screens, themes, widgets, containers
   and workspaces on `abi`, and publishes its public API with `abi.install`.

## Modules

`src/` holds one module per cairn-js module, in dependency order:

| Module | Holds |
|---|---|
| `errors` | `CairnError` and `CairnUnsupported` constructors: error tables with `code` |
| `ease` | the easing vocabulary (`EASINGS`, `easeFn`, `ease`) |
| `host` | the seam: `require("cairn.host.wpmu")` |
| `anim` | `AnimHandle`, tweens, effects, `sequence`, `parallel`, and the `stop`/`pause`/`resume` calls |
| `core` | the class helper, the batching queue, the element registry, event dispatch, host hooks, compatibility shims |
| `data` | `Computed`, `Verb`, `computed`, `verb`, and the `data` namespace |
| `element` | `Element` (props, layout, bindings, events, animation), `Container` |
| `containers` | `Stack`, `Grid`, `Split`, `Tabs`, `Frame` |
| `widgets` | the widget factories and the spec's core and optional widgets |
| `window` | `Window`: surface, z-order, focus |
| `screen` | `Screen`: frame and tiling root |
| `theme` | `Theme` and the `themes` namespace |
| `wm` | `WindowManager` and the one instance, `wm` |
| `workspace` | `Workspace` and `workspace()` |
| `from` | `from()`: plain table trees to objects |
| `client` | host services: `client`, `log`, `fs`, `timer`, `game`, `command`, `overlay` ([services.md](services.md)) |
| `scope` | `scope()`: runs other code and removes what it made |
| `init` | the entry, the equivalent of cairn-js's `index.ts`: collects the names and calls `install` |

The modules form no import cycles. Two cross-module calls go through `core.hooks`, set when their
owners load: `hooks.label` (widgets) and `hooks.wm` (wm).

## Module names and the searcher

Lua's default `require` turns every dot in a name into a directory separator, so it cannot find
`cairn.wpmu` in a file named `cairn.wpmu.lua`. The host must install a searcher with this mapping:

| `require` name | File |
|---|---|
| `cairn` | `src/init.lua` |
| `cairn.<m>` | `src/<m>.lua` |
| `cairn.host.<h>` | `hosts/cairn.<h>.lua` |

`src/host.lua` is `return require("cairn.host.wpmu")`, so a port changes that one line. The
searcher is installed in `tests/behaviour.lua` (`searcher`) and is the only part of the host
loader that cairn depends on. The cairn modules themselves never name a directory.

## Build and test

There is no build step: Lua runs the sources. The test is `lua tests/behaviour.lua` from the
repository root. The API reference is `python3 tools/apidoc.py --strict`.
