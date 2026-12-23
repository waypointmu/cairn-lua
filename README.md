# cairn-lua

Version 0.9.14 (`cairn.version`).

The cairn UI library for Lua: windows, screens, themes, widgets, containers and workspaces, for a
host that provides the cairn ABI. It is the Lua twin of cairn-js, with the same public names, plus
[host services](docs/services.md) (files, timers, game text, commands, panels, contained code).

    local cairn = require("cairn")
    local w = cairn.wm:window({ id = "main", title = "Main" },
      cairn.Label({ text = "Hello" }))
    w.title = "Renamed"

- `cairn.widget` builds a widget in a few lines (`docs/widget.md`): `cairn.widget.log{ id = "ooc", match = "^%[OOC%]" }`; tested by `tests/widget.lua` against the vectors shared with cairn-js.
- `src/` is the library, one module per cairn-js module. It is host-neutral and reads the host
  only through the table `abi` (`src/host.lua`).
- `hosts/` holds one host ABI file per host, named `cairn.<host>.lua`. `cairn.wpmu.lua` is
  WaypointMU's. A port adds a file here and changes the one line in `src/host.lua`.
- `tests/behaviour.lua` runs the behaviour tests against a recording host. `tests/xmldom.lua`, `tests/xml.lua` and `tests/layout.lua` run the layout loader against the vectors shared with cairn-js (`docs/layout.md`).
- `tests/contained.lua` (the cairn a contained script gets, with hostile cases) and `tests/mudart.lua` (compiled art, with the shared vectors).
- `tests/wpmu.lua` (the WaypointMU host file as an installed package sees it).
- `tests/mud3d.lua` (`cairn.mud3d`, experimental: [3D models](docs/mud3d.md)).
- `tools/apidoc.py` generates `docs/api/` from the `---` comments.
- `docs/` is the documentation set. Start at `docs/README.md`. The Lua target and every
  divergence from cairn-js and from GMCP+ 3.3.12 are in `docs/conformance.md`.

Language: Lua 5.1 subset (see `LANG` and `docs/conformance.md`). Licence: GPL-3.0-or-later (see
LICENCE).

Run the tests from the repository root with any Lua interpreter (`lua tests/behaviour.lua`), or on WaypointMU's own gopher-lua with `cd tools/luarun && go run . ../.. tests/behaviour.lua`. Build
the API reference with `python3 tools/apidoc.py --strict`.
