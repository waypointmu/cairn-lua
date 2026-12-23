# Host services

What a script needs from a client besides windows: what the client is, its log, files, timers, game
text, typed commands, small panels, dropped files, packages of the client's own format, and running other code safely. The public names
are below, then the ABI entries a host provides for them. Full signatures are in the
[API reference](api/README.md) ([client](api/client.md), [scope](api/scope.md)).

The same names and meanings are in cairn-js ([docs/services.md](../../cairn-js/docs/services.md)), where calls that take time return Promises and code cannot be contained.

## The public API

| Name | Does |
|---|---|
| `cairn.client.info()` | `name`, `version`, `maxBytes`, `abilities`, `accepts`, `capabilities` and `languages` |
| `cairn.client.runs(form)` | whether it runs that code form: `lua`, `mpackage` |
| `cairn.native.install(form, path)`, `.has(form, name)`, `.remove(form, name)` | the client's own installer for its own package format |
| `cairn.client.accepts(kind, role)` | whether this client has a use for that kind of content |
| `cairn.client.capability(name)` | `lua:5.1`, `api:mudlet`, `sandbox`, `gmcp-plus`: its version, true, or nil |
| `cairn.client.can(ability)` | one ability: `files`, `timers`, `lines`, `prompt`, `input`, `connection`, `send`, `feed`, `commands`, `overlay`, `drop`, `load`, `contain` |
| `cairn.client.on("drop", fn)`, `.off(h)` | files dropped on the client, as a list of paths |
| `cairn.log(level, text)` | the client's log |
| `cairn.fs.dataDir/read/write/remove/list` | files |
| `cairn.timer.after/every/cancel` | timers, in milliseconds |
| `cairn.game.on/off` | `line`, `prompt`, `input` (replace or drop), `connect`, `disconnect` |
| `cairn.game.send(command)`, `.feed(line)` | send to the game; pretend a line arrived |
| `cairn.command.add(name, fn)`, `.remove(h)` | a word the player types, handled by the client |
| `cairn.overlay({x,y,w,h,text,align,label})` | a small panel of plain text over the main view; `label` stays above the text |
| `cairn.scope(options)` | runs other code, contained or not, and removes everything it made |
| `scope:library("cairn")` | cairn for that code: all of it, or for contained code only what the scope can take back |
| `cairn.svg(props)` | a picture from SVG text |
| `cairn.store.get/set/delete/keys` | the package's key/value store; an optional last argument is a callback |
| `cairn.triggers.add/remove/enable`, `cairn.line.text/gag` | triggers, aliases and the line being handled |
| `cairn.session.*`, `cairn.sessions.*` | game type, character, capture; other worlds' sessions |
| `cairn.gmcp.on/off/get/tree/replayed`, `.supports.add/remove` | GMCP |
| `cairn.msdp.on/off/get/send` | MSDP variables |
| `cairn.pkg.settings.open(id?)` | opens the Package Manager on a package's Settings |
| `cairn.events.on/off`, `cairn.perm.has/request` | the client's event bus, permissions |
| `cairn.worlds.list/get/getField/setField/gplus`, `.fields.register/unregister` | worlds |
| `cairn.screens.*`, `cairn.bar.*`, `cairn.menu.section.set`, `cairn.arrangement.*`, `cairn.target(address)` | pages, the input bar, the client menu, arrangements, targets |
| `cairn.exec.run`, `cairn.dialog.*` | allowed programs, file panels |
| `cairn.raw()` | the engine's raw window-manager and map-view primitives (`wpmu.ui._raw`) |

The pass-through groups (`store` to `raw`) carry the host's own calls unchanged, so a package sees the same result through
cairn as from `wpmu`; a group the host lacks raises `UNSUPPORTED`. `wpmu.ui` has its own `bar`, `menu`, `arrangement` and
`target`, which `install` does not replace.

Ask about abilities in preference to the client's name. A call a client cannot make raises
`UNSUPPORTED`.

## Contained code

`cairn.scope({ name, allow })` gives code an environment with a fixed list of functions from the base,
`string`, `table`, `math` and `coroutine` libraries, and nothing else: no files, no `os`, no loading of
text or bytecode, no client function. The list is explicit because clients add their own functions to
those libraries (Mudlet's `table.save` and `table.load` read, write and run files).

The owner of the scope decides what the code gets, usually by putting functions in the environment or
passing a table to it that call the scope's methods. Those methods check `allow` (`lines`, `input`,
`send`, `commands`), refuse code given as text, run callbacks one at a time with errors logged (three in
ten seconds turn a callback off; the owner's `onError` hears of each), and `release()` removes every listener, timer, command and panel.
`scope:library("cairn")` gives the code a cairn of its own, windows included ([contained.md](contained.md)).

A client that cannot contain code says so (`can("contain")` is false) and `cairn.scope` raises
`UNSUPPORTED` unless `contain = false`. There is no half-contained mode.

An uncontained scope (`contain = false`) sees the client's globals. Where the host can, it records what
that code creates with the client's own functions, so `release()` removes those too. Anything made
another way is not undone.

**Not covered.** There is no time or memory limit: a loop that never ends stops the client. String
methods (`("x"):upper()`) reach the client's real `string` library, including whatever the client or
the player's scripts added to it. Containment has been tested against direct escapes, not audited.

## The ABI

Every group is optional. A host leaves out what it cannot do; it never provides a stub that pretends.

| Entry | Contract |
|---|---|
| `abi.platform` | `{ name, version, maxBytes, accepts, capabilities }`. `version` and `maxBytes` may be nil. `maxBytes` is the most data a script should unpack or hash at once, when the client truly cannot manage more. `accepts` is a list of `kind`, `kind/role` or `*`; every host declares it, and without it nothing is accepted. `capabilities` maps a name to its version or true; `sandbox` is added by the library from `abi.code.contain`. |
| `abi.fs.dataDir()` | the folder this profile keeps data in |
| `abi.fs.read(path)` | the bytes, or nil |
| `abi.fs.write(path, bytes)` | creates folders; raises on failure |
| `abi.fs.remove(path)` | a file or empty folder; absent is fine |
| `abi.timer.after(ms, fn)`, `.every(ms, fn)`, `.cancel(h)` | as in the JavaScript edition's ABI |
| `abi.game.events` | which of `line`, `prompt`, `input`, `connect`, `disconnect` exist |
| `abi.game.listen(event, fn)`, `.unlisten(h)` | one subscription per event is made by the library. `fn(text)`; for `input` its result is nil (leave it), false (send nothing) or a string (send that instead) |
| `abi.game.send(command)` | must not report this command to the `input` listener |
| `abi.game.feed(line)` | optional |
| `abi.command.add(name, fn)`, `.remove(h)` | `fn(rest)`. The library has checked the name (letters, digits, `-`, `_`) |
| `abi.overlay.open(spec)`, `.text(h, s)`, `.close(h)` | pixels; `text` is shown literally, never as markup or links. Absent: the library uses a floating window |
| `abi.drop.listen(fn)`, `.unlisten(h)` | `fn(paths)` |
| `abi.native.<form>` | `{ install(path) -> name, has(name), remove(name) }`; `install` and `remove` raise when the client did not do it. A form is listed only where the client truly has an installer |
| `abi.store`, `abi.triggers`, `abi.line`, `abi.session`, `abi.sessions`, `abi.gmcp.*`, `abi.events`, `abi.perm`, `abi.worlds`, `abi.world`, `abi.screens`, `abi.bar`, `abi.menu`, `abi.arrangement`, `abi.target`, `abi.exec`, `abi.dialog`, `abi.rawUi` | the host's own calls, forwarded unchanged and each optional; the calls that take time have a callback form and a waiting form |
| `abi.platform.core` | optional: libraries the client itself provides to what it runs, name to version, such as `{ cairn = "0.9.0" }`. Neither host here declares any |
| `abi.code.load(source, chunkname, env)` | the compiled function bound to `env`, or nil and a message. The library has refused bytecode |
| `abi.code.contain` | true only if an environment given to `load` is all the code can reach |
| `abi.code.track(add, forget)` | optional: wrappers of the client's functions that create things, for uncontained code. A wrapper calls `add(kind, id, undo)`; a kill wrapper calls `forget(kind, id)` |

## Hosts

| Ability | Mudlet | WaypointMU |
|---|---|---|
| files | yes | no: scripts have none |
| timers, lines, prompt, input, connection, send, commands | yes | yes |
| feed | yes | no |
| overlay | yes | no (a floating window instead) |
| drop | yes (`sysDropEvent`) | no event yet |
| load, contain | yes (restricted environment) | no: scripts cannot give code an environment of its own |
| maxBytes | 4 MiB | none |
| name | `mudlet` | `waypointmu-client` (graphical) or `waypointmu-engine` |
| accepts | world, library, doc/package-help | world, library, extension, doc except references; skin in the graphical client |
| code forms | lua, mpackage | none from scripts |
| speaks GMCP+ | no | yes |

The WaypointMU column is written from the Lua runtime's source and checked against a stand-in host
(`tests/services.lua`), not in the client.
