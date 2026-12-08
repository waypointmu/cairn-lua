# The host ABI

This is the contract between the cairn library (`src/*.lua`) and a host. A developer who has
never seen the library can write a host from this document alone. Every claim here was checked
against `src/`, `hosts/cairn.wpmu.lua` and `docs/conformance.md`.

The library touches the host only through one table, `abi`. `src/host.lua` requires it from
the host file (`hosts/cairn.<host>.lua`, here `hosts/cairn.wpmu.lua`), which returns it. Nothing
else in `src/` reads a host global.

**Language.** This is the Lua edition. The JavaScript edition (`cairn-js/docs/abi.md`) has the
same sections and the same entries for the calls both libraries make, with JavaScript types. The
differences that matter to a host are these:

- Lua has one absent value, `nil`. Where the JavaScript edition sends `undefined` or `null`, this
  edition sends `nil`. A table key set to `nil` is absent, so the host sees no key.
- The library runs on Lua 5.1 (gopher-lua, the WaypointMU runtime) and on Lua 5.4. `src/core.lua`
  holds the differences. Nothing in this document depends on the version.
- The library has no microtask. Patches are sent at the end of the call that queued them, unless
  the caller wraps several changes in `batch` (see `wm.patch`).
- Errors are tables, `{ name, code, message }`, raised with `error()` and caught with `pcall`.
  Only `wm.patch` is caught by the library.
- The library does not check the ABI version, does not report degraded items, and does not read
  `reducedMotion`. The JavaScript edition does all three. See "Known gaps".

## Index

Every ABI entry this document describes, grouped by host group. Each entry name links to its section. The last group lists the entries the library does not call. Data shapes (S1 to S19) are not entries; see [Data shapes](#data-shapes).

- [Load](#load)
  - [`abi.install`](#abiinstallapi)
- [Logging](#logging)
  - [`abi.log`](#abiloglevel-text)
- [Events and catalogue](#events-and-catalogue)
  - [`abi.callback`](#abicallbackfn)
  - [`abi.catalogue`](#abicatalogue)
- [Window manager](#window-manager)
  - [`abi.wm.on`](#abiwmonhandler)
  - [`abi.wm.info`](#abiwminfo)
  - [`abi.wm.patch`](#abiwmpatchtree-patches)
  - [`abi.wm.focus`](#abiwmfocuswindowid-head)
- [Windows](#windows)
  - [`abi.wm.window`](#abiwmwindowspec-node)
  - [`abi.wm.op`](#abiwmopwindowid-op-arg)
- [Screens](#screens)
  - [`abi.wm.screen`](#abiwmscreenname)
  - [`abi.wm.frame`](#abiwmframescreen-node)
  - [`abi.wm.tile`](#abiwmtilescreen-direction-windowids)
  - [`abi.wm.show`](#abiwmshowscreen-head)
- [Package data](#package-data)
  - [`abi.wm.data.get`](#abiwmdatagetpath)
  - [`abi.wm.data.set`](#abiwmdatasetpath-value)
- [Themes](#themes)
  - [`abi.wm.theme.get`](#abiwmthemegetname)
  - [`abi.wm.theme.set`](#abiwmthemesetname)
  - [`abi.wm.theme.register`](#abiwmthemeregisterspec)
  - [`abi.wm.theme.extend`](#abiwmthemeextendbase-name-overrides)
  - [`abi.wm.theme.state`](#abiwmthemestatename)
- [Animation](#animation)
  - [`abi.anim.available`](#abianimavailable)
  - [`abi.anim.tween`](#abianimtweentargetid-to-opts)
  - [`abi.anim.effect`](#abianimeffecttargetid-name-opts)
  - [`abi.anim.stop`](#abianimstopanimationid-opts)
  - [`abi.anim.pause`](#abianimpauseanimationid-and-abianimresumeanimationid)
  - [`abi.anim.resume`](#abianimpauseanimationid-and-abianimresumeanimationid)
  - [`abi.anim.done`](#abianimdoneanimationid-fn)
- [Element states](#element-states) (no entries: the Lua library has no `abi.el.*` API)
- [Workspaces](#workspaces)
  - [`abi.workspace.open`](#abiworkspaceopenspec-onevent)
  - [`abi.workspace.call`](#abiworkspacecalltree-operation-)
- [Degradation reports](#degradation-reports) (no entries: the Lua library reports no degraded items)
- [Entries the library does not call](#entries-the-library-does-not-call)
  - [`abi.version`](#entries-the-library-does-not-call) (not used by the Lua library)
  - [`abi.el.set`](#entries-the-library-does-not-call)
  - [`abi.el.setState`](#entries-the-library-does-not-call)
  - [`abi.el.bind`](#entries-the-library-does-not-call)
  - [`abi.gmcp.supportReport`](#entries-the-library-does-not-call)
  - [`abi.wm.attention`](#entries-the-library-does-not-call)

## How to read an entry

Each entry has a heading with its full path, then a table of arguments (name, type, whether
required, meaning), then three paragraphs:

- **Returns**: the type of the value the library reads, and what it does when the host returns
  nothing or a value outside the documented shape.
- **Errors**: whether the entry may raise, under what condition, and what the library does with
  the error.
- **Degradation**: what the library does when the host lacks the entry, when `abi.anim.available`
  is false, and when the entry returns `nil`.

Types are Lua types: `string`, `number`, `boolean`, `table`, `function`, `nil`. "Required" means the
library always sends the argument. "Optional" means the library may omit it; an omitted optional
argument is sent as `nil`.

## Entries

The window and widget parts of the library call 30 entries. Each one appears below. The host
services add optional groups (`platform`, `fs`, `timer`, `game`, `command`, `overlay`, `drop`, `code`),
described in [services.md](services.md#the-abi). Five entries that the JavaScript edition's
host file defines are never used by the Lua library; they are listed under "Entries the library
does not call".

Conventions used in the tables below:

- `windowId`, `tree`, `node` and `screen`: strings. A tree id is returned by `abi.wm.window`,
  `abi.wm.frame` and `abi.workspace.open`. A node id is the element's id, unique within the package
  but **not** unique across trees (see Known gaps).
- `head`: a string naming a display head. The library passes `""` when the package gave none.
- Lengths (`w`, `h`, `x`, `y`, `gap`, `pad`, and so on) are strings. A number the package gives is
  converted to `"<n>c"` (cells). A string is passed unchanged, for example `"50%"` or `"1fr"`.

---

## Load

[Back to index](#index)

### `abi.install(api)`

Publishes the library's public API on the host's UI table. Called once, last, by `src/init.lua`.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `api` | table | yes | The public names of the library: the widget constructors, `anim`, `wm`, `themes`, `workspace`, `from`, `flush`, `batch`, the element classes and `features`. See `src/init.lua`. |

**Returns.** Ignored.

**Errors.** The reference host copies each key with `pairs`, so a `nil` `api` raises inside
`install`. The error propagates out of `src/init.lua`, and the `require("cairn")` fails.

**Degradation.** There is none that keeps the API reachable. A host that makes this a no-op lets
the library load, but packages cannot reach it through the host global. The reference host copies
every key onto `host.ui`.

---

## Logging

[Back to index](#index)

### `abi.log(level, text)`

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `level` | string | yes | `"error"`, `"warn"` or `"info"`. The library itself sends only `"error"`. |
| `text` | string | yes | A message. The library sends `"cairn: " .. tostring(err)` for a failed patch. |

**Returns.** Ignored.

**Errors.** The host may raise (the reference host indexes `host.log[level]` and calls it). The
library calls it from `M.flush()`, outside any `pcall`, so a raise there escapes the flush.

**Degradation.** A no-op is accepted: a failed patch is then silent. The library does not retry.

---

## Events and catalogue

[Back to index](#index)

### `abi.callback(fn)`

Registers a function with the host and returns an id. The library registers one callback for the
package (`M.dispatcher()` in `src/core.lua`) and puts its id into the `on` table of every node.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `fn` | function | yes | Called by the host with one event table (shape S10). The host calls it when an element event fires on a node whose `on` table names this id. |

**Returns.** A string id, stored by the library. The library stores it only when it is not `nil`:
a `nil` return leaves the library to ask again for the next node.

**Errors.** Not caught. The call is made when the first node is built (`_node()`), so a raise
surfaces from the package's window or element call.

**Degradation.** If the host returns `nil`, every node built gets a new `abi.callback` call, and
each node's `on` table holds `callback = nil`. No event reaches the package, and nothing reports it.

### `abi.catalogue()`

Returns the event catalogue. Read once and cached (`M.eventsOf` in `src/core.lua`).

| Argument | Type | Required | Meaning |
|---|---|---|---|
| (none) | | | No arguments. |

**Returns.** A table mapping each widget name to a list of event-name strings (shape S15). The
library reads only `catalogue[widget] or {}`.

**Errors.** Not caught. Indexing a `nil` return raises from the first node build.

**Degradation.** A widget missing from the catalogue gets no events. An empty table `{}` is a
valid stub: nodes then request no events at all. The library does not request `change`, `show` or
`hide` (the JavaScript edition does), so no lifecycle events reach the package.

---

## Window manager

[Back to index](#index)

### `abi.wm.on(handler)`

Subscribes to window-manager events and to the element events that bubble up. Called once, at
load, by `M.wm:_subscribe()` in `src/wm.lua`.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `handler` | function | yes | Called with one table per event (shape S11). The library reads `kind`, `detail`, `window` and `head` from the host's event. |

**Returns.** Ignored.

**Errors.** Raised by the host call at load, which fails the library's load. Errors thrown by the
handler propagate back to the host.

**Degradation.** A no-op is accepted at load, but the library then receives no window-manager
events. A window closed by the player is never disposed on the package side, and
`WindowManager:on("window" | "screen" | "focus" | "theme" | "head")` listeners never fire.

### `abi.wm.info()`

Returns the window manager's state. Read by many getters, so it is called often.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| (none) | | | No arguments. |

**Returns.** A table (shape S12). The library reads `console`, `windows`, `current` and `heads`.
`reducedMotion` is not read by the Lua library.

**Errors.** Not caught. Indexing a `nil` result raises from the caller; `ipairs(nil)` raises when
`windows` is absent.

**Degradation.** `heads` absent: `wm.heads` returns `{}`. `current` absent: `wm.current` builds a
`Screen` named `nil`. `console` absent: `wm.console` raises on first read. `windows` absent: the
`Window` title, surface and z getters and `Screen.windows` raise.

### `abi.wm.patch(tree, patches)`

Applies one batch of patches to a tree. The library sends patches at the end of the call that
queued them, and sends one batch per tree (`M.queue` and `M.flush` in `src/core.lua`). Patch
shapes are S5.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `tree` | string | yes | The tree id from `abi.wm.window`, `abi.wm.frame` or `abi.workspace.open`. |
| `patches` | table (sequence) | yes | The patch operations, in order. Never empty: the flush skips empty trees. Each item is a PatchOp (S5). |

**Returns.** Ignored. The host applies the batch atomically, as the library expects.

**Errors.** The host may raise. The library calls it inside `pcall`, calls
`abi.log("error", "cairn: " .. tostring(err))`, and drops that tree's batch. Nothing is retried.

**Degradation.** A no-op draws nothing. The library does not detect it.

### `abi.wm.focus(windowId, head)`

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `windowId` | string | yes | The window id (`Window.windowId`). |
| `head` | string | yes | The head to focus on, or `""` for the default head. |

**Returns.** Ignored.

**Errors.** The host may raise; it propagates from `Window:focus()`.

**Degradation.** A no-op leaves the focus where it is.

---

## Windows

[Back to index](#index)

### `abi.wm.window(spec, node)`

Creates a window on the current screen. Called by `Window:_open()` in `src/window.lua`.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `spec` | table | yes | The window's options after `specOf` (shape S1). Every key the package gave is forwarded unchanged. |
| `node` | table | yes | The window's root node (shape S3): id `"root:<key>"` (known gap 22), widget `"stack"`, column layout, and the children. |

**Returns.** A table `{ id = string, tree = string }` (shape S13). The library sets `windowId` to
`id` and mounts the node tree under `tree`.

**Errors.** The host may raise; it propagates from `wm:window()`. A return without `id` makes the
index fail, which also propagates.

**Degradation.** There is none: a window cannot be created without this entry. A stub that returns
`{ id = spec.id or "", tree = "" }` lets the library run but draws nothing.

### `abi.wm.op(windowId, op, arg)`

One entry for every window operation. The operation name is the second argument. The library
passes no third argument for operations that take none.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `windowId` | string | yes | The window id. |
| `op` | string | yes | One of the operations below. |
| `arg` | depends on `op` | no | The operation's argument. |

The operations the library sends:

| `op` | `arg` | Sent by |
|---|---|---|
| `"title"` | string: the new title | `Window.title` setter |
| `"surface"` | string: `"tile"`, `"dock"`, `"float"`, `"tab"`, `"overlay"`, `"fullscreen"` or `"window"` | `Window.surface` setter |
| `"minimise"`, `"restore"`, `"maximise"`, `"raise"` | (none) | the matching `Window` method |
| `"dock"` | string: `"left"`, `"right"`, `"top"` or `"bottom"` | `Window:dockTo` |
| `"float"` | table `{ x = string, y = string }` (lengths), or `nil` to float where it is | `Window:float` |
| `"tab"` | string: the other window's `windowId` | `Window:tabWith` |
| `"close"` | (none) | `Window:close` |
| `"spec"` | table: a WindowSpec (S1) | `Window:variants` |

**Returns.** Ignored.

**Errors.** The host may raise; it propagates from the `Window` call that sent it.

**Degradation.** A no-op changes nothing on the host. `"close"` has a side effect on the library:
`Window:close()` only sends the op. The window is disposed on the package side when the host sends
an event with `kind = "window"` and `detail = "close"` (see S11).

---

## Screens

[Back to index](#index)

### `abi.wm.screen(name)`

Creates or selects a screen. Called by `WindowManager:screen()` the first time a name is used.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `name` | string | yes | The screen's name. |

**Returns.** Ignored.

**Errors.** The host may raise; it propagates from `wm:screen()`.

**Degradation.** A no-op is accepted. The library still creates its `Screen`, so frames and tiles
are sent for a name the host does not know.

### `abi.wm.frame(screen, node)`

Sets a screen's frame: the chrome around its panels. Called by the `Screen.frame` setter.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `screen` | string | yes | The screen's name. |
| `node` | table or `nil` | yes | The frame's node (S3), or `nil` to remove the frame. |

**Returns.** A tree id string when a frame is mounted. The library mounts the frame's node under
that tree only when the return is truthy.

**Errors.** The host may raise; it propagates from the `Screen.frame` setter.

**Degradation.** A falsy return means the frame is not mounted: its child elements have no tree,
so later changes to them produce no patches. Nothing reports it.

### `abi.wm.tile(screen, direction, windowIds)`

Arranges windows on a screen as one tiling root.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `screen` | string | yes | The screen's name. |
| `direction` | string | yes | `"row"` or `"column"`. The library sends `"column"` for any value other than `"row"`. |
| `windowIds` | table (sequence of string) | yes | The window ids, in order. May be empty. |

**Returns.** Ignored.

**Errors.** The host may raise; it propagates from `Screen:tile()`.

**Degradation.** A no-op leaves the windows where they are.

### `abi.wm.show(screen, head)`

Makes a screen the visible one, on one head or on all of them.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `screen` | string | yes | The screen's name. |
| `head` | string | yes | A head name, or `""` for all heads. |

**Returns.** Ignored. The library then sets the `current` prop of every frame to the screen name.

**Errors.** The host may raise; it propagates from `wm:show()`.

**Degradation.** A no-op leaves the visible screen as it is.

---

## Package data

[Back to index](#index)

### `abi.wm.data.get(path)`

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `path` | string | yes | A dotted path into the package's data, such as `ops.target`. |

**Returns.** Any value, returned unchanged. `nil` is returned as `nil`.

**Errors.** The host may raise; it propagates from `data.get()`.

**Degradation.** A `nil` return is passed to the package unchanged.

### `abi.wm.data.set(path, value)`

The library calls `core.flush()` first, so pending patches reach the host before the data changes.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `path` | string | yes | As for `data.get`. |
| `value` | any | yes | Any value the package sets. The library does not restrict it. |

**Returns.** Ignored.

**Errors.** The host may raise; it propagates from `data.set()`.

**Degradation.** A no-op means the data is not stored and no bound element updates.

---

## Themes

[Back to index](#index)

Theme entries read a theme's shape (S14). The `Theme` getters read `roles`, `fonts`, `shapes`,
`sounds` and `states` from `abi.wm.theme.get(name)`, and `current` and `state` from
`abi.wm.theme.get()`.

### `abi.wm.theme.get(name)`

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `name` | string | no | A theme's name. Omitted for the current theme, when the library reads `current` and `state`. |

**Returns.** A table (S14). With a name: `roles`, `fonts`, `shapes`, `sounds`, `states`. Without:
`current` (string) and `state` (string).

**Errors.** The host may raise. A `nil` return raises an index error in the getter that reads it
(`wm.theme`, `Theme.roles`, `Theme.state`, and so on).

**Degradation.** A missing field comes back as `nil` with no error. A missing `current` makes
`wm.theme` a `Theme` named `nil`.

### `abi.wm.theme.set(name)`

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `name` | string | yes | The theme to make current. |

**Returns.** Ignored.

**Errors.** The host may raise; it propagates from `WindowManager:setTheme()`. The library flushes first.

**Degradation.** A no-op leaves the current theme as it is.

### `abi.wm.theme.register(spec)`

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `spec` | table | yes | A ThemeSpec (S14): `name` (string, required), and optionally `roles`, `fonts`, `shapes`, `sounds`, `states`, `inset`. The library passes it unchanged. |

**Returns.** The new theme's name, a string. The library wraps it as `Theme.new(name)`.

**Errors.** The host may raise; it propagates from `themes.register()`.

**Degradation.** A `nil` return makes a `Theme` named `nil`. No error is raised at that point.

### `abi.wm.theme.extend(base, name, overrides)`

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `base` | string | yes | The name of the theme to extend. |
| `name` | string | yes | The new theme's name. The library uses `"<base>-<n>"` when the package gives none. |
| `overrides` | table | yes | A partial ThemeSpec (S14). Passed unchanged, including any `name` key. |

**Returns.** The new theme's name, a string.

**Errors.** The host may raise; it propagates from `Theme:extend()`.

**Degradation.** As for `theme.register`.

### `abi.wm.theme.state(name)`

Switches the world's theme state, for example `"red"` for a red alert. The library flushes first.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `name` | string | yes | A state the current theme names in its `states`, such as `"normal"` or `"red"`. |

**Returns.** Ignored.

**Errors.** The host may raise; it propagates from the `Theme.state` setter.

**Degradation.** A no-op keeps the current state.

---

## Animation

[Back to index](#index)

The library reads `abi.anim.available` on every animation call. It does not read it at load.

### `abi.anim.available`

A boolean value, not a function. `abi.anim` itself must be a table.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| (none) | | | A field. The reference host sets it once, at load, to `type(raw.anim) == "table" or type(raw.anim) == "userdata"`. |

**Returns.** Not a return value. The library tests truthiness.

**Errors.** None. A missing `abi.anim` table raises an index error at the first animation call.

**Degradation.** `false` or `nil` means no animation. `tween` and `effect` finish at once: the node
takes its end state (for `tween`), and the returned handle is already done. Nothing is reported.
`stop`, `pause` and `resume` are not called when the flag is false.

### `abi.anim.tween(targetId, to, opts)`

Starts a tween on a node. Called by `anim.tween()` and `Element:animate()` in `src/anim.lua`.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `targetId` | string | yes | The node's id (`Element.id`). Not qualified by tree. |
| `to` | table | yes | The properties to reach, by name. Names and values are passed unchanged; the Lua library does not check them. |
| `opts` | table | yes | The timing options (S7). The library always sends all five fields. |

**Returns.** The host's animation id, a string, stored and passed back to `done`, `stop`, `pause`
and `resume`.

**Errors.** The host may raise. It propagates from the `tween` or `animate` call. The library
raises its own errors before the call: `LIMIT_EXCEEDED` (`ms` outside 0 to 5000) and
`UNKNOWN_EASING`. The Lua library does not refuse property names (the JavaScript edition does).

**Degradation.** When the flag is false, the library does not call this entry: it sets the end
state at once. If the host returns `nil`, the library does not call `abi.anim.done`: the handle is
finished at once, as a degraded animation is, and a sequence waiting on it moves on.

### `abi.anim.effect(targetId, name, opts)`

Starts one of the six standard effects on a node until it is stopped, or for `ms`.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `targetId` | string | yes | The node's id. |
| `name` | string | yes | One of `"sweep"`, `"pulse"`, `"blink"`, `"scan"`, `"shimmer"`, `"flicker"`. Others raise `UNKNOWN_EFFECT` before the call. |
| `opts` | table | yes | `{ period, ms }` (S7). |

**Returns.** The host's animation id, a string. The same rules as `tween` apply to it.

**Errors.** The host may raise. The library raises `UNKNOWN_EFFECT` for an unknown name before the
call. It does not range-check `ms`.

**Degradation.** When the flag is false, the handle is already done and nothing is sent. A `nil`
return behaves as for `tween`.

### `abi.anim.stop(animationId, opts)`

Stops an animation. The library calls `_finish()` itself after the call, so the handle is done
whether or not the host confirms.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `animationId` | string | yes | The id from `tween` or `effect`. Not called when the handle has none. |
| `opts` | table | yes | `{ finish = boolean }` when the package gave options, otherwise `{}`. With `finish = true` the host should jump to the end state. The library does not jump itself. |

**Returns.** Ignored.

**Errors.** The host may raise; it propagates from `handle:stop()`.

**Degradation.** A no-op leaves the node animating on the host while the handle reports done.

### `abi.anim.pause(animationId)` and `abi.anim.resume(animationId)`

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `animationId` | string | yes | The id from `tween` or `effect`. |

**Returns.** Ignored.

**Errors.** The host may raise; it propagates from `handle:pause()` or `handle:resume()`.

**Degradation.** A no-op leaves the animation running. Unlike the JavaScript edition, the Lua library
does not hold a pause requested before the id exists: it is dropped.

### `abi.anim.done(animationId, fn)`

Registers a function to be called once when the animation finishes or stops.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `animationId` | string | yes | The id from `tween` or `effect`. |
| `fn` | function | yes | The host calls it with no arguments, once, when the animation finishes or stops. The library ignores repeat calls. |

**Returns.** Ignored.

**Errors.** The host may raise; it propagates from `tween` or `effect`.

**Degradation.** A host that never calls `fn` leaves the handle not done. `onDone` listeners never
run, and a `sequence` waiting on it stalls.

---

## Element states

[Back to index](#index)

The Lua library does not use `abi.el.*`. It has no element-state API: `src/element.lua` defines no
`state` method and never sends `states`. Hover and the other states are not drawn by a Lua
package. Nothing to implement for these states.

---

## Workspaces

[Back to index](#index)

A workspace is a full-screen environment with panes, a status line, menus and a keymap.

### `abi.workspace.open(spec, onEvent)`

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `spec` | table | yes | The workspace spec (S16): `id` (`""` when none), `title`, `menus`, `panes`, `status`, `keymap`. |
| `onEvent` | function | yes | Called by the host with an event table `{ name, value }` (S17). `name` begins with `"workspace."`. |

**Returns.** The tree id, a string. The library mounts the pane elements under it and passes it to
every later call.

**Errors.** The host may raise; it propagates from `workspace()`.

**Degradation.** A `nil` return makes the `Workspace`'s tree `nil`. Its elements are not mounted
under a real tree, and later calls go to `nil`. Nothing reports it.

### `abi.workspace.call(tree, operation, ...)`

One entry for every operation on an open workspace.

| Argument | Type | Required | Meaning |
|---|---|---|---|
| `tree` | string | yes | The id from `abi.workspace.open`. |
| `operation` | string | yes | One of the operations below. |
| `...` | depends | depends | The operation's arguments. |

The operations the library sends:

| `operation` | Arguments | Sent by |
|---|---|---|
| `"status"` | `id: string`, `text: string` | `Workspace:status` |
| `"title"` | `text: string` | `Workspace.title` setter |
| `"enable"` | `command: string`, `on: boolean` | `Workspace:enable` |
| `"focus"` | `pane: string` | `Workspace:focus` |
| `"close"` | (none) | `Workspace:close` |
| `"prompt"` | `label: string`, `default: string`, `callback: function(value, ok)` | `Workspace:prompt` |
| `"confirm"` | `text: string`, `callback: function(ok)` | `Workspace:confirm` |

The two callbacks are Lua functions passed directly to the host, not registered with
`abi.callback`. `value` is a string; `ok` is `true` when the player accepted. `Workspace:prompt`
passes `nil` to the package's callback when `ok` is false, and `Workspace:confirm` passes `true` or
`false`.

**Returns.** Ignored, except that the host must call the callbacks above.

**Errors.** The host may raise; it propagates from the `Workspace` method.

**Degradation.** A no-op for `status`, `title`, `enable`, `focus` and `close` is silent. For
`prompt` and `confirm`, a host that returns `nil` from the call gets the cancel at once: the callback
receives `nil` for `prompt` and `false` for `confirm`. A host that shows a prompt and calls back later
must return a non-nil value, or the cancel comes first. A host that cannot show a prompt should call
the callback with a cancel (`ok` false) or return nothing.

---

## Degradation reports

[Back to index](#index)

The Lua library does not report degraded items. It has no equivalent of `abi.gmcp.supportReport`,
and a degraded `Joystick`, `Lights`, `Viewscreen` or animation is not recorded for the client. A
Lua host need not provide `abi.gmcp`.

---

## Data shapes

Each shape lists every field. "Optional" means the library may omit it.

### S1. Window spec (`abi.wm.window` `spec`, `abi.wm.op` `"spec"` `arg`)

Built by `specOf` in `src/window.lua`. Every key the package gives is copied unchanged. The keys the
library itself converts:

| Field | Type | Optional | Meaning |
|---|---|---|---|
| `id` | string | yes | The window id, as the package gave it. Absent when none was given. |
| `title` | string | yes | The title. |
| `surface` | string | yes | `"tile"`, `"dock"`, `"float"`, `"tab"`, `"overlay"`, `"fullscreen"` or `"window"`. |
| `dock` | string | yes | `"left"`, `"right"`, `"top"` or `"bottom"`. |
| `tabGroup` | string | yes | The tab group name. |
| `size` | `{ w, h }` | yes | Converted: lengths as strings. |
| `min` | `{ w, h }` | yes | As `size`. |
| `max` | `{ w, h }` | yes | As `size`. |
| `at` | `{ x, y }` | yes | Converted: lengths as strings. |
| `resizable`, `closable`, `minimisable`, `snap` | boolean | yes | Passed unchanged. |
| `role` | string | yes | Passed unchanged. The library does not read it. |
| `label` | string | yes | Passed unchanged. Not read by the library. |
| `variants` | table | yes | Each variant maps to a partial WindowSpec, converted the same way. |

### S2. Length

A string, such as `"80c"`, `"50%"` or `"1fr"`. A number is converted to `"<n>c"`. The library
passes the string unchanged; the host parses it.

### S3. Node spec

Built by `Element:_node()` in `src/element.lua`. Containers add `children`.

| Field | Type | Optional | Meaning |
|---|---|---|---|
| `id` | string | no | The element's id, unique within the package. |
| `widget` | string | no | A widget name, such as `"label"`, `"gauge"`, `"button"`, `"stack"`, `"row"`, `"console"` (S15). |
| `props` | table | no | The element's props, by host name (for example `value`, `max`, `text`; `items` is renamed `rows`). |
| `on` | table | no | Event name to EventBinding (below). |
| `bind` | table | yes | Property name to a source string (S5 `bind`). |
| `layout` | LayoutMap (S4) | yes | Layout, when any is set. |
| `children` | sequence of NodeSpec | yes | Containers only. |

EventBinding: `{ callback = string, command = string, args = table }`, each optional. `callback` is
the `abi.callback` id, given to every catalogue event for the widget. `command` and `args` come from
a verb: the host runs the command as typed input and substitutes `args` into the `{name}`
placeholders.

### S4. Layout map

Sent as `layout` in S3, and in `set_layout` (S5).

| Field | Type | Meaning |
|---|---|---|
| `hidden` | boolean | `true` when the element is not visible. |
| `w`, `h` | Length | Size. |
| `min_w`, `min_h`, `max_w`, `max_h` | Length | Bounds. |
| `weight` | number | Share of the free space (`grow`). |
| `gap`, `pad` | Length | Spacing. |
| `overflow`, `collapse`, `order` | any | Passed as given. |
| `dir` | string | `"row"`, `"col"` (containers) or `"grid"`. Windows use `"col"`. |
| `cols` | number | Grid columns. |

### S5. Patch operations (`abi.wm.patch` `patches`)

Each item is one of these. `node` is always a node id.

| `op` | Fields | Meaning |
|---|---|---|
| `"set_prop"` | `node: string`, `prop: string`, `value: any` | Set a prop. `value` is `nil` when the library unsets it, so the key is absent. The prop `"scope"` carries the variable map of a computed value: `{ name = source }`. |
| `"bind"` | `node: string`, `prop: string`, `value: string` | Bind a prop to a source. `value` is one of `"gmcp:<path>"`, `"data:<path>"`, `"var:<name>"`, `"cmcp:<...>"`, or `"=<expr>"` for a computed expression. `""` removes the binding. |
| `"set_layout"` | `node: string`, `layout: LayoutMap` | Replace the node's layout (the whole map, so far). |
| `"replace"` | `node: string`, `sub: NodeSpec` | Replace the node with a new subtree. |
| `"insert"` | `node: string` (the parent), `sub: NodeSpec`, `index: number` | Insert a child. `index` is `-1` for the end. |
| `"remove"` | `node: string` | Remove the node and its subtree from its parent. |

### S6. Position

`{ x = Length, y = Length }`, used by the `"float"` window op.

### S7. Animation options

`tween` options (`abi.anim.tween` `opts`), sent with all five fields:

| Field | Type | Default | Meaning |
|---|---|---|---|
| `ms` | number | `200` | Duration, 0 to 5000. |
| `ease` | string | `"outCubic"` | An easing name: `linear`, `smooth`; `in`, `out` or `inOut` followed by `Quad`, `Cubic`, `Quart`, `Quint`, `Sine`, `Expo`, `Circ`, `Back`, `Elastic` or `Bounce`; `steps(n)` for n from 1 to 100; or `cubic(x1,y1,x2,y2)` with x values from 0 to 1. Unknown names raise `UNKNOWN_EASING` before the call. |
| `delay` | number | `0` | Milliseconds before the tween starts. |
| `loop` | number | `0` | Repeats after the first run. `-1` repeats for ever. |
| `yoyo` | boolean | `false` | Runs back and forth on each loop. |

`effect` options (`abi.anim.effect` `opts`), sent with both fields:

| Field | Type | Default | Meaning |
|---|---|---|---|
| `period` | number | `1000` | Milliseconds per cycle. |
| `ms` | number | `0` | Total time. `0` runs until stopped. Not range-checked by the Lua library. |

### S8. States map

Not used by the Lua library.

### S9. Support report item

Not used by the Lua library. See "Degradation reports".

### S10. Host event table (`abi.callback` function argument)

| Field | Type | Meaning |
|---|---|---|
| `tree` | string | The tree the node is in. |
| `node` | string | The node's id. |
| `name` | string | The host's event name. The library maps `click` to `click` (and also delivers it as `press`) and passes `pick`, `select`, `change`, `submit`, `toggle`, `resize`, `key` and `link` unchanged. Any other name passes through. |
| `value` | any | The event's value. |

### S11. Window-manager event (`abi.wm.on` handler argument)

What a `WindowManager:on` handler receives. The library wraps the host's event:

| Field | Type | Meaning |
|---|---|---|
| `type` | string | The host event's `kind`, such as `"window"`. |
| `target` | `nil` | Always `nil` for window-manager events. |
| `value` | table | The host event, unchanged (below). |
| `head` | string | The host event's `head`, if any. |
| `stopPropagation` | function | No effect for window-manager events. |

The library reads these fields of the host event: `kind` (string), `detail` (string), `window`
(window id) and `head` (string). A host event with `kind = "window"`, `detail = "close"` and
`window = <id>` disposes that `Window` on the package side.

Element events that reach the window manager (after bubbling) arrive here in the event shape below,
with `type` set to the mapped event name.

**Event** (what `el:on` handlers and bubbled events receive):

| Field | Type | Meaning |
|---|---|---|
| `type` | string | The mapped event name. A host click is delivered twice, once as `"click"` and once as `"press"`, each in its own table (see Known gaps). |
| `target` | Element, Window or `nil` | The element the event came from. |
| `value` | any | The event's value. |
| `contact` | any | Set for `pick` (equal to `value`). |
| `item` | any | Set for `select` (equal to `value`). |
| `stopPropagation` | function | Call as `evt:stopPropagation()` to stop the bubble. |

### S12. Window-manager info (`abi.wm.info` result)

| Field | Type | Optional | Meaning |
|---|---|---|---|
| `console` | `{ id = string, tree = string }` | no | The game text window. `wm.console` mounts on it. |
| `windows` | sequence of `{ id, title, surface, z, screen }` | no | The windows. The library reads `id`, `title`, `surface`, `z` and `screen`. |
| `current` | string | no | The current screen's name. |
| `heads` | sequence | yes | The display heads. Passed to the package unchanged. |

`reducedMotion` is not read by the Lua library.

### S13. Window create result (`abi.wm.window` result)

`{ id = string, tree = string }`.

### S14. Theme shapes

ThemeSpec (`abi.wm.theme.register` `spec`; `overrides` of `theme.extend` is a partial one):

| Field | Type | Optional | Meaning |
|---|---|---|---|
| `name` | string | no (register) | The theme's name. |
| `roles` | table: role name to colour string | yes | Colour roles, such as `p` and `bg`. |
| `fonts` | table: role name to font string | yes | Fonts by role. |
| `shapes` | table: name to string | yes | Named shapes. |
| `sounds` | table: event name to string | yes | Sound cues. |
| `states` | table: state name to `{ role = colour }` | yes | Named states, such as `normal` and `red`. |
| `inset` | table | yes | The library passes it unchanged and never reads it. Its meaning is not defined in `src/`. |

Theme info (`abi.wm.theme.get(name)`): the same fields as ThemeSpec, without `inset`.

Current theme info (`abi.wm.theme.get()`): `{ current = string, state = string }`.

### S15. Catalogue (`abi.catalogue` result)

A table: widget name to a list of event-name strings. The widget names the library sends are:

| Widget name sent | Built by | Kind sent |
|---|---|---|
| `"label"` | `Label`, and the text of `Gauge`, `Bar`, `Joystick`, `Lights`, `Graph` | `label` |
| `"console"` | `Console`, `Log`, `Textport`, and the game text (`wm.console`) | `console` |
| `"gauge"` | `Gauge`, `Bar` | `gauge` |
| `"button"` | `Button`, `Toggle`, the buttons of `Slider` | `button` |
| `"input"` | `Input` | `input` |
| `"list"`, `"tree"`, `"table"` | `List`, `Tree`, `Table`, `Viewscreen` | `list`, `tree`, `table` |
| `"map"`, `"radar"`, `"image"`, `"scene"`, `"editor"`, `"elbow"`, `"band"` | the widget of that name | the same |
| `"menubar"`, `"statusbar"` | `Menubar`, `Statusbar` | the same |
| `"stack"`, `"grid"`, `"split"`, `"tabs"`, `"frame"`, `"row"` | containers, the window root (`"stack"`) and the slider row (`"row"`) | the same |

The library does not read the list of kinds the host can draw, and it does not check these names
against the catalogue. It reads only the event names that `abi.catalogue()` gives for each name.

### S16. Workspace spec (`abi.workspace.open` `spec`)

| Field | Type | Meaning |
|---|---|---|
| `id` | string | The workspace id, or `""`. |
| `title` | string | The title. |
| `menus` | sequence of Menu | Menus. |
| `panes` | Pane | The pane tree. |
| `status` | sequence of `{ id, text }` | Status segments. |
| `keymap` | table: key to command string | Keys that run menu commands. |

Menu: `{ label = string, items = sequence of MenuItem }`. MenuItem: `{ label = string, cmd = string,
key = string, sep = boolean }`. `cmd` and `key` are `""` when absent.

Pane: a leaf `{ id = string, node = NodeSpec }`, or a branch `{ id = string, dir = string, sizes =
sequence of Length, children = sequence of Pane }`. `dir` is `"row"` or `"col"`, from `"column"` in
the package's spec. `sizes` defaults to `"1fr"` for each child.

### S17. Workspace event (`abi.workspace.open` `onEvent` argument)

| Field | Type | Meaning |
|---|---|---|
| `name` | string | `"workspace.<type>"`. The library strips the prefix. |
| `value` | any | The event's value. |

The library treats `type` `"command"` specially: the handler's `command` field is the value. Other
types are passed to handlers unchanged. The source does not name the types the host sends.

### S18. Errors (`CairnError`)

A table `{ name = "CairnError", code = string, message = string }`, raised with `error()`, with a
`__tostring` metamethod. The codes are the same as the JavaScript edition's, except that the Lua
library does not raise `UNSUPPORTED_PROPERTY`, `UNKNOWN_STATE`, `UNKNOWN_ORIENTATION` or
`TEXTPORT_ALWAYS_VISIBLE`. It does not raise `ABI_MISMATCH` (there is no version check).

Only the library raises these codes. None comes from the host boundary.

### S19. Version fields

None. The Lua library exposes no version fields and no `manifest.json`.

---

## Versions

The Lua library has no ABI version. It does not read `abi.version`, and no host declares one. The
cairn version and the engine requirement are not stated in the Lua library. Consequently a host
for this library cannot be refused at load for a wrong shape: a missing or differently shaped entry
fails at the first call that uses it.

For the ABI version of the shape both libraries share, see `cairn-js/docs/abi.md` (Versions). The
JavaScript edition declares `17`. The Lua library's entries are the subset of that ABI listed above,
and they have not been checked against version 17 by any mechanism in this repository.

---

## Porting

A new host is one file, `hosts/cairn.<host>.lua`, that returns the `abi` table, and one line change in
`src/host.lua`.

### What must exist to load

The library will not load without these. They are the only calls made at load:

| Entry | Why |
|---|---|
| `abi.wm.on` (a function) | Called at load by `M.wm:_subscribe()`. |
| `abi.install` (a function) | Called last, by `src/init.lua`. |

### What must exist to show a window

Needed for the first window with an element in it:

| Entry | Why |
|---|---|
| `abi.wm.info` | Read for `console`, `current`, and the window getters. |
| `abi.wm.window` | Creates the window. Must return `{ id, tree }`. |
| `abi.wm.patch` | Applies every change. |
| `abi.catalogue` | Read on every node build. |
| `abi.callback` | Its id goes into every node's `on` table. |

### What may be stubbed, and with what

| Entry | Neutral stub | Effect |
|---|---|---|
| `abi.anim` | `{ available = false, tween = fn, effect = fn, stop = fn, pause = fn, resume = fn, done = fn }` with no-op functions | All animation degrades to the end state. Nothing is reported. |
| `abi.wm.theme.get` | `function(name) return { current = name or "plain", state = "normal", roles = {}, fonts = {}, shapes = {}, sounds = {}, states = {} } end` | Themes read as empty. |
| `abi.wm.theme.set`, `theme.state` | no-op | Theme changes are ignored. |
| `abi.wm.theme.register`, `theme.extend` | return the name given | The theme exists in name only. |
| `abi.wm.data.get` | returns `nil` | Package data reads as empty. |
| `abi.wm.data.set`, `abi.wm.op`, `abi.wm.focus`, `abi.wm.show`, `abi.wm.screen`, `abi.wm.tile` | no-op | Window and screen changes are ignored. |
| `abi.wm.frame` | returns `nil` | No frame is drawn. |
| `abi.wm.on` | no-op | No window-manager events. Windows are never disposed on close. |
| `abi.catalogue` | returns `{}` | Nodes request no events. |
| `abi.log` | no-op | Failed patches are silent. |
| `abi.install` | must be a real function | A no-op hides the API from packages. Do not stub it. |
| `abi.wm.window` | must return `{ id, tree }` | Cannot be stubbed silently. A stub that returns `{ id = spec.id or "", tree = "" }` runs but draws nothing. |
| `abi.wm.patch` | must exist | A no-op runs but draws nothing. |
| `abi.workspace.open` | returns `""` | Workspaces draw nothing. |
| `abi.workspace.call` | calls `callback(nil, false)` for `prompt` and `callback(false)` for `confirm`, no-op otherwise | Prompts cancel at once instead of waiting. |

The entries `abi.gmcp`, `abi.el` and `abi.version` are not required by the Lua library. A port for it
need not provide them.

## Entries the library does not call

[Back to index](#index)

The JavaScript host file (`hosts/cairn.wpmu.js`) defines the entries below. No module in `src/*.lua`
calls them (checked by searching `abi.` across `src/`). A Lua host need not provide them.

| Entry | Reason it is absent from the library |
|---|---|
| `abi.version` | The Lua library has no ABI version check (see Versions). |
| `abi.el.set`, `abi.el.setState`, `abi.el.bind` | The Lua library has no element-state API and sends bindings as `bind` operations inside `wm.patch`. |
| `abi.gmcp.supportReport` | The Lua library reports no degraded items. |
| `abi.wm.attention` | No module flags a window. |

## Not in the ABI

Host entries that cairn does not call. The list is the same as the JavaScript edition's
(`cairn-js/docs/abi.md`, "Not in the ABI"), with the entries above removed from it. In short: the
window-manager chrome, the native element model, the package's storage, network and permission
calls, the world and session layers, the player's settings, and host stubs that throw. An
entry moves into the lists above when a widget, animation or workspace needs it.

## The contract

- The table shape is fixed: the nesting and the names above. A port provides the same shape for the
  entries it uses.
- A port may add entries. The library uses only the ones above.
- An entry the host cannot provide is stubbed as described in Porting. It must still exist, unless
  the section above says it may be absent.
- Arguments are forwarded unchanged by the reference host. Return values are whatever the host
  returns; the library validates them only where it reads them, as the sections above state.
- `abi.anim.available` is a boolean the reference host computes once, when its file loads. The library
  reads it at each animation call.
- A `nil` argument is passed as `nil`. The JavaScript edition passes `undefined` at the same place, and
  `null` for "float" with no position. Where the two differ in what the host receives, the entry says so.

## Known gaps

Found while checking this document against the source. Each is a fact about the library or the
reference host. "Fixed in this document" means the document now states the real behaviour; the source
is unchanged.

1. **The old document said the Lua shape is the same as the JavaScript one.** It is not. The
   JavaScript host defines `version`, `el`, `gmcp` and `timer`; the Lua library requires none of
   `version`, `el` or `gmcp`, and uses `timer` only through the host services (services.md). Corrected above.
2. **There is no ABI version check.** `src/` never reads `abi.version`. A host of any shape loads, and
   a wrong entry fails at its first call. The Lua library refuses nothing at load.
3. **There is no version declaration.** The reference Lua host has no `version` field, the library
   has no `cairn.version`, `cairn.abi` or `requiresEngine`, and no `manifest.json` exists in this
   repository.
4. **A host click is also a `press`.** `M.uiToApi` maps the host's `click` to `click`, and
   `M.onUIEvent` (`src/core.lua`) then sends the event to `click` listeners and to `press` listeners,
   so both names work. The JavaScript edition keeps `press` as an alias the same way.
5. **The slider's buttons work.** `SliderElement:_init` listens for `"click"` on its plus and minus
   buttons (`src/widgets.lua`), and a host click reaches them (see 4). The behaviour tests cover it.
6. **The library subscribes to no lifecycle events.** `Element:_node` requests only the catalogue's
   events. `change`, `show` and `hide` are not requested for any node, as the JavaScript edition does.
7. **There are no element states.** `src/element.lua` has no `state` method, and no `hover` emulation.
   The JavaScript edition's hover emulation and `Element.state` have no Lua counterpart.
8. **A gauge's `vertical` sends `orientation = "vertical"`.** `M.Gauge` calls
   `g:_apply("orientation", "vertical")` (`src/widgets.lua`), as the JavaScript edition does. A bar sends
   `orientation = "horizontal"`. The Lua gauge does not validate `orientation` and does not map `label`
   to `text`.
9. **The graph is text.** `GraphElement` is a `label` of block characters. It does not use the host's
   `graph` widget, which the JavaScript edition does.
10. **No reduced-motion check.** `abi.wm.info().reducedMotion` is never read. Tweens and effects run
    under reduced motion, unlike the JavaScript edition.
11. **Animation checks are missing.** The Lua library does not refuse property names outside the
    animatable list, and it does not range-check `ms` in `effect`.
12. **`sequence` does not hold handles.** Each tween and effect starts its host call when it is made,
    so `sequence` only chains `onDone` callbacks and every handle runs at once. The JavaScript edition
    holds each later handle until the one before it finishes.
13. **A `nil` animation id finishes the handle.** If `abi.anim.tween` or `abi.anim.effect` returns `nil`,
    the handle finishes at once and `abi.anim.done` is not called. `stop`, `pause` and `resume` then
    never reach the host, since the handle is already done.
14. **`stop` does not jump.** `AnimHandle:stop` passes `finish` to the host and does not jump itself,
    although the comment above it says it does. The comment is corrected in the source (see the report).
15. **Degraded items are not reported.** No `reportDegraded` exists in Lua, so `Joystick`, `Lights`,
    `Viewscreen` and the animation fallback are not sent to the client.
16. **Patches are sent per call.** `core.queue` flushes at once when no `batch` is open, so each property
    set is one `wm.patch` call. The JavaScript edition sends one batch per turn.
17. **Absent values are `nil`, not `null`.** A `set_prop` that unsets a prop sends no value (the key is
    absent). `Window:float()` with no position sends `nil`. The JavaScript edition sends `null` in both
    places.
18. **No textport guard.** `TEXTPORT_ALWAYS_VISIBLE` exists only in the JavaScript edition.
19. **`callback` returning `nil` is retried.** `M.dispatcher()` asks the host again for each node, so a
    host that returns `nil` once receives many callback registrations. The JavaScript edition does not
    retry (its `null` check is strict).
20. **`wm.on` event kinds are not defined in the source.** The Lua docstring in `src/wm.lua` lists
    `window`, `screen`, `focus`, `theme` and `head`. The library reads `kind`, `detail`, `window` and
    `head` only.
21. **Workspace event types are not defined in the source.** Only `"command"` is handled specially.
22. **Node ids are not unique across trees.** A window's root is `root:<key>`, where `<key>` is the
    window's `id` or a generated `w<n>` (`src/window.lua`), so two windows' roots differ. Package-chosen
    ids can still collide across windows, since `abi.anim.*` names a node by id alone.
23. **`inset` in ThemeSpec is never read.** Its shape and meaning are not defined in `src/`.
24. **The reference host's `abi.log` and `abi.install` are not guarded.** `log` indexes `host.log[level]`
    and `install` iterates `api` with `pairs`; both raise on a missing host table.
25. **The `wm.on` subscription happens at load.** A host that cannot provide `abi.wm.on` cannot load the
    library at all. This is the same as the JavaScript edition, but the Lua library has no version
    check to explain the failure.

## 3D models (optional)

### `abi.mud3d`

`load(source)`, `unload(id)` and optionally `configure(options)`: the host's own 3D renderer
(`wpmu.ui._raw.mud3d`), with the `mud3d` widget. `nil` when the host has none; `cairn.mud3d` then draws models
itself where `abi.canvas` is true. The full contract is in [mud3d.md](mud3d.md#host-abi).
