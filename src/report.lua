-- SPDX-License-Identifier: GPL-3.0-or-later
-- report: what cairn degrades, reported to the client (GMCP+ section 3.3.11). A degraded widget or
-- feature is reported once per library load, so the client's record does not repeat. A host with no
-- `abi.gmcp.supportReport` ignores the report.

local abi = require("cairn.host")

local M = {}
local sent = {}

--- @internal Reports a degraded item to the client as `GNext.Support.Report`, with pkg "" for the client
--- as a whole.
--- @param kind string The item kind: `"widget"` or `"feature"`.
--- @param name string The item's name, such as `"joystick"`.
--- @param reason string The reason name, such as `"unsupported_widget"` or `"not_implemented"`.
function M.reportDegraded(kind, name, reason)
  local key = kind .. " " .. name .. " " .. reason
  if sent[key] then return end
  sent[key] = true
  if abi.gmcp and abi.gmcp.supportReport then abi.gmcp.supportReport("", { { kind = kind, name = name, reason = reason } }) end
end

return M
