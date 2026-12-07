# Porting cairn

To run cairn on a new host:

1. Write `hosts/cairn.<host>.lua`, a file that returns the table `abi` with the shape in
   [abi.md](abi.md). Every entry must exist; a host that cannot do something provides a stub
   ([stubs.md](stubs.md)). The file may read the host global once, at load.
2. Point `src/host.lua` at the new file: `return require("cairn.host.<host>")`.
3. Make the host's module searcher map `cairn.host.<h>` to `hosts/cairn.<h>.lua`, as
   `tests/behaviour.lua` does (see [architecture.md](architecture.md#module-names-and-the-searcher)).
   The other two mappings (`cairn`, `cairn.<m>`) are needed by any port.
4. Add the host service groups the client can support ([services.md](services.md#the-abi)); leave out the
   rest. Set `abi.code.contain` only if restricted code really cannot reach the client.
5. Run `lua tests/behaviour.lua` and `tests/services.lua` against a stand-in for the new host, and add the
   host's checks.

Nothing in `src/` changes for a port, except the one line in `src/host.lua`. If it seems to need
to, the ABI is wrong, and the contract in abi.md is what changes first.

Lua is the language of the host: a port must run on the host's Lua. WaypointMU embeds gopher-lua,
which implements Lua 5.1. Keep to the subset in [conformance.md](conformance.md#language).
