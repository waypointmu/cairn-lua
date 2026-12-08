# scope

Source: `src/scope.lua`.

## `VERSION`

*value*

The version of cairn.


```lua
M.VERSION = "0.9.10"
```

## `Scope`

*class*

A group of things one piece of code made, and the environment it runs in. Make one with
`cairn.scope(options)`. Field `contained` says whether it restricts what code can see.


```lua
class Scope
```

### `Scope:guard`

Wraps a callback so that it does nothing after `release`, and its errors are logged instead of
raised. Three errors within ten seconds turn it off.

- `fn`: function The callback.
- `what`: string What it is, for the log.
- Returns: function The guarded callback; it returns what `fn` returns.
- Raises: when `fn` is not a function.

```lua
function Scope:guard(fn, what)
```

### `Scope:on`

Listens for a game event (`cairn.game.on`). A contained scope needs "lines" for "line" and
"prompt", and "input" for "input".

- `event`: string The event.
- `fn`: function The listener.
- Returns: number A handle for `off`.
- Raises: when not allowed, stopped, or the client lacks the event.

```lua
function Scope:on(event, fn)
```

### `Scope:after`

Calls `fn()` once after `ms` milliseconds, at least 50.

- Returns: number A handle for `off`.

```lua
function Scope:after(ms, fn) return self:_timer("after", ms, fn) end
```

### `Scope:every`

Calls `fn()` every `ms` milliseconds, at least 50.

- Returns: number A handle for `off`.

```lua
function Scope:every(ms, fn) return self:_timer("every", ms, fn) end
```

### `Scope:send`

Sends a command to the game. A contained scope needs "send".


```lua
function Scope:send(command)
```

### `Scope:command`

Adds a typed command (`cairn.command.add`). A contained scope needs "commands".

- Returns: number A handle for `off`.

```lua
function Scope:command(name, fn)
```

### `Scope:overlay`

Shows a panel (`cairn.overlay`). A contained scope may have 4 at once, each at most 480 by 240
pixels, and each begins with a line naming the scope.

- Returns: table With `text(s)` and `close()`, called with a dot or a colon. It gives no way to reach
the client's own objects.

```lua
function Scope:overlay(spec)
```

### `Scope:library`

A library for the code in this scope. The only one is "cairn": uncontained code gets the whole
library. Contained code gets a copy of its own with the same names: windows, widgets, containers,
menus, themes, layouts, workspaces, data bindings and animation, plus `log`, `client`, `timer`,
`game`, `command`, `overlay` and `fs.read` (its own files). Every call is held to what the scope
allows, and `release` removes everything it made. `contained` and `limited` are true in it. `fs`
writing, `native`, `scope`, `game.feed` and dropped files raise UNSUPPORTED (docs/contained.md).
A client that cannot give contained code windows gives it the services alone, and says so.

- `name`: string "cairn".
- Returns: table|nil The library, or nil for any other name.

```lua
function Scope:library(name)
```

### `Scope:own`

Takes charge of something with a `destroy` or `release` method (a `cairn.mud3d` view, stage or model), which
`release` and `off` then call.

- `thing`: table The thing.
- Returns: table The same thing, so that the call can stand where the thing would.

```lua
function Scope:own(thing)
```

### `Scope:off`

Removes one thing this scope made. It cannot remove anything else.

- `handle`: number From `on`, `after`, `every` or `command`.
- Returns: boolean False when it is not this scope's, or is already gone.

```lua
function Scope:off(handle)
```

### `Scope:env`

A fresh environment for one module. Contained: only the pure libraries. Uncontained: reads fall
through to the client's globals, and the client's own functions that create things (where the host
can follow them) are recorded so `release` removes those too.

- Returns: table The environment; `_G` in it is itself.

```lua
function Scope:env()
```

### `Scope:load`

Compiles source text to run in an environment. Bytecode is refused.

- `source`: string Lua source text.
- `chunkname`: string The name used in error messages.
- `env`: table From `env()`.
- Returns: function The compiled chunk.
- Raises: UNSUPPORTED when the client cannot run source text, or a compile error.

```lua
function Scope:load(source, chunkname, env)
```

### `Scope:release`

Stops the scope: removes everything it made and empties its environments. Safe to call twice.

- Returns: number How many things were removed.

```lua
function Scope:release()
```

## `scope`

*function*

Makes a scope.

- `options`: table `name` (for messages), `contain` (default true), `allow` (what contained code
may do: lines, input, send, commands), `log(level, text)` (default `cairn.log`), `onError(what, message)`,
called for every callback error so the owner can act on repeated failures, and `files`, how its own files
are read: `read(path)` gives the bytes and `path(path)` the place on disk of a picture, both nil for
anything that is not one of them.
- Returns: table A `Scope`.
- Raises: UNSUPPORTED when `contain` is wanted and the client cannot contain code.
```lua
local s = cairn.scope({ name = "guest", allow = { lines = true } })
local env = s:env()
env.on = function(fn) return s:on("line", fn) end
s:load(source, "@guest", env)()
s:release()
```

```lua
function M.scope(options)
```
