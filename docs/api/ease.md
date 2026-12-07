# ease

Source: `src/ease.lua`.

## `EASINGS`

*value*

Every named easing in the version-1 vocabulary, mapped to its curve.
Keys are `linear`, `smooth`, and `in`, `out` and `inOut` with each family name.


```lua
M.EASINGS = { linear = function(t) return t end, smooth = function(t) return t * t * (3 - 2 * t) end }
```

## `DEFAULT_EASE`

*value*

The default easing (section 3.2.17).


```lua
M.DEFAULT_EASE = "outCubic"
```

## `easeFn`

*function*

Returns the curve for a name, or raises. Accepts the names of `EASINGS` plus `steps(n)`
(n from 1 to 100), `cubic(x1,y1,x2,y2)` and the CSS names `ease`, `ease-in`, `ease-out`, `ease-in-out`.

- `name`: string|nil An easing name. Nil or "" gives the default.
- Returns: function The curve: takes t from 0 to 1, returns the eased value.
- Raises: `UNKNOWN_EASING` for a name outside the vocabulary.
```lua
local curve = cairn.ease.easeFn("outBack")
local v = curve(0.5)
```

```lua
function M.easeFn(name)
```

## `ease`

*function*

Evaluates an easing curve.

- `name`: string An easing name from the vocabulary.
- `t`: number Progress from 0 to 1.
- Returns: number The eased value.
- Raises: `UNKNOWN_EASING`.

```lua
function M.ease(name, t)
```
