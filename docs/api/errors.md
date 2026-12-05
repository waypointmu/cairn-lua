# errors

Source: `src/errors.lua`.

## `CairnError`

*function*

An error raised by cairn, with a stable `code` a package can test for.
Build one with `CairnError(code, message)` and raise it with `error(e)`.

- `code`: string A stable code, such as "UNKNOWN_EASING" or "UNSUPPORTED".
- `message`: string A message for people.
- Returns: table The error object, with fields `name`, `code` and `message`.
```lua
local ok, e = pcall(cairn.ease, "nope", 0.5)
if not ok and e.code == "UNKNOWN_EASING" then ... end
```

```lua
function M.CairnError(code, message)
```

## `CairnUnsupported`

*function*

Raised by a raising stub: a call that returns a value or changes state a package reads back,
on a host that does not implement it. The package may catch it (GMCP+ section 3.2.10).

- `cairnName`: string The cairn name, such as "anim.progress".
- `feature`: string The feature set, such as "animation" (section 3.2.11).
- Returns: table The error object, with `code` "UNSUPPORTED", `cairnName` and `feature`.
```lua
local ok, e = pcall(host_thing)
if not ok and e.code == "UNSUPPORTED" then value = nil end
```

```lua
function M.CairnUnsupported(cairnName, feature)
```
