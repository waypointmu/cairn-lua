# anim

Source: `src/anim.lua`.

## `EFFECTS`

*value*

The six standard effects a theme may name (section 3.2.17, theme kinds).


```lua
M.EFFECTS = { "sweep", "pulse", "blink", "scan", "shimmer", "flicker" }
```

## `AnimHandle`

*class*

A running animation. Degraded animations are already done when returned.
Fields: `done` (true once it has finished or been stopped) and `kind` (`"tween"`, `"effect"`,
`"sequence"` or `"parallel"`).

```lua
local h = el:animate({ opacity = 0 }, { ms = 300 })
h:onDone(function() el:dispose() end)
```

```lua
class AnimHandle
```

### `AnimHandle:onDone`

Calls `fn` once the animation finishes or stops. If it already has, `fn` is called now.

- `fn`: function The listener, called with the handle.
- Returns: AnimHandle This handle, for chaining.

```lua
function AnimHandle:onDone(fn)
```

### `AnimHandle:stop`

Stops the animation. The options are passed to the host, which jumps to the end state when
`finish = true`; this library does not jump by itself.

- `opts`: table|nil `{ finish = true }`, passed to the host.

```lua
function AnimHandle:stop(opts)
```

### `AnimHandle:pause`

Pauses a running animation. A host that cannot pause degrades to a no-op.


```lua
function AnimHandle:pause()
```

### `AnimHandle:resume`

Resumes a paused animation.


```lua
function AnimHandle:resume()
```

## `reducedMotion`

*function*

Whether the player asks for less motion. The host reports it in its window-manager info
(`reducedMotion`); a host that does not report it gives false.

- Returns: boolean True when transitions and effects should not animate.
```lua
if cairn.reducedMotion() then ... end
```

```lua
function M.reducedMotion()
```

## `tween`

*function*

Animates the properties of a node from their current values to `to`. The renderer steps the
animation; no script runs per frame.

- `target`: table The node to animate (anything with an `id` and `_tweenFallback`).
- `to`: table The property values to reach, by name.
- `opts`: table|nil Timing and easing: `ms` (0 to 5000, default 200), `ease` (default
`"outCubic"`), `delay`, `loop`, `yoyo`, and `onDone`.
- Returns: AnimHandle The handle.
- Raises: `UNKNOWN_EASING` or `LIMIT_EXCEEDED`.
- **Degrades:** On a host without animation: the end state is set at once and the handle is done.
```lua
cairn.anim.tween(el, { y = 410 }, { ms = 350, ease = "outBack" })
```

```lua
function M.tween(target, to, opts)
```

## `effect`

*function*

Plays one of the six standard effects on a node until it is stopped, or for `ms`.

- `target`: table The node.
- `name`: string One of `EFFECTS`.
- `opts`: table|nil `period` (one cycle, ms), `ms` (total time, optional), and `onDone`.
- Returns: AnimHandle The handle.
- Raises: `UNKNOWN_EFFECT` for a name outside the standard six.
- **Degrades:** On a host without animation: no effect is drawn and the handle is done.

```lua
function M.effect(target, name, opts)
```

## `stop`

*function*

Stops an animation: the namespace form of `handle:stop(opts)` (GMCP+ section 3.2.17).

- `handle`: AnimHandle The handle.
- `opts`: table|nil `{ finish = true }` to jump to the end state first.

```lua
function M.stop(handle, opts)
```

## `pause`

*function*

Pauses an animation: the namespace form of `handle:pause()`.

- `handle`: AnimHandle The handle.

```lua
function M.pause(handle)
```

## `resume`

*function*

Resumes a paused animation: the namespace form of `handle:resume()`.

- `handle`: AnimHandle The handle.

```lua
function M.resume(handle)
```

## `play`

*function*

Runs one of a compiled drawing's animations, declared or made with `art:define`, as a handle: the same
as `art:run(id, opts)`.

- `art`: ArtElement The drawing.
- `id`: string The animation.
- `opts`: table|nil `onDone`.
- Returns: AnimHandle Done when it has played through; one that repeats is done when stopped.

```lua
function M.play(art, id, opts)
```

## `sequence`

*function*

Returns a handle that finishes when every given step has finished, one after another in the order given.
A step is a handle, or a function that starts something and returns its handle: a function is called
only when its turn comes, which is how animations are chained. Stopping the sequence stops the step
that runs and starts no more.

- `...`: AnimHandle|function The steps, in order.
- Returns: AnimHandle The combined handle.
```lua
cairn.anim.sequence(function() return a:target("lid"):animate({ y = -20 }) end,
  function() return a:run("glow") end)
```

```lua
function M.sequence(...)
```

## `parallel`

*function*

Returns a handle that finishes when every given handle has finished. A step may also be a function that
starts something and returns its handle, as for `sequence`. Stopping it stops them all.

- `...`: AnimHandle|function The handles.
- Returns: AnimHandle The combined handle.

```lua
function M.parallel(...)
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
