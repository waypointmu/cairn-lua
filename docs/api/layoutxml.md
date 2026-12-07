# layoutxml

Source: `src/layoutxml.lua`.

## `fnv1a`

*function*

The 32-bit FNV-1a of the bytes of a text, as 8 lower-case hex digits. The staleness check of
`loadSource`: it compares a compiled layout with the XML it is meant to come from. It uses no bit
operators, so it gives the same digits on Lua 5.1 and 5.4 (and in cairn-js).

- `text`: string The text.
- Returns: string The hash.
```lua
local h = cairn.layout.fnv1a(xmlText)
```

```lua
function M.fnv1a(text)
```

## `validFilter`

*function*

True when a filter is in the closed list of version 1: `upper`, `lower`, `%d`, `%.Nf` (N 0 to 6),
`si:UNIT`, `default:TEXT`, `map:KEY=VALUE,...,*=VALUE`.

- `f`: string The filter text.
- Returns: boolean Whether it is a known filter.

```lua
function M.validFilter(f)
```

## `parseValue`

*function*

Parses the text of an attribute into a value: `{@pkg:path}`, `{fn:name}`, `{$event.a.b}`, `@color.x`, or a
fixed string (returned as written, not trimmed). A bound value is a table: `{ bind = { pkg, path } }`,
`{ fn = name }`, `{ event = path }` or `{ token = name }`. A filtered binding `{@pkg:path|upper}` adds
`filters = { "upper" }`; a template that mixes text with bindings is `{ tpl = { "text ", { bind = ... }, ... } }`
(amendment A11). An unknown filter is not an error: the text stays fixed.

- `s`: string The attribute text.
- Returns: string|table A string or a value table.
```lua
local v = cairn.layout.parseValue("{@Space.Nav:warp.factor}")
```

```lua
function M.parseValue(s)
```

## `parseDefValue`

*function*

`parseValue` for the attributes of a widget definition, which also read `{@prop:x}` and `{@row:x}`.

- `s`: string The attribute text.
- Returns: string|table A string or a value table (`{ prop = name }` and `{ row = field }` are added).

```lua
function M.parseDefValue(s)
```

## `fromDOM`

*function*

Converts an XML DOM (layer 1, `cairn.xml.parse`, or any parser that makes the same shape) to the compiled
form, as the reference compiler does.

- `dom`: table The root element of the DOM.
- `source`: string|nil The file path to record, if known.
- `fnv`: string|nil The FNV-1a of the XML, if known.
- Returns: table The compiled layout.
- Raises: `BAD_LAYOUT` for a root that is not `<layout>`.

```lua
function M.fromDOM(dom, source, fnv)
```

## `parseXML`

*function*

Parses a layout's XML into the compiled form. The result equals what the reference compiler writes for the
same file (`sourceFnv` included, `source` taken from `opts.source`).

- `text`: string The layout XML.
- `opts`: table|nil `source`: the file path to record.
- Returns: table The compiled layout.
- Raises: `BAD_XML` for malformed XML (with `line` and `col`); `BAD_LAYOUT` for a root that is not `<layout>`.
```lua
local spec = cairn.layout.parseXML(xmlText)
cairn.layout.load(spec, opts)
```

```lua
function M.parseXML(text, opts)
```

## `parseXMLChunked`

*function*

Parses a layout's XML in slices, for a script that must stay under its callback budget (50 ms,
GMCP+ 3.3.12 rule 5). Call `step` from a timer until `done`.

- `text`: string The layout XML.
- `budgetMs`: number|nil The time one `step` may take (default 10).
- `opts`: table|nil `source`: the file path to record.
- Returns: table A handle with `step(ms)`, `done()` and `result()`.
```lua
local h = cairn.layout.parseXMLChunked(text, 10)
while not h:step() do end
local spec = h:result()
```

```lua
function M.parseXMLChunked(text, budgetMs, opts)
```

## `parseWidgetDefsXML`

*function*

Parses a widget-definitions file into the compiled form, as the reference compiler does: definitions sorted
by id, art paths and fallbacks kept as written.

- `text`: string The `<widget-defs>` XML.
- `opts`: table|nil `source`: the file path to record.
- Returns: table `{ format, kind = "widget-defs", source, defs }`.
- Raises: `BAD_XML` for malformed XML; `BAD_LAYOUT` for a root that is not `<widget-defs>`.

```lua
function M.parseWidgetDefsXML(text, opts)
```

## `parseCatalogueXML`

*function*

Parses a widget catalogue into the compiled form: `{ format, kind = "widget-catalogue", widgets }`. A widget
written without `<style>` has one style with the id `default`.

- `text`: string The `<widgets>` XML.
- `opts`: table|nil `source`: the file path to record.
- Returns: table The compiled catalogue.
- Raises: `BAD_XML` for malformed XML; `BAD_LAYOUT` for a root that is not `<widgets>`.

```lua
function M.parseCatalogueXML(text, opts)
```

## `parseGmcpXML`

*function*

Parses a package's `gmcp.xml` into the compiled form of `gmcp.json`.

- `text`: string The `<gmcp>` XML.
- `opts`: table|nil `compiledNames`: write file names ending `.json`, as a packing tool does. Without it
the names are kept, for a client reading a package that has only the XML (3.3.3, the transition).
- Returns: table The compiled form.
- Raises: `BAD_XML` for malformed XML; `BAD_LAYOUT` for a root that is not `<gmcp>`.

```lua
function M.parseGmcpXML(text, opts)
```
