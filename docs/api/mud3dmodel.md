# mud3dmodel

Source: `src/mud3dmodel.lua`.

## `LIMITS`

*value*

The largest model this reader takes.


```lua
M.LIMITS = {
```

## `hashing`

*function*

A content hash in steps, for a file read ahead of time.

- `s`: string The bytes.
- Returns: function `step(units)` hashes about `units` blocks of 12 bytes; true and the hash when done.

```lua
function M.hashing(s)
```

## `hash`

*function*

A content hash: two 31-bit polynomial hashes over three bytes at a time, and the length. It tells models apart
for the cache; it is not a security check.

- `s`: string The bytes.
- Returns: string Such as "1a2b3c4d5e6f7081-195313".

```lua
function M.hash(s)
```

## `BINARY`

*value*

The first bytes of a .m3b.


```lua
M.BINARY = "\137M3B\13\10\26\10"
```

## `isBinary`

*function*

Whether these are the bytes of a .m3b.


```lua
function M.isBinary(s) return type(s) == "string" and s:sub(1, 8) == M.BINARY end
```

## `reading`

*function*

Reads and checks a model a little at a time. The text is read as JSON in steps and then checked and laid out
in flat arrays, also in steps, so that a large file never holds the client for long. (Coroutines cannot be
used for this: on WaypointMU one cannot be carried from one timer to the next.)

- `text`: string The file's content.
- Returns: function `step(units)` does about `units` items of work and returns true and the model when done, else
false. It raises a string starting "mud3d:" for anything that is not a model within the limits.

```lua
function M.reading(text)
```

## `parse`

*function*

Reads and checks a model in one go.

- `text`: string The file's content.
- Returns: table The model: flat geometry arrays, colours, zones and the BSP tree.
- Raises: A string starting "mud3d:" for anything that is not a model within the limits.

```lua
function M.parse(text)
```
