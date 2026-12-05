# theme

Source: `src/theme.lua`.

## `Theme`

*class*

A theme: role colours, fonts, shapes, sounds and named states (`"normal"`, `"red"`).
Field: `name`. Properties: `roles`, `fonts`, `shapes`, `sounds`, `states` (read),
`state` (read and write: the world's theme state, which swaps the palette everywhere at once).


```lua
class Theme
```

### `Theme:extend`

A new theme with parts of this one replaced.

- `over`: table Parts to replace: `roles`, `fonts`, `shapes`, `sounds`, `states`, `inset`,
and an optional `name`.
- Returns: Theme The new theme.

```lua
function Theme:extend(over)
```

### `Theme.roles`

The theme's colour roles, such as `p` and `bg`.


```lua
Theme._getters.roles = function(self) return self:_get().roles end
```

### `Theme.fonts`

The theme's fonts, by role.


```lua
Theme._getters.fonts = function(self) return self:_get().fonts end
```

### `Theme.shapes`

The theme's named shapes.


```lua
Theme._getters.shapes = function(self) return self:_get().shapes end
```

### `Theme.sounds`

The theme's sound cues, by event.


```lua
Theme._getters.sounds = function(self) return self:_get().sounds end
```

### `Theme.states`

The theme's named states, such as `normal` and `red`.


```lua
Theme._getters.states = function(self) return self:_get().states end
```

### `Theme.state`

The world's theme state. Setting it swaps the palette everywhere at once (red alert).


```lua
Theme._getters.state = function() return abi.wm.theme.get().state end
```

## `themes`

*value*

The built-in themes, and `register` to add one. The namespace `cairn.themes`.

- Field `lcars`: Theme The LCARS theme.
- Field `plain`: Theme The plain theme.

```lua
M.themes = {
```

### `themes.register`

Adds a theme from a spec: `{ name, roles, fonts, shapes, sounds, states, inset }`.

- `t`: table The theme spec.
- Returns: Theme The registered theme.

```lua
function M.themes.register(t)
```
