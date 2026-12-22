# m3b

Source: `src/m3b.lua`.

## `sha256`

*function*

The SHA-256 of a string as 64 lower-case hex digits.


```lua
function M.sha256(s)
```

## `inflate`

*function*

Inflates zlib data. `max` is the size it may not pass. Raises "m3b: ..." for bad data.


```lua
function M.inflate(s, max)
```

## `is_container`

*function*

True when `s` starts as a .m3b does.


```lua
function M.is_container(s) return type(s) == "string" and sub(s, 1, 8) == MAGIC end
```

## `understands`

*function*

True when this code implements the feature (a name without "@since").


```lua
function M.understands(name)
```

## `parse`

*function*

Reads a container.

- `s`: string The file's bytes.
- `opts`: table|nil `decode` (reads JSON text; default cairn's json.lua), `verify` (check the SHA-256 of the
  file now and of each section when opened; slow in plain Lua), `understands` (function(name) for features).
- Returns: table The file. @raise A string starting "m3b: " for anything that is not a good .m3b.

```lua
function M.parse(s, opts)
```

## `plan_of`

*function*

How a client draws a manifest. `caps` (what the client can do; false or absent is "cannot"): recipe3d,
recipe_level (0 to 3), mesh, mesh_level (0 without WebGL, up to 3 with), views, text, render_api (a table of
technique ("3d", "mesh", "mudart") to the renderer interface version it has; nil is the current one), understands
(function(name) of the features it knows; nil is this library's).
Returns the plan { kind, ways = { {style, version, level, count?} }, unusable = { {style, feature, since, why} } }
and, only when nothing at all can be shown, an error string (the plan still says why).


```lua
function M.plan_of(man, caps, skipped)
```

## `plan_from_header`

*function*

The plan from the first `20 + manifest length` bytes of a file alone: it reads the header and the manifest,
checks the version, the flags and the manifest's checksum, and opens no section and checks no hash.

- `s`: string At least the fixed header and the whole manifest.

```lua
function M.plan_from_header(s, caps, opts)
```

## `LIBRARY_CAPS`

*value*

What the library's own backends can do on a platform with no native ABI: a baked mesh at level 0, baked views, text.


```lua
M.LIBRARY_CAPS = { recipe3d = false, mesh = true, mesh_level = 0, views = true, text = true }
```
