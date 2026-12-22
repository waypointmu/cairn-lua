# mud3dcamera

Source: `src/mud3dcamera.lua`.

## `bind`

*function*

Binds the engine's primitives (wpmu.ui._raw.mud3d). A function is asked at each call. nil unbinds.


```lua
function M.bind(prims)
```

## `bound`

*function*

True when the engine answers the calls.


```lua
function M.bound() return host() ~= nil end
```

## `camera_for`

*value*

The view of a mode for an own ship and a target (absolute bearing and mark, size in metres). nil for "free".


```lua
M.camera_for = pick("camera_for", function(mode, own, target)
```

## `camera_from_feed`

*value*

The view the viewscreen feed gives (view_bearing, view_mark and fov, the horizontal field).


```lua
M.camera_from_feed = pick("camera_from_feed", function(bearing, mark, fov)
```

## `mag_fov`

*value*

The horizontal field at a magnification: 2*atan(tan(base/2)/mag).


```lua
M.mag_fov = pick("mag_fov", local_mag_fov)
```

## `auto_mag`

*value*

The magnification for a target that fills frac of the width (steps nil is the engine's 17).


```lua
M.auto_mag = pick("auto_mag", local_auto_mag)
```

## `apparent_px`

*value*

Width in pixels of an object (diameter, metres) at a distance; math.huge at a distance of 0 or less.
The engine returns null there; this maps it to math.huge.


```lua
M.apparent_px = function(w, size, dist, fov)
```

## `vertical_fov`

*value*

The vertical field for a horizontal one on a w by h picture (the renderer takes the vertical).


```lua
M.vertical_fov = pick("vertical_fov", local_vertical_fov)
```
