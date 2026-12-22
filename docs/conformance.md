# Conformance

This page records what cairn-lua targets, what was checked, and every place it differs from
cairn-js or from GMCP+ 3.3.12. A difference is kept in one place in the code where it can be.

## Target

- **Spec.** GMCP+ 3.3.12 says scripts are Lua 5.4. cairn (3.2.10) is the library the spec suggests.
- **Host.** WaypointMU embeds gopher-lua. Its README says "GopherLua is a Lua5.1(+ goto statement in
  Lua5.2) VM", and its tests live in `_lua5.1-tests`. So the code is written for **Lua 5.1**, the
  language the host runs.
- **Why 5.1 and not 5.4.** The library runs on the host, and a 5.4-only construct would fail to
  load there. The 5.4 features a library would reach for (integer division, bitwise operators,
  `goto`, `utf8`, `math.type`, `table.unpack`) are avoided. Where the two versions name a library
  function differently, one shim covers both (below).
- **5.4.** The code is written to also load under Lua 5.4 (the shim covers its differences), but
  this has not been run under 5.4: no Lua 5.4 interpreter was available when this was built. A port
  to a 5.4 host should run `lua tests/behaviour.lua` first.

## Language

The rules the sources keep (checked by a grep for each construct, see the verification below):

| Avoided | Why | Used instead |
|---|---|---|
| `//`, `&`, `\|`, `~`, `<<`, `>>` | 5.3+ operators | `math.floor(a / b)`, arithmetic |
| `goto`, `::label::` | 5.2+ | loops and `return` |
| `utf8`, `math.type`, `table.pack`, `table.move` | 5.3+ libraries | `string` and loops |
| `table.unpack` | 5.2+ name | `core.unpack`, which is `unpack or table.unpack` |
| `string.format("%d")` on non-integers | 5.4 refuses a fractional `%d` | rounded values; `%4d` only on integral readings |
| `__len` on tables, `__close`, `__gc` | 5.1 has no `__len` for tables | none needed |

The compatibility shims live in `src/core.lua`, and nowhere else:

- `core.unpack`: `unpack` in 5.1, `table.unpack` in 5.4.
- `core.numstr(n)`: `string.format("%.14g", n)`. Lua's `tostring` is `%.14g` in 5.1 and adds `.0` to
  whole floats in 5.4; the JavaScript text of a number is `%.14g`.

## Verification

Run from the repository root, on gopher-lua (Lua 5.1, the WaypointMU runtime) with the runner in this repository:

    cd tools/luarun && go run . ../.. tests/behaviour.lua

`tools/luarun` sets the global `CAIRN_ROOT` to the repository and runs the script with `DoFile`. Any other
Lua 5.1 or 5.4 interpreter works too: `lua tests/behaviour.lua`.

Result on gopher-lua (Lua 5.1): `cairn lua behaviour: 75 passed, 0 failed`.

The API reference is checked with `python3 tools/apidoc.py --strict`: 15 modules, 0 undocumented
exports.

What the behaviour tests cover:

| Spec | Checked |
|---|---|
| 3.2.17 easing | the spec's formula values; start 0 and end 1 for every named easing; `UNKNOWN_EASING` for names outside the vocabulary and for `steps(0)` |
| 3.2.17 animation | degrade on a host without animation: the end state is set at once, the handle is done, `onDone` calls at once; `LIMIT_EXCEEDED`; `UNKNOWN_EFFECT`; `sequence`, `parallel`, `stop`, `pause`, `resume` on handles; the legacy four-argument form |
| 3.2.10 names | every name of the interface exists; the spec's widgets exist; every factory builds an element of its kind |
| 3.2.10 stubs | `Graph`, `Slider`, `Joystick`, `Lights`, `Viewscreen` draw and keep their end state; `cairn.features` is empty |
| 3.2.4 widgets | the widget factories build elements with the core props |
| host ABI | `install` publishes the API on the host global; a library call reaches the host through `abi`; a window opens with its spec; patches address the tree; a batch sends one patch per tree |
| events | a press reaches the element and bubbles; `stopPropagation` stops it; a window close reaches its listeners |
| containers, from, screens, themes, data, workspaces | children, removal and find; a plain table tree builds; a screen sends its frame; the theme and its state; package data; a workspace sends its keymap and answers a prompt, and a cancelled prompt gives nil |
| errors | errors are tables with `code` and `message`; `CairnUnsupported` carries its name and feature |

## Divergences from cairn-js

Each is a deliberate difference of the Lua form; none changes a public name.

- **Host services.** `client`, `log`, `fs`, `timer`, `game`, `command`, `overlay`, `scope` and `Scope`
  ([services.md](services.md)) are in both libraries since 0.9.13 (cairn-js 0.9.9); the forms that differ are in
  cairn-js's `docs/services.md` (Promises, no contained code, a typed line cannot be dropped).

1. **Methods and properties.** Lua methods are called with a colon: `el:animate(to, opts)`,
   `wm:window(opts, ...)`. Properties are read and written as fields: `el.text`, `el.visible = false`,
   `window.title`. They are accessors (`Class._getters.name` and `_setters.name`, run by
   `__index` and `__newindex`). Namespaces that are plain objects in JavaScript (`cairn.anim`,
   `cairn.data`, `cairn.themes`, and the module functions) are called with a dot.
2. **Batching.** JavaScript queues patches to the end of the turn with a microtask. Lua has no
   microtask, so a patch is sent at the end of the call that queued it. `cairn.batch(fn)` (and
   `wm:batch(fn)`) runs `fn` and sends its changes as one patch per tree. The per-turn form is not
   reproduced: a package that wants one patch for several changes wraps them in `batch`.
3. **Promises.** `workspace.prompt` and `workspace.confirm` take a callback instead of returning a
   Promise: `ws:prompt(label, default, function(answer) ... end)`. The callback is called once, with
   nil for a cancelled prompt, and with `true` or `false` for `confirm`.
4. **`undefined` and `null`.** Lua has one absent value, `nil`. A prop set to `nil` is removed, and
   the patch carries `nil`. JavaScript's `null` cannot be sent; the host sees no value. Where
   JavaScript writes `x ?? d`, the library writes `core.nullish(x, d)`, which keeps `false` and `0`.
5. **Module names and loading.** cairn-js is ES modules. cairn-lua names its modules `cairn`,
   `cairn.<m>` and `cairn.host.<h>`, which a host's searcher maps to files (see
   [architecture.md](architecture.md#module-names-and-the-searcher)). The host file is
   `hosts/cairn.wpmu.lua`, not `hosts/cairn.wpmu.js`, and is reached through `src/host.lua`.
6. **Errors.** Errors are tables with `name`, `code` and `message` (and `cairnName`, `feature` for
   `UNSUPPORTED`), made by `CairnError(code, message)` and `CairnUnsupported(name, feature)`, and
   raised with `error()`. They are not `Error` instances. `tostring(e)` gives
   `CairnError [CODE]: message`.
7. **Plain `Error`s.** cairn-js throws `Error` for a `List` with a function `verbFor`, for an `Image`
   without `alt`, and for an unknown `from` element. These are string errors in Lua, with the same
   text, since they carry no code.
8. **Types.** TypeScript interfaces (`ThemeSpec`, `WindowOptions`, `WorkspaceSpec`, `TweenOptions`,
   `EffectOptions`) have no Lua form. Their fields are documented as the options table with `@param`
   and `@field`.
9. **Order.** Lua tables have no insertion order. Patch lists are built in the order the code walks
   them, but the order of props in `from`'s spec and of a window's `on` events is by `pairs`. A
   `Lights` panel keeps its own order list, so its markers draw in the order the lights were added,
   as in cairn-js.
10. **Text.** Lua strings are bytes. The graph's block characters and the lights' `●` and `○` are
    whole UTF-8 strings in a table, never indexed. `Joystick` pads with `%4d` where cairn-js uses
    `padStart(4)`.
11. **Rounding.** `Math.round(x)` is `math.floor(x + 0.5)`, as JavaScript rounds halves upward.
12. **Three cairn-js defects were not reproduced.**
    - `Workspace.elements` is documented as the elements of the panes, but cairn-js never fills it
      (the `els` list is local to `workspace()`). cairn-lua fills it.
    - The `Screen.dispose` comment in cairn-js says it removes "the screen and its windows", but the
      code only sets the frame to null. cairn-lua does what the code does, and its comment says
      so.
    - cairn-js's `_apply` switch takes `min` and `max` as layout bounds, so a numeric `max` (a
      gauge's range, `Gauge({ max = 100 })`, the bar's `max`) is never set as a prop. cairn-lua sends
      a number as the widget prop and a table as the layout bounds (`src/element.lua`, the `min`/`max`
      branch). cairn-js needs the same test.
13. **`cairn.anim.stop`, `pause`, `resume`.** GMCP+ 3.2.17 lists these as `cairn.anim` calls. cairn-js
    has no such functions, so `cairn.anim.stop(h)` fails there. cairn-lua adds them as thin
    wrappers over the handle methods. cairn-js should gain them too.
14. **Setting `Slider.value`.** cairn-js's getter-only `value` throws in strict mode. cairn-lua's
    `value` setter raises a string error that says to call `slider:set(v)`.
15. **`Window:float()`** with no position sends `nil` as the third argument, where cairn-js sends
    `null`.
16. **Tests.** cairn-js's `tests/behaviour.mjs` runs on its built bundle. The Lua tests run the
    sources directly, with a loader that maps the module names; there is no build.
17. **Layouts (`cairn.xml`, `cairn.layout`).** The same behaviour as cairn-js, checked against shared
    vectors. The Lua-specific forms (colon calls, `repeatGroup`, `core.defer` for microtasks,
    `opts.viewOrder`, the `Slot:fill` accessor) are listed in `layout.md`. cairn-lua is run on
    gopher-lua only; Lua 5.4 compatibility is by construction (no bit operators, no 5.1-only calls),
    not by a run.
18. **A11: filters, templates, `when-in`, `Nav.active` (proposal).** Conforms / degrades as in cairn-js: native
    `computed` when `abi.expr.functions` has the functions, else Lua (`feature template`). Evidence: the shared
    vectors `xml` e20 to e24 and `layout` `template-*`, `animate-when-in*`, `nav-active` (all pass on gopher-lua),
    and the checks in `tests/layout.lua`. Two differences from cairn-js: `upper` and `lower` are ASCII-only, and an
    empty Lua table prints as `""` (Lua cannot tell `[]` from `{}`). An unknown filter leaves the attribute fixed (the
    reference compiler), not a load error as the paper says (the same as cairn-js).

## Divergences from GMCP+ 3.3.12

1. **Language.** 3.3.12 gives Lua 5.4. cairn-lua targets the host's Lua 5.1 subset (see
   [Target](#target)). The code also avoids 5.4-only names, so a 5.4 host can load it, but that
   has not been run.
2. **Module loading.** 3.3.12 says `require` loads the package's own files by relative path. cairn's
   own modules are loaded through the host's searcher under the `cairn` names, so they do not
   collide with a package's files.
3. **The `gnext` core API** is not part of cairn and is not written here. cairn is for drawing; a
   package uses `gnext` for data and events (3.3.12).


## Parity with cairn-js (0.9.13)

Checked against cairn-js 0.9.9:

- **`cairn.reducedMotion()`** is new in 0.9.12: true when the host's window-manager info says
  `reducedMotion = true`, false otherwise (also for a host that gives no info). A tween or an effect
  completes at once under it, on the degrade path, and the host is not asked to animate, as in cairn-js.
  Test: `tests/behaviour.lua`, "reduced motion completes a tween or an effect at once".
- **`cairn.batch(fn)`** exists in both (cairn-js gained it in 0.9.7).
- **The host services** exist in both since cairn-js 0.9.9: `client`, `log`, `fs` (now with `list`), `timer`, `game`,
  `command`, `overlay`, `scope`, `native`, `svg`, and the pass-through groups `store`, `triggers`, `line`, `session`,
  `sessions`, `gmcp`, `msdp`, `events`, `perm`, `worlds`, `screens`, `bar`, `menu`, `arrangement`, `exec`, `dialog`, `target`
  and `raw` (new here in 0.9.13, `src/services.lua`; test `tests/groups.lua`).
- **Only in Lua**: `cairn.tween`, `cairn.effect`, `cairn.sequence`, `cairn.parallel`, `cairn.ease`, `cairn.EASINGS`,
  `cairn.EFFECTS`, `cairn.AnimHandle`, `cairn.Verb`, `cairn.Computed`, `cairn.Workspace` as top-level names (cairn-js has the
  same as named exports of its entry module).
- **Only in cairn-js**: `cairn.abi` (the Lua host has no integer ABI version) and the type-only exports.
  `cairn.requiresEngine` is in both.

## Completeness checklist (cairn-js 0.9.9 against cairn-lua 0.9.13)

Done means both libraries offer the capability under the same name. Counted by group of the public API.

| # | Group | State |
|---|---|---|
| 1 | windows, window manager (`wm`, `Window`, `Screen`) | done |
| 2 | widgets (core and optional) | done |
| 3 | containers | done |
| 4 | data, `computed`, `verb`, `from` | done |
| 5 | themes | done |
| 6 | workspace | done |
| 7 | `anim`, easing, effects | done |
| 8 | layout, xml | done |
| 9 | mud3d, mudart, m3b, mesh raster (shared vectors in both repos) | done |
| 10 | `cairn.batch` | done (JS 0.9.7) |
| 11 | `cairn.reducedMotion` | done (Lua 0.9.11) |
| 12 | `cairn.log` | done (JS 0.9.8) |
| 13 | `cairn.timer` | done (JS 0.9.8) |
| 14 | `cairn.requiresEngine` | done (Lua 0.9.12) |
| 15 | `cairn.abi` | reason: the JavaScript host ABI is an integer checked at load; the Lua host has none |
| 16 | `cairn.client` (info, runs, accepts, capability, can, drop) | done (JS 0.9.9) |
| 17 | `cairn.fs` | done (JS 0.9.9; Promises) |
| 18 | `cairn.game` (on, send, feed) | done (JS 0.9.9) |
| 19 | `cairn.command` | done (JS 0.9.9) |
| 20 | `cairn.overlay` | done (JS 0.9.9) |
| 21 | `cairn.scope` and contained code | done (JS 0.9.9; JavaScript cannot contain code, so `contain` raises `UNSUPPORTED`) |
| 22 | `cairn.native`, `cairn.svg` | done (JS 0.9.9) |
| 23 | the pass-through groups (`store`, `triggers`, `line`, `session`, `sessions`, `gmcp`, `msdp`, `events`, `perm`, `worlds`, `screens`, `bar`, `menu`, `arrangement`, `exec`, `dialog`, `target`, `raw`) | done (Lua 0.9.13, JS 0.9.9) |

22 of 23 done, 1 with a written reason (`cairn.abi`), no gaps.
