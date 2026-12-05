-- SPDX-License-Identifier: GPL-3.0-or-later
-- cairn.mudlet.lua: the cairn host ABI for Mudlet (Lua 5.1, LuaJIT).
--
-- EXAMPLE, UNTESTED.
-- TODO: Needs to be tested against Mudlet. Check every Mudlet call named here against the target version. This shows how a second host plugs into cairn. Mudlet has no window manager
-- matching cairn's, so most entries here are stubs that degrade (see docs/stubs.md) and return
-- values that make cairn fall back to its end-state path. Where Mudlet has a direct equivalent,
-- the entry calls it. The Mudlet function names were written from Mudlet's public Lua API and
-- must be checked against the Mudlet version the port targets before any use.
--
-- Shape: the same table as hosts/cairn.wpmu.lua, so src/host.lua can point here unchanged.

local function stub(name)
  return function()
    error({ code = "UNSUPPORTED", name = name, message = name .. " is not supported on Mudlet" })
  end
end

-- A degrading entry: returns a neutral value rather than raising, for calls cairn tolerates.
local function neutral(value)
  return function() return value end
end

local abi = {
  wm = {
    -- op(windowId, op, arg): no window manager in Mudlet; cairn treats this as a no-op.
    op = neutral(nil),
    -- info(): an empty window-manager state. reducedMotion is off: Mudlet has no such setting.
    info = neutral({ windows = {}, screens = {}, current = nil, console = nil, heads = {}, reducedMotion = false }),
    window = stub("wm.window"),
    focus = neutral(nil),
    frame = neutral(nil),
    tile = neutral(nil),
    show = neutral(nil),
    screen = neutral(nil),
    -- patch(tree, patches): Mudlet has no retained tree. Cairn applies patches to its own
    -- element tree; this entry is a no-op on Mudlet.
    patch = neutral(nil),
    on = neutral(nil),
    data = {
      get = neutral(nil),
      set = neutral(nil),
    },
    theme = {
      get = neutral(nil),
      set = neutral(nil),
      register = neutral(nil),
      extend = neutral(nil),
      state = neutral(nil),
    },
  },
  -- anim: Mudlet has no renderer animation. available is false, so cairn degrades.
  anim = {
    available = false,
    tween = stub("anim.tween"),
    effect = stub("anim.effect"),
    stop = neutral(nil),
    pause = neutral(nil),
    resume = neutral(nil),
    done = neutral(nil),
  },
  workspace = {
    open = stub("workspace.open"),
    call = neutral(nil),
  },
  -- catalogue(): cairn reads the widget catalogue from here. Empty on Mudlet.
  catalogue = neutral({}),
  -- callback(fn): Mudlet callbacks are registered by name through tempTimer and event handlers;
  -- this example returns nil and does not wire them.
  callback = neutral(nil),
  -- log(level, text): Mudlet's echo, with the level as a prefix.
  log = function(level, text)
    if type(echo) == "function" then
      echo(string.format("[cairn %s] %s\n", tostring(level), tostring(text)))
    end
  end,
  -- install(api): publish the library on the host. Mudlet keeps it in the package table.
  install = function(api)
    _G.cairn_api = api
  end,
}

return abi
