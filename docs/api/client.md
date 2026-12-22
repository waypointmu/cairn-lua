# client

Source: `src/client.lua`.

## `log`

*function*

Writes to the client's log.

- `level`: string "info", "warn" or "error".
- `text`: string The message, shown as plain text.
```lua
cairn.log("info", "ready")
```

```lua
function M.log(level, text)
```

## `client`

*value*

The client this script runs in. Ask about abilities in preference to names.


```lua
M.client = {}
```

### `client.info`

What the client is.

- Returns: table `name` (such as "mudlet", or "unknown"), `version` (text, or nil when the client does
not say), `maxBytes` (the most data a script should unpack or hash at once, or nil), `accepts` and
`capabilities` (see `accepts` and `capability`) and `abilities`, a table of booleans: files, timers, lines, prompt, input, connection, send,
feed, commands, overlay (a native panel), drop (files dropped on the client), load (run source text),
contain (run it restricted), and one for each pass-through group the host has (store, triggers, gmcp, msdp, events,
session, perm, worlds, screens, bar, menu, arrangement, exec, dialog, target); `languages`, the code forms it runs ("lua", "mpackage"); and `core`, the
libraries the client itself provides to whatever it runs, name to version (empty when none).

```lua
function M.client.info()
```

### `client.can`

Whether the client has an ability (a key of `info().abilities`). An unknown name is false.

- `ability`: string The ability name.
- Returns: boolean
```lua
if not cairn.client.can("contain") then warn("code runs with full access") end
```

```lua
function M.client.can(ability)
```

### `client.runs`

Whether the client runs code of a form: "lua" (see `cairn.scope`) or one of its own package
formats (see `cairn.native`).

- `form`: string The code form.
- Returns: boolean
```lua
if cairn.client.runs("mpackage") then cairn.native.install("mpackage", path) end
```

```lua
function M.client.runs(form)
```

### `client.on`

Listens for a client event. The only one is "drop": the player dropped files on the client, and
`fn(paths)` gets their paths, those dropped together in one list. Dropping does nothing by itself.

- `event`: string "drop".
- `fn`: function The listener.
- Returns: table A handle for `off`.
- Raises: UNKNOWN_EVENT, or UNSUPPORTED when the client cannot report dropped files.
```lua
cairn.client.on("drop", function(paths) cairn.log("info", paths[1]) end)
```

```lua
function M.client.on(event, fn)
```

### `client.off`

Stops a listener from `client.on`.

- `handle`: table The handle.
- Returns: boolean False when it was not listening.

```lua
function M.client.off(handle)
```

### `client.accepts`

Whether this client has a use for a kind of content. The host declares a list of "kind",
"kind/role" or "*"; a "kind" entry takes all its roles. A host that declares nothing takes nothing.
It says what is useful here, and grants nothing.

- `kind`: string Such as "package" or "help".
- `role`: string|nil Such as "package-help".
- Returns: boolean
```lua
if not cairn.client.accepts("reference") then hide(item) end
```

```lua
function M.client.accepts(kind, role)
```

### `client.capability`

Something the client or its Lua can do, named "family:name" or by a single word: "lua:5.1",
"api:mudlet", "sandbox" (it contains code), "gmcp-plus" (it speaks GMCP+).

- `name`: string The capability.
- Returns: string|boolean|nil Its version when the host states one, true when it has none, nil when
the client lacks it.

```lua
function M.client.capability(name)
```

## `fs`

*value*

Files on the player's machine. Paths use "/". Contained code never gets these.


```lua
M.fs = {}
```

### `fs.dataDir`

The folder this client profile keeps data in.

- Returns: string
- Raises: UNSUPPORTED on a client without files.

```lua
function M.fs.dataDir()
```

### `fs.read`

Reads a whole file.

- `path`: string The file.
- Returns: string|nil Its bytes, or nil when it cannot be read.
- Raises: UNSUPPORTED on a client without files.

```lua
function M.fs.read(path)
```

### `fs.write`

Writes a whole file, creating its folders.

- `path`: string The file.
- `data`: string The bytes.
- Raises: UNSUPPORTED on a client without files; an error when the file cannot be written.

```lua
function M.fs.write(path, data)
```

### `fs.remove`

Removes a file or an empty folder. Removing what is not there is not an error.

- `path`: string The file or folder.
- Raises: UNSUPPORTED on a client without files.

```lua
function M.fs.remove(path)
```

### `fs.list`

Lists the files under a path of the client's folder for this package.

- `path`: string The path.
- Returns: table A list of file names or entries, as the host gives them.
- Raises: UNSUPPORTED on a client without files or without listing.

```lua
function M.fs.list(path)
```

## `timer`

*value*

Timers. Times are in milliseconds.


```lua
M.timer = {}
```

### `timer.after`

Calls `fn()` once, later.

- `ms`: number The delay.
- `fn`: function Called once.
- Returns: any A handle for `cancel`.
- Raises: UNSUPPORTED
```lua
cairn.timer.after(500, function() cairn.log("info", "later") end)
```

```lua
function M.timer.after(ms, fn)
```

### `timer.every`

Calls `fn()` again and again.

- `ms`: number The interval.
- `fn`: function Called each time.
- Returns: any A handle for `cancel`.
- Raises: UNSUPPORTED

```lua
function M.timer.every(ms, fn)
```

### `timer.cancel`

Cancels a timer. A timer that already ran is not an error.

- `handle`: any From `after` or `every`.

```lua
function M.timer.cancel(handle)
```

## `game`

*value*

The game connection: its text, the player's input, and sending.


```lua
M.game = {}
```

### `game.on`

Listens for a game event.

"line" and "prompt" call `fn(text)` with a line from the game, without colour. "connect" and
"disconnect" call `fn()`. "input" calls `fn(text)` with a command about to be sent to the game:
return nil to leave it, a string to send that instead, or false to send nothing. What counts as
input depends on the client (docs/mudlet.md); commands sent with `game.send` are never input.

- `event`: string "line", "prompt", "input", "connect" or "disconnect".
- `fn`: function The listener.
- Returns: table A handle for `off`.
- Raises: UNKNOWN_EVENT, or UNSUPPORTED when the client has no such event.
```lua
cairn.game.on("line", function(text) if text:find("orc") then cairn.log("info", "orc") end end)
```

```lua
function M.game.on(event, fn)
```

### `game.off`

Stops a listener.

- `handle`: table From `on`.
- Returns: boolean False when it was already stopped.

```lua
function M.game.off(handle)
```

### `game.send`

Sends a command to the game.

- `command`: string The command.
- Raises: UNSUPPORTED

```lua
function M.game.send(command)
```

### `game.feed`

Treats a line as if the game had sent it, for testing.

- `line`: string The line.
- Raises: UNSUPPORTED

```lua
function M.game.feed(line)
```

## `command`

*value*

Commands the player can type, handled by the client and not sent to the game.


```lua
M.command = {}
```

### `command.add`

Adds a command. The player types the name, optionally followed by more text.

- `name`: string Letters, digits, "-" and "_", starting with a letter.
- `fn`: function Called as `fn(rest)`; `rest` is "" when nothing followed the name.
- Returns: table A handle for `remove`.
- Raises: BAD_ARGUMENT, NAME_TAKEN or UNSUPPORTED.
```lua
cairn.command.add("hello", function(rest) cairn.log("info", "hello " .. rest) end)
```

```lua
function M.command.add(name, fn)
```

### `command.remove`

Removes a command.

- `handle`: table From `add`.
- Returns: boolean False when it was already removed.

```lua
function M.command.remove(handle)
```

## `native`

*value*

Packages of the client's own format. The client installs and runs them with full access, and keeps
them across restarts until they are removed.


```lua
M.native = {}
```

### `native.install`

Hands a package file to the client's installer.

- `form`: string Such as "mpackage".
- `path`: string The file.
- Returns: string The name the client knows it by, for `has` and `remove`.
- Raises: UNSUPPORTED, or an error when the client did not install it.

```lua
function M.native.install(form, path)
```

### `native.has`

Whether a package is installed in the client.

- `form`: string Such as "mpackage".
- `name`: string From `install`.
- Returns: boolean
- Raises: UNSUPPORTED

```lua
function M.native.has(form, name)
```

### `native.remove`

Takes a package out of the client. Removing what is not there is not an error.

- `form`: string Such as "mpackage".
- `name`: string From `install`.
- Raises: UNSUPPORTED, or an error when the client kept it.

```lua
function M.native.remove(form, name)
```

## `overlay`

*function*

Shows a small panel of plain text over the client's main view. Markup in the text is shown as
typed, never interpreted.

- `spec`: table `x`, `y`, `w`, `h` in pixels, optional `text`, `align` ("center") and `label`, a
line saying whose panel it is, kept above the text whatever the text becomes.
- Returns: table A panel with `panel:text(s)` and `panel:close()`.
- Raises: BAD_ARGUMENT
- **Degrades:** A floating window with a label, on a client without a native panel.
```lua
local p = cairn.overlay({ x = 20, y = 20, w = 300, h = 60 })
p:text("hello")
```

```lua
function M.overlay(spec)
```
