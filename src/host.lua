-- SPDX-License-Identifier: GPL-3.0-or-later
-- The host seam. Every module reads the host through this file, so a port changes this one line.
-- `require("cairn.host.wpmu")` is resolved by the host's searcher to hosts/cairn.wpmu.lua
-- (docs/porting.md). The ABI object is returned unchanged.
return require("cairn.host.wpmu")
