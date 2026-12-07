-- SPDX-License-Identifier: GPL-3.0-or-later
-- Puts cairn on Mudlet's module path from a checkout:  dofile("<cairn>/tests/mudlet-load.lua")("<cairn>")
return function(root)
  for name in pairs(package.loaded) do
    if name == "cairn" or tostring(name):sub(1, 6) == "cairn." then package.loaded[name] = nil end
  end
  if rawget(_G, "__cairnSearcher") then
    for i, s in ipairs(package.loaders) do
      if s == __cairnSearcher then
        table.remove(package.loaders, i)
        break
      end
    end
  end
  __cairnSearcher = function(name)
    local file
    if name == "cairn" then
      file = root .. "/src/init.lua"
    elseif name:sub(1, 11) == "cairn.host." then
      file = root .. "/hosts/cairn." .. name:sub(12) .. ".lua"
    elseif name:sub(1, 6) == "cairn." then
      file = root .. "/src/" .. name:sub(7) .. ".lua"
    else
      return nil
    end
    local chunk, err = loadfile(file)
    if not chunk then return "\n\t" .. tostring(err) end
    return chunk
  end
  table.insert(package.loaders, 1, __cairnSearcher)
end
