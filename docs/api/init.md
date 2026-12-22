# init

Source: `src/init.lua`.

## `requiresEngine`

*value*

The engine a host must be at least, as the library record states it (the same string as cairn-js's `requiresEngine`).


```lua
cairn.requiresEngine = ">=0.1.0-beta9"
```

## `features`

*value*

The feature sets this build claims (GMCP+ section 3.2.11). A set is claimed only when every part
of it is implemented and checked. None is claimed yet, so the table is empty.


```lua
cairn.features = {}
```
