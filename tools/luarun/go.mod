module cairn-lua/tools/luarun

go 1.23

require github.com/waypointmu/gopher-lua v0.0.0

// The WaypointMU runtime's own Lua 5.1 (gopher-lua). Adjust the path if the repositories are laid out differently.
replace github.com/waypointmu/gopher-lua => ../../../gopher-lua
