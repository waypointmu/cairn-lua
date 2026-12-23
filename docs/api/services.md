# services

Source: `src/services.lua`.

## `store`

*value*

The package's key/value store. Each call takes an optional last argument, a function called with the
result; without it the call waits and returns the result.


```lua
M.store = {}
```

### `store.get`

Reads a key.

- `key`: string The key.
- `callback`: function|nil Called with the value, or nil when there is none.
- Returns: any The value, when no callback is given.
- Raises: UNSUPPORTED
```lua
local settings = cairn.store.get("settings")
```

```lua
function M.store.get(key, callback)
```

### `store.set`

Writes a key.

- `key`: string The key.
- `value`: any A JSON-able value.
- `callback`: function|nil Called when written.

```lua
function M.store.set(key, value, callback)
```

### `store.delete`

Deletes a key.

- `key`: string The key.
- `callback`: function|nil Called when deleted.

```lua
function M.store.delete(key, callback)
```

### `store.keys`

Lists keys, optionally by prefix.

- `prefix`: string|nil The prefix.
- `callback`: function|nil Called with the list.
- Returns: table The keys, when no callback is given.

```lua
function M.store.keys(prefix, callback)
```

## `triggers`

*value*

Triggers and aliases on the game's lines and the player's typed lines. The spec is the host's: `pattern`, `style`
("regex", "substr", "exact", "begin"), `kind` ("line", "prompt", "alias"), `name`, `group`, `priority`, `shots`, and `fn`.


```lua
M.triggers = {}
```

### `triggers.add`

Adds a trigger or alias.

- `spec`: table The trigger.
- Returns: any A handle for `remove` and `enable`.
- Raises: UNSUPPORTED
```lua
local h = cairn.triggers.add({ pattern = "^You are hungry", style = "regex", fn = function() cairn.log("info", "hungry") end })
```

```lua
function M.triggers.add(spec)
```

### `triggers.remove`

Removes a trigger.

- `handle`: any From `add`.

```lua
function M.triggers.remove(handle)
```

### `triggers.enable`

Turns a trigger on or off.

- `handle`: any From `add`.
- `on`: boolean Whether it is on.

```lua
function M.triggers.enable(handle, on)
```

## `line`

*value*

The line a trigger is handling now (valid only inside a trigger's function).


```lua
M.line = {}
```

### `line.text`

The text of the line.

- Returns: string

```lua
function M.line.text()
```

### `line.gag`

Keeps the line out of the main text.


```lua
function M.line.gag()
```

## `pkg`

*value*

The package manager's settings window (`wpmu.pkg.settings`).


```lua
M.pkg = { settings = {} }
```

## `session`

*value*

The game session of this world.


```lua
M.session = {}
```

### `session.gameType`

The world's game type, as the host gives it (`type`, `family`, `name`, `source`, `confidence`, `detected`).

- Returns: table

```lua
function M.session.gameType() return fnOf(abi.session, "gameType", "session.gameType", "session")() end
```

### `session.setGameType`

Changes the world's game type (not for packages: the host may refuse).

- `gameType`: string The type.

```lua
function M.session.setGameType(gameType) return fnOf(abi.session, "setGameType", "session.setGameType", "session")(gameType) end
```

### `session.character`

The character name of the session, or nil.

- Returns: string|nil

```lua
function M.session.character() return fnOf(abi.session, "character", "session.character", "session")() end
```

### `session.charset`

The session's character set.

- Returns: string

```lua
function M.session.charset() return fnOf(abi.session, "charset", "session.charset", "session")() end
```

### `session.latency`

The measured round-trip time.

- Returns: number

```lua
function M.session.latency() return fnOf(abi.session, "latency", "session.latency", "session")() end
```

### `session.capture`

Sends commands quietly and gives the game's reply lines.

- `cmds`: string|table One command or a list.
- `opts`: table|nil The host's options (`color`, `timeout` ...).
- `callback`: function|nil Called with the lines.
- Returns: table The lines, when no callback is given.

```lua
function M.session.capture(cmds, opts, callback)
```

## `sessions`

*value*

Sessions of other worlds, for client-level extensions.


```lua
M.sessions = {}
```

### `sessions.get`

One world's session, as the host gives it.

- `world`: string The world's name.
- Returns: table

```lua
function M.sessions.get(world) return fnOf(abi.sessions, "get", "sessions.get", "session")(world) end
```

### `sessions.reconnect`

Reconnects a world with a login.

- `world`: string The world's name.
- `opts`: table `{ login = { user, password, template } }`.
- `callback`: function|nil Called when done.

```lua
function M.sessions.reconnect(world, opts, callback)
```

## `gmcp`

*value*

GMCP: what the game has sent. `supports.add(entry)` asks the game to send a package (it needs the permission).


```lua
M.gmcp = { supports = {} }
```

### `gmcp.on`

Listens to a GMCP message name.

- `name`: string The package name, such as "Char.Vitals".
- `fn`: function Called with the host's arguments.
- Returns: any A handle for `off`.

```lua
function M.gmcp.on(name, fn) return fnOf(abi.gmcp, "on", "gmcp.on", "gmcp")(name, fn) end
```

### `gmcp.off`

Stops a GMCP listener.

- `handle`: any From `on`.

```lua
function M.gmcp.off(handle) return fnOf(abi.gmcp, "off", "gmcp.off", "gmcp")(handle) end
```

### `gmcp.get`

The current value at a path such as "Char.Vitals", or nil.

- `path`: string The path.
- Returns: any

```lua
function M.gmcp.get(path) return fnOf(abi.gmcp, "get", "gmcp.get", "gmcp")(path) end
```

### `gmcp.tree`

The whole GMCP tree of the session.

- Returns: table

```lua
function M.gmcp.tree() return fnOf(abi.gmcp, "tree", "gmcp.tree", "gmcp")() end
```

### `gmcp.replayed`

Whether the value under `name` arrived before this package started.

- `name`: string The name.
- Returns: boolean

```lua
function M.gmcp.replayed(name) return fnOf(abi.gmcp, "replayed", "gmcp.replayed", "gmcp")(name) end
```

## `msdp`

*value*

MSDP: the variables the game reports (the permission `gmcp:MSDP`).


```lua
M.msdp = {}
```

### `msdp.on`

Calls `fn(name, value)` for every variable the game reports.

- `fn`: function The listener.
- Returns: any A handle for `off`.

```lua
function M.msdp.on(fn) return fnOf(abi.msdp, "on", "msdp.on", "msdp")(fn) end
```

### `msdp.off`

Ends a listener made by `on`.

- `handle`: any From `on`.

```lua
function M.msdp.off(handle) return fnOf(abi.msdp, "off", "msdp.off", "msdp")(handle) end
```

### `msdp.get`

The latest value of a variable, or with no name a table of all of them.

- `name`: string|nil The variable.
- Returns: any

```lua
function M.msdp.get(name) return fnOf(abi.msdp, "get", "msdp.get", "msdp")(name) end
```

### `msdp.send`

Sends one variable to the game.

- `name`: string The variable.
- `value`: any The value.

```lua
function M.msdp.send(name, value) return fnOf(abi.msdp, "send", "msdp.send", "msdp")(name, value) end
```

## `events`

*value*

The client's event bus: "world.opened", "world.connected" and the rest the host names.


```lua
M.events = {}
```

### `events.on`

Listens to an event.

- `name`: string The event name.
- `fn`: function Called with the event.
- Returns: any A handle for `off`.

```lua
function M.events.on(name, fn) return fnOf(abi.events, "on", "events.on", "events")(name, fn) end
```

### `events.off`

Stops a listener.

- `handle`: any From `on`.

```lua
function M.events.off(handle) return fnOf(abi.events, "off", "events.off", "events")(handle) end
```

## `perm`

*value*

Permissions.


```lua
M.perm = {}
```

### `perm.has`

Whether a capability is allowed now. False when the host cannot say (it has no `has`); `request` then asks.

- `capability`: string The capability, such as "ui:bar".
- Returns: boolean

```lua
function M.perm.has(capability)
```

### `perm.request`

Asks the player for a capability, with the reason shown.

- `capability`: string The capability.
- `why`: string The reason.
- `callback`: function|nil Called with true or false.
- Returns: boolean True when allowed, when no callback is given.

```lua
function M.perm.request(capability, why, callback)
```

## `worlds`

*value*

The player's worlds and what GMCP+ presents in one.


```lua
M.worlds = { fields = {} }
```

### `worlds.list`

Every world: a list of `{ name, id, group, connected, ... }`.

- Returns: table

```lua
function M.worlds.list() return fnOf(abi.worlds, "list", "worlds.list", "worlds")() end
```

### `worlds.get`

One world by name, or nil.

- `name`: string The name.
- Returns: table|nil

```lua
function M.worlds.get(name) return fnOf(abi.worlds, "get", "worlds.get", "worlds")(name) end
```

### `worlds.getField`

A field of a world (see `fields.register`).

- `world`: string The world.
- `id`: string The field.
- Returns: any

```lua
function M.worlds.getField(world, id) return fnOf(abi.worlds, "getField", "worlds.getField", "worlds")(world, id) end
```

### `worlds.setField`

Sets a field of a world (nil clears it).

- `world`: string The world.
- `id`: string The field.
- `value`: any The value.

```lua
function M.worlds.setField(world, id, value) return fnOf(abi.worlds, "setField", "worlds.setField", "worlds")(world, id, value) end
```

### `worlds.gplus`

What GMCP+ presents in a world now: `{ active, layout, views }`.

- `world`: string|nil The world; a world package asks about its own.
- Returns: table

```lua
function M.worlds.gplus(world) return fnOf(abi.world, "gplus", "worlds.gplus", "worlds")(world) end
```

## `screens`

*value*

Pages the client shows for a package, such as the layouts window.


```lua
M.screens = {}
```

### `screens.available`

Whether this client can show pages.

- Returns: boolean

```lua
function M.screens.available()
```

### `screens.register`

Registers a page.

- `spec`: table `{ id, title, ... }`.

```lua
function M.screens.register(spec) return fnOf(abi.screens, "register", "screens.register", "screens")(spec) end
```

### `screens.show`

Shows a page in a world.

- `id`: string The page.
- `world`: string|nil The world.
- `callback`: function|nil Called when shown.

```lua
function M.screens.show(id, world, callback) return fnOf(abi.screens, "show", "screens.show", "screens")(id, world, callback) end
```

### `screens.post`

Sends data to a page.

- `id`: string The page.
- `data`: any The data.
- `world`: string|nil The world.

```lua
function M.screens.post(id, data, world) return fnOf(abi.screens, "post", "screens.post", "screens")(id, data, world) end
```

### `screens.unregister`

Removes a page.

- `id`: string The page.

```lua
function M.screens.unregister(id) return fnOf(abi.screens, "unregister", "screens.unregister", "screens")(id) end
```

## `bar`

*value*

The bar of buttons above the input line (the permission `ui:bar`).


```lua
M.bar = {}
```

### `bar.set`

Sets the bar with an id: `{ title, order, items }`.

- `id`: string The id.
- `spec`: table The bar.
- `opts`: table|nil The host's options.

```lua
function M.bar.set(id, spec, opts) return fnOf(abi.bar, "set", "bar.set", "bar")(id, spec, opts) end
```

### `bar.remove`

Removes it.

- `id`: string The id.
- `opts`: table|nil The host's options.
- Returns: boolean False when there was none.

```lua
function M.bar.remove(id, opts) return fnOf(abi.bar, "remove", "bar.remove", "bar")(id, opts) end
```

## `menu`

*value*

A section of the client's menu (the permission `ui:client`).


```lua
M.menu = { section = {} }
```

## `arrangement`

*value*

The arrangement of panels and widgets of a world (the permission `ui:arrangement`).


```lua
M.arrangement = {}
```

### `arrangement.get`

The world's arrangement as a table.

- `opts`: table|nil `{ world }`.
- Returns: table

```lua
function M.arrangement.get(opts) return fnOf(abi.arrangement, "get", "arrangement.get", "arrangement")(opts) end
```

### `arrangement.set`

Replaces the world's arrangement.

- `a`: table The arrangement.
- `opts`: table|nil `{ world }`.

```lua
function M.arrangement.set(a, opts) return fnOf(abi.arrangement, "set", "arrangement.set", "arrangement")(a, opts) end
```

### `arrangement.legacy`

Arrangements older builds left under other names, for a one-time import.

- `opts`: table|nil `{ world }`.
- Returns: table

```lua
function M.arrangement.legacy(opts) return fnOf(abi.arrangement, "legacy", "arrangement.legacy", "arrangement")(opts) end
```

### `arrangement.capabilities`

What this client can do with an arrangement.

- Returns: table

```lua
function M.arrangement.capabilities() return fnOf(abi.arrangement, "capabilities", "arrangement.capabilities", "arrangement")() end
```

## `exec`

*value*

Programs the player allowed.


```lua
M.exec = {}
```

### `exec.run`

Runs a program the player allowed.

- `spec`: table `{ path, args, ... }`.
- `callback`: function|nil Called with the result.
- Returns: table The result, when no callback is given.

```lua
function M.exec.run(spec, callback) return fnOf(abi.exec, "run", "exec.run", "exec")(spec, callback) end
```

## `dialog`

*value*

The system's file panels.


```lua
M.dialog = {}
```

### `dialog.available`

Whether the panels exist in this client (and are allowed).

- Returns: boolean

```lua
function M.dialog.available()
```

### `dialog.readFile`

Reads a file the player chose.

- `path`: string The file.
- `callback`: function|nil Called with the file.
- Returns: any The file, when no callback is given.

```lua
function M.dialog.readFile(path, callback) return fnOf(abi.dialog, "readFile", "dialog.readFile", "dialog")(path, callback) end
```

### `dialog.form`

Shows a form dialog (labelled with this package); `callback({button, values, cancelled})` is called when it closes
(without a callback the call waits, in the script's own body). `spec`: {id, title, description, fields = {{id, kind, label,
hint, help, value, options, min, max, pattern, required, disabled}}, buttons = {{id, label, default, cancel, keepOpen}},
values, onChange = function(values, fieldId) -> {values, errors, fields, message}}. kind is text, password, number,
textarea, check, choice, list, color, label, separator or button.

- `spec`: table The form.
- `callback`: function|nil Called with the result.
- Returns: table The result, when no callback is given.

```lua
function M.dialog.form(spec, callback) return fnOf(abi.dialog, "form", "dialog.form", "dialog")(spec, callback) end
```

### `dialog.update_form`

Updates an open form, named by its `spec.id`: {values, errors, fields, message}.

- `id`: string The form's id.
- `patch`: table The changes.

```lua
function M.dialog.update_form(id, patch) return fnOf(abi.dialog, "formUpdate", "dialog.update_form", "dialog")(id, patch) end
```

### `dialog.close_form`

Closes an open form, named by its `spec.id`; its call answers as cancelled.

- `id`: string The form's id.

```lua
function M.dialog.close_form(id) return fnOf(abi.dialog, "formClose", "dialog.close_form", "dialog")(id) end
```

### `dialog.raw`

The host's own dialog table, for `open` and `save` (their options are the host's).

- Returns: table

```lua
function M.dialog.raw() return need(abi.dialog, "dialog.raw", "dialog") end
```

## `target`

*function*

`ui.target(address)`: the one way to put an item on screen. The result is the host's handle.

- `address`: string The address, such as "client/shell:menu".
- Returns: table

```lua
function M.target(address) return fnOf(abi, "target", "target", "target")(address) end
```

## `raw`

*function*

The engine's raw window-manager and map-view primitives (`wpmu.ui._raw`: `wm`, `mapview`, `callback`, ...), for a
package that draws with them directly. They belong to the engine and may change; a package names them through
this one call.

- Returns: table

```lua
function M.raw() return need(abi.rawUi, "raw", "raw") end
```
