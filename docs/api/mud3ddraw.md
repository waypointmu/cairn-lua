# mud3ddraw

Source: `src/mud3ddraw.lua`.

## `LEVELS`

*value*

The levels of detail, 0 (smallest) to 3 (full). `width` and `height` are the drawing's own units; the host
scales the picture to its place. `from` is the on-screen width in pixels from which a level is used; `turn` the
step, in degrees, a view's angles are rounded to.


```lua
M.LEVELS = {
```

## `begin`

*function*

Starts a drawing.

- `m`: table A model from `mud3dmodel.parse`.
- `view`: table `az` and `el` in degrees, `lod` 0 to 3, `palette` (a name the model has, or nil) and
`damage` (a set of zone names).
- Returns: table The work, for `step` and `result`.

```lua
function M.begin(m, view)
```

## `step`

*function*

Does up to `faces` faces of work.

- Returns: boolean True when the drawing is complete.

```lua
function M.step(w, faces)
```

## `result`

*function*

The finished drawing: `svg`, its `width` and `height` in its own units, and the number of faces drawn.

- Raises: "mud3d: the drawing is too large" for a model that cannot be drawn within the limits at any level.

```lua
function M.result(w)
```
