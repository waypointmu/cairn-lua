-- SPDX-License-Identifier: GPL-3.0-or-later
-- cairn.wpmu.lua: the cairn host ABI for WaypointMU (the WaypointMU Client and wpmu, which embeds
-- gopher-lua, a Lua 5.1 implementation).
--
-- This is the only file in cairn that touches the host. The library in src/ calls the table
-- `abi` (returned here) and never the host global directly. A port to another host replaces this
-- file, keeps the same object shape, and changes the one line in src/host.lua. See docs/abi.md.

local host = wpmu
local raw = host.ui._raw

local anim_type = type(raw.anim)

local abi = {
  wm = {
    -- op(windowId, op, arg): window operations (title, surface, dock, float, tab, close, ...).
    op = function(...) return raw.wm.op(...) end,
    -- info(): the window manager's state: windows, screens, current, console, heads.
    info = function(...) return raw.wm.info(...) end,
    -- window(spec, node): create a window; returns its info.
    window = function(...) return raw.wm.window(...) end,
    -- focus(windowId, head): give a window the focus on a head.
    focus = function(...) return raw.wm.focus(...) end,
    -- frame(screen, node): set the screen's frame node.
    frame = function(...) return raw.wm.frame(...) end,
    -- tile(screen, direction, windowIds): arrange windows on a screen.
    tile = function(...) return raw.wm.tile(...) end,
    -- show(screen, head): show a screen on a head.
    show = function(...) return raw.wm.show(...) end,
    -- screen(name): create or select a screen.
    screen = function(...) return raw.wm.screen(...) end,
    -- patch(tree, patches): apply one atomic batch of patches to a tree.
    patch = function(...) return raw.wm.patch(...) end,
    -- on(handler): subscribe to window-manager events.
    on = function(...) return raw.wm.on(...) end,
    data = {
      -- get(path): read package data.
      get = function(...) return raw.wm.data.get(...) end,
      -- set(path, value): write package data.
      set = function(...) return raw.wm.data.set(...) end,
    },
    theme = {
      -- get(name): a theme by name, or the current one.
      get = function(...) return raw.wm.theme.get(...) end,
      -- set(name): make a theme current.
      set = function(...) return raw.wm.theme.set(...) end,
      -- register(spec): add a theme.
      register = function(...) return raw.wm.theme.register(...) end,
      -- extend(base, name, overrides): a new theme from a base.
      extend = function(...) return raw.wm.theme.extend(...) end,
      -- state(name): switch the current theme's named state.
      state = function(...) return raw.wm.theme.state(...) end,
    },
  },
  -- anim: the host's animation. wpmu has none yet: available is false, and cairn degrades.
  anim = {
    available = anim_type == "table" or anim_type == "userdata",
    -- tween(targetId, to, opts): start a tween; returns the host's animation id.
    tween = function(...) return raw.anim.tween(...) end,
    -- effect(targetId, name, opts): start a standard effect; returns the host's id.
    effect = function(...) return raw.anim.effect(...) end,
    -- stop(animationId, opts): stop an animation.
    stop = function(...) return raw.anim.stop(...) end,
    -- pause(animationId) and resume(animationId).
    pause = function(...) return raw.anim.pause(...) end,
    resume = function(...) return raw.anim.resume(...) end,
    -- done(animationId, fn): call fn once the animation finishes or stops.
    done = function(...) return raw.anim.done(...) end,
  },
  workspace = {
    -- open(spec, onEvent): open a workspace; returns its tree id.
    open = function(...) return raw.workspace.open(...) end,
    -- call(tree, operation, ...): an operation on an open workspace.
    call = function(...) return raw.workspace.call(...) end,
  },
  -- catalogue(): the event catalogue (widget name to its event names).
  catalogue = function(...) return raw.catalogue(...) end,
  -- callback(fn): register a callback with the host; returns an id.
  callback = function(...) return raw.callback(...) end,
  -- log(level, text): write to the host's log. level is "error", "warn" or "info".
  log = function(level, text) return host.log[level](text) end,
  -- install(api): publish the library's public API on the host global (wpmu.ui).
  install = function(api)
    for k, v in pairs(api) do
      host.ui[k] = v
    end
  end,
}

return abi
