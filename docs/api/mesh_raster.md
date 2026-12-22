# mesh_raster

Source: `src/mesh_raster.lua`.

## `camera`

*function*

The camera for a heading and elevation: right, up, dir (towards the viewer), the light and the scale of a W x H picture.


```lua
function M.camera(W, H, heading, elevation, radius)
```

## `render`

*function*

Draws the mesh. Returns the picture. Options: shading "flat" (default) or "smooth" (the corner normals), outline and
creases (booleans): the base picture is shading "smooth" with both.


```lua
function M.render(mesh, opt)
```
