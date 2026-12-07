# Layouts: loading GMCP+ layouts with cairn-lua

cairn-lua loads GMCP+ layouts exactly as cairn-js does. The grammar, the compiled form, the mapping to cairn
calls, actions, palettes, art, widget definitions, slots and the host ABI additions are the same, and are
described in cairn-js's `docs/layout.md`. This page gives the Lua forms and lists every difference. The two
libraries are checked against the same vectors (`tests/vectors`), so their results are equal.

Everything is pure Lua 5.1 (it also runs on 5.4): no bit operators, no `goto`, no `utf8` library, no
`string.pack`, and `table.concat` is used in slices (gopher-lua fails above a few thousand pieces).

## Layers

```
XML text --cairn.xml.parse--> neutral DOM --cairn.layout.fromDOM--> compiled layout --cairn.layout.load--> elements
```

| Call | Does |
|---|---|
| `cairn.xml.parse(text)` | The host's parser (`abi.xml.parse`) if it has one, else the portable scanner. |
| `cairn.xml.parseScript(text)` | The scanner, always. `cairn.xml.Scanner(text)` is the resumable form; `cairn.xml.useNative(fn)` sets a parser. |
| `cairn.layout.fromDOM(dom, source, fnv)` | DOM to compiled form. |
| `cairn.layout.parseXML(text, {source=})` | Both of the above, with `sourceFnv` set. |
| `cairn.layout.parseWidgetDefsXML(text)` | `<widget-defs>` to `{kind="widget-defs", defs}`. |
| `cairn.layout.parseXMLChunked(text, budgetMs, opts)` | A handle: `h:step(ms)` until `h:done()`, then `h:result()`. Each step stays near the budget: scan, then hash, then the conversion. |
| `cairn.layout.fnv1a(text)` | FNV-1a, 32 bits, 8 hex digits, over the bytes. |
| `cairn.layout.load(compiled, opts)` | The compiled form to elements. Returns a `Layout`. |
| `cairn.layout.loadSource({xml=, compiled=}, opts)` | The compiled form when there is one (the XML beside it is ignored, GMCP+ 3.3.3); else the host's reader (`abi.layout.parse`); else parse. `layout.source` is `"native"`, `"compiled"` or `"parsed"`. |
| `cairn.layout.defineWidget(def)`, `defineWidgets(src)`, `widgetDefs()` | Package-drawn widgets. `defineWidgets` takes the compiled table, JSON text, or XML text. |
| `cairn.layout.publish(pkg, doc)`, `ui.set/get/reset`, `lookup`, `rowList` | Local data. |
| `cairn.layout.palette(spec, tokens)`, `art(props)`, `hit(art, ref, opts, fn)`, `slot(props)` | Builder calls. |

The compiled form is a Lua table: JSON objects are tables with string keys, arrays are 1-based sequences, and a
JSON null or a missing field is `nil`. `cairn.json.decode(text)` reads compiled JSON text (a null inside an array
reads as `cairn.json.null`). Paths in bindings count array indexes from 0 (`pools.0.name`), as in JavaScript;
`cairn.layout.lookup` converts to the Lua table.

## Filters, templates and `when-in` (amendment A11, proposal)

Display text binds straight to wire data: `SHLD {@Space.Ship.Status:shields_pct|%d|default:-}%`,
`{@Nav:active.title|upper} VIEW`, `{@Space.Power:pools.total_w|si:W}`. The grammar, the compiled form
(`{ bind = ..., filters = { "upper" } }`, `{ tpl = { "SHLD ", { bind = ..., filters = ... }, "%" } }`,
`whenIn = { "yellow", "red" }`), the semantics and the native mapping are those of cairn-js's `docs/layout.md`
section 9a; the shared vectors (`xml` e20 to e24; `layout` `template-native`, `template-base-host`,
`template-degraded`, `template-actions`, `animate-when-in`, `animate-when-in-art`, `nav-active`) check both
libraries. In Lua:

| Call | Does |
|---|---|
| `cairn.layout.renderTemplate(value, read)` | Evaluates a filtered binding or a template in Lua, with the reference's semantics (`read(pkg, path)` returns the data value or `nil`). |
| `cairn.layout.templateExpr(value, funcs, source)` | The native expression and vars, `{ expr, vars }`, or `nil` when the host's expression language lacks a function the value needs. |

A prop with a filter or a template is bound natively (`el:bind(prop, cairn.computed(expr, vars))`) when
`abi.expr.functions` (`wpmu.ui._raw.expr.functions`; absent means the engine's base set `min max round floor ceil abs pct
str upper lower len`) has what it needs. Otherwise `refresh` renders it in Lua into `data:_fn.<layoutId>._tN` and
reports `feature template` (`not_implemented`) once. `args`, `to`, `show` and `when` are always rendered in Lua at the
moment of use. `Nav` gains `active = { name, title }` when the view is one of `opts.views`.

Lua-specific points: `%d`, `%.Nf` and `si:` read the value's text, so a Lua number prints as JavaScript prints it (the
shortest text that reads back; `0.1 + 0.2` is `0.30000000000000004`, `1e21` has no exponent). `upper` and `lower`
change Latin, Greek, Cyrillic, Armenian and full-width letters (`src/text.lua`); cairn-js changes every Unicode letter. An empty Lua
table prints as `""` (as an empty array does), because Lua cannot tell it from an empty object. As in cairn-js, an unknown
filter leaves the attribute a fixed string (the reference compiler), not a load error as the paper says.

## The compiled form and the rules of GMCP+ ADR 0001

Both libraries do the same; the shared vectors check it.

| Rule | Behaviour |
|---|---|
| Carried members | `transitions`, `states`, `artStates`, `plays`, an animate's `on` and `for`, an action's `sound`, a repeat's `stepX` and `stepY`, a definition hit's `hoverFill` and `downScale`. `hit`, `svg-part`, `animate` and the others are collected wherever the XML puts them, a node or `<art>` included. |
| Filters | `map:KEY=VALUE,...,*=VALUE` joins the closed set. `{@row:}` and `{@prop:}` take filters. `{@row:}` in an action stays text: the row arrives as `$event.value`. |
| `repeat` | `step-x` and `step-y` offset each copy, in art units. |
| `art-state`, `play` | Set a state of a compiled drawing, or run one of its animations, while the condition holds. |
| Conditions | `true`, or a number other than zero (as text too); with `when-in`, one of the words, ignoring case. |
| Transitions, states | A transition on `show` runs at mount. Other triggers and `<state>` are not run, and are reported. |
| `sound` | `opts.sound(cue)`; without it, reported. |
| `show` | Fills the slot's region; from a view drawn in a slot, that slot. A layout with neither only calls `onShow`. |
| `textport="none"` | Never refused: mounted outside a slot it reports `TEXTPORT_NONE`. A layout with no screen is drawn empty. |
| Other files | `parseCatalogueXML` and `parseGmcpXML` give the compiled catalogue and `gmcp.json`. |
| Engine support | A filtered value is bound to the host's own expression functions where it lists them (`fmt`, `si`, `upper`, `lower`); `map` is computed by the library. Packages' routes, places, widget catalogue and the player's choices are the client's: cairn does not do them. |

## What a strict host is sent

WaypointMU refuses a whole window for one thing a widget does not have (`abi.strictProps`). There cairn maps each
such thing to the engine's equivalent where it has one, and otherwise leaves out that one thing: a window is never
refused. cairn-js and cairn-lua do the same, with the same codes.

Mapped, with no report: a `color` or `fill` the widget lacks goes into its `style`; `value` on a label without text
becomes `text`; `title` becomes `label`; `items`, `contacts` and `rows` become the widget's own `rows` or `nodes`; a
`log` or `console` with `rows` is the engine's `log` widget; a bound `style` is the `role`; a toggle's bound value is
its state and a slider's is its middle label; a graph is the engine's `graph`; a bound `show-if` is applied by
`refresh`; `follow="true"` is what a console does anyway; a screen deeper than the engine reads at once is sent in
pieces (Lua).

Each thing left out is reported once, as a support report item `{ kind = "feature", name = "<CODE> <subject>",
reason = "not_implemented" }` and a log warning `cairn.layout: <CODE> <subject>`.

| Code | Subject | Meaning |
|---|---|---|
| `PROP_DROPPED` | widget.prop | the widget has no such property |
| `VALUE_DROPPED` | widget.prop | the value has the wrong type or is not one of the allowed ones |
| `BIND_DROPPED` | widget.prop | the widget has no property the data could be bound to |
| `EVENT_DROPPED` | widget.event | an action on an event the widget does not raise |
| `REQUIRED_FILLED` | widget.prop | a required property was missing (a button's `text`) and was filled in empty |
| `CHILDREN_DROPPED` | widget | children of a widget that holds none |
| `NODE_FAILED` | widget | the widget could not be made; a label stands in |
| `DUPLICATE_ID` | layout:id | a repeated id; the later node was given another |
| `LAYOUT_NO_ID` | `layout` | the layout had no id; one was made (on every host) |
| `LAYOUT_NO_SCREEN` | layout id | no screen: an empty window |
| `TEXTPORT_NONE` | layout id | a `textport="none"` screen mounted outside a slot; the client supplies the text pane |
| `THEME_STATE_DROPPED` | palette name | the theme has no state of that name |
| `EFFECT_UNKNOWN` | effect | not one of the six standard effects (on every host) |
| `EFFECT_NO_TARGET` | ref | neither a node nor a part of the drawing has that name |
| `EFFECT_DROPPED` | widget.effect | the host would not animate that node |

An unknown widget is reported as before (`kind = "widget"`, `unsupported_widget`); one with children becomes a column
of them. Art that cannot be shown is `feature art`.

## Differences from cairn-js

| Topic | cairn-js | cairn-lua |
|---|---|---|
| Method calls | `layout.refresh()` | `layout:refresh()`; same for `show`, `watch`, `mount`, `event`, `element`, `snapshot`, `resolve` and the art and palette methods. |
| `repeat` | `art.repeat(ref, rows)` | `repeat` is a Lua keyword: `art:repeatGroup(ref, rows)`, also `art["repeat"]`. The host entry stays `art["repeat"]`. |
| End-of-turn work | microtasks | `core.defer`/`core.drain`: work runs when the outermost `cairn.batch` ends, or at once outside a batch. Patches are coalesced the same way, so wrap one turn in `cairn.batch(fn)` to get one patch list. `Layout:watch` and `publish` refreshes run at the end of the batch. |
| `Layout.done()` | property | `h:done()` is a method on the chunked handle. |
| `Slot:fill` | method | a method; an element's `fill` colour getter is overridden on a slot so the method is reachable. |
| `Nav:views` order | the order of `opts.views` | a Lua table has no order: `opts.viewOrder` (a list of names) gives it, else alphabetical. |
| Function bindings | `fns[name](data, arg)` | the same; `data` is a table whose missing keys read the current document of that package. |
| Column numbers in XML errors | UTF-8 bytes | UTF-8 bytes (the same). |
| `fill` on an element | a property | an accessor, as before. |
| Element events | every element listens for `change`, `show`, `hide` | the same (added to `Element:_node`). |
| Gauge | `label` is shown as `text`; orientation checked | the same (`UNKNOWN_ORIENTATION`). |
| A widget standing in for another | gets the node's props | also gets the definition's prop defaults; a label or button without `text` shows `value`, else `label`. On a host with `abi.strictProps` (WaypointMU) props the widget lacks are left out and reported. |

## Timings (gopher-lua, the interpreter in WaypointMU)

Measured on the Studio example package's real layouts (best of 5, one process):

| File | Bytes | DOM | DOM + conversion + hash | `load` | Chunked, 10 ms budget |
|---|---|---|---|---|---|
| crew.layout.xml | 19,992 | 7.5 ms | 27 ms | 10 ms | 3 steps, worst 10.4 ms |
| command.layout.xml | 20,791 | 7.9 ms | 29 ms | 10.7 ms | 3 steps, worst 10.7 ms |
| tactical.layout.xml | 4,587 | 1.9 ms | 6 ms | 2.4 ms | 1 step, 6 ms |
| widgets/defs.xml | 17,348 | 7.4 ms | 11 ms | none | |

The hash (the FNV loop in script, 14 ms for 20 KB) is the largest part of the parse. The whole of parse and load
for the largest layout is about 40 ms, under the 50 ms callback budget (3.3.12 rule 5) but with little room.
For a layout over about 20 KB use `parseXMLChunked` from a timer, or ship the compiled form and let `loadSource`
check it (the hash is still computed, 14 ms; a host with `abi.layout.parse` skips all of it).

## Tests

From `tools/luarun` (WaypointMU's gopher-lua): `GOWORK=off go run . ../.. tests/<file>.lua`.

| File | Checks |
|---|---|
| `tests/behaviour.lua` | The existing behaviour tests (75). |
| `tests/xmldom.lua` | The 48 DOM vectors and the host-parser adapter. |
| `tests/xml.lua` | The XML-to-compiled vectors: DOM path, `fromDOM`, chunked, widget definitions, `loadSource`, errors. |
| `tests/layout.lua` | The layout vectors (the Lua port of `layout_harness.mjs`, with `host.expr`) and the builder calls, including the A11 filter and native-expression checks. |

`tools/sync_vectors.sh` copies `tests/vectors` from cairn-js (the source of truth).
