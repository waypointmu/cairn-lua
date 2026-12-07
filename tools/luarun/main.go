// SPDX-License-Identifier: GPL-3.0-or-later

// luarun runs a Lua file on gopher-lua, the Lua 5.1 that WaypointMU embeds, with the global
// CAIRN_ROOT set to the repository so tests find src/ and hosts/. Extra arguments reach the script
// as the global table `arg`.
//
//	cd tools/luarun && go run . ../.. tests/behaviour.lua [args...]
//
// (the first argument is the repository root, the second the script, relative to the root.)
package main

import (
	"fmt"
	"os"
	"path/filepath"

	lua "github.com/waypointmu/gopher-lua"
)

func main() {
	if len(os.Args) < 3 {
		fmt.Fprintln(os.Stderr, "usage: luarun <repository root> <script.lua> [args...]")
		os.Exit(2)
	}
	root, err := filepath.Abs(os.Args[1])
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(2)
	}
	L := lua.NewState()
	defer L.Close()
	L.SetGlobal("CAIRN_ROOT", lua.LString(root))
	argt := L.NewTable()
	for i, a := range os.Args[2:] {
		argt.RawSetInt(i, lua.LString(a))
	}
	L.SetGlobal("arg", argt)
	if err := os.Chdir(root); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(2)
	}
	if err := L.DoFile(os.Args[2]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
