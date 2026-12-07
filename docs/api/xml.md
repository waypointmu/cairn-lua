# xml

Source: `src/xml.lua`.

## `MAX_XML_CHARS`

*value*

The longest XML text read, in bytes. The spec sets no layout limit; this reuses 3.3.2's 2 MiB module limit.


```lua
M.MAX_XML_CHARS = 2 * 1024 * 1024
```

## `XmlError`

*function*

An XML error: code `BAD_XML`, with the position of the first problem.

- `msg`: string What is wrong.
- `line`: number The line, from 1.
- `col`: number The column in UTF-8 bytes, from 1.
- Returns: table The error, a CairnError with `line` and `col`.
```lua
local ok, e = pcall(cairn.xml.parse, "<a>")
if not ok then print(e.code, e.line, e.col) end
```

```lua
function M.XmlError(msg, line, col)
```

## `Scanner`

*function*

Makes a scanner for a text. Call `run` to read, and `result` once `done`.

- `text`: string The XML text.
- Returns: table The scanner, with `run(budgetMs)`, `done()` and `result()`.
- Raises: `BAD_XML` when the text is longer than `MAX_XML_CHARS`.

```lua
function M.Scanner(text)
```

## `parseScript`

*function*

Reads XML text into the neutral DOM with the portable scanner, ignoring any host parser.
The DOM is `{ name, attrs, attrOrder, children, text, line, col }`: `attrs` maps names to values,
`attrOrder` lists them in document order, `children` holds element tables and text tables
(`{ text = "..." }`) in document order, `text` is the element's own text, and `line` and `col` are
where its start tag begins (lines from 1, columns in UTF-8 bytes from 1).

- `text`: string The XML.
- Returns: table The root element.
- Raises: `BAD_XML` with `line` and `col`.
```lua
local dom = cairn.xml.parseScript('<layout id="a"><label text="hi"/></layout>')
```

```lua
function M.parseScript(text)
```

## `useNative`

*function*

Installs a parser from the script's own host (a function taking the text and returning the neutral DOM, or
raising an error table with `line` and `col`). It takes the place of `abi.xml`. Pass nil to remove it.
For example, MUSHclient's `utils.xmlread` can be wrapped to return this shape (docs/layout.md).

- `fn`: function|nil The parser.
```lua
cairn.xml.useNative(function(text) return myConvert(utils.xmlread(text)) end)
```

```lua
function M.useNative(fn)
```

## `parse`

*function*

Reads XML text into the neutral DOM. A parser installed with `useNative`, or the host's own
(`abi.xml.parse`, a proposed ABI entry), parses natively; otherwise the portable scanner is used. All
return the same DOM.

- `text`: string The XML.
- Returns: table The root element.
- Raises: `BAD_XML` with `line` and `col`.
```lua
local dom = cairn.xml.parse('<layout id="a"><label text="hi"/></layout>')
```

```lua
function M.parse(text)
```
