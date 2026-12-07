-- SPDX-License-Identifier: GPL-3.0-or-later
-- Shared test plumbing: the module searcher (as tests/behaviour.lua installs it), a fresh load of the library
-- against a stand-in `wpmu` global, and a recorder that answers every host call with the window manager's default.

local H = {}

local ROOT = rawget(_G, "CAIRN_ROOT") or "."
H.ROOT = ROOT

local installed = false
function H.installSearcher()
  if installed then return end
  installed = true
  local function searcher(name)
    local file
    if name == "cairn" then
      file = ROOT .. "/src/init.lua"
    elseif string.sub(name, 1, 11) == "cairn.host." then
      file = ROOT .. "/hosts/cairn." .. string.sub(name, 12) .. ".lua"
    elseif string.sub(name, 1, 6) == "cairn." then
      file = ROOT .. "/src/" .. string.sub(name, 7) .. ".lua"
    else
      return nil
    end
    local chunk, err = loadfile(file)
    if not chunk then return "\n\t" .. tostring(err) end
    return chunk
  end
  table.insert(package.searchers or package.loaders, 1, searcher)
end

-- Forgets every cairn module, so the next require builds a new library against the current `wpmu`.
function H.reset()
  for k in pairs(package.loaded) do
    if k == "cairn" or string.sub(k, 1, 6) == "cairn." then package.loaded[k] = nil end
  end
end

-- Loads the library afresh against `host` (the value of the global `wpmu`).
function H.load(host)
  H.installSearcher()
  H.reset()
  _G.wpmu = host
  return require("cairn")
end

local DEFAULT_INFO = { windows = {}, console = nil, heads = {}, current = "main" }

-- A recorder: any key is another recorder; calling it returns the default window-manager info.
function H.recorder(path, respond)
  return setmetatable({}, {
    __index = function(_, k) return H.recorder(path .. "." .. tostring(k), respond) end,
    __call = function(_, ...)
      if respond then return respond(path, ...) end
      return DEFAULT_INFO
    end,
  })
end

H.quietLog = { error = function() end, warn = function() end, info = function() end }

return H
