local wezterm = require 'wezterm'

local M = {}

local palette = {
  { name = 'rose', hex = '#fb7185' },
  { name = 'orange', hex = '#fb923c' },
  { name = 'amber', hex = '#fbbf24' },
  { name = 'lime', hex = '#a3e635' },
  { name = 'emerald', hex = '#34d399' },
  { name = 'teal', hex = '#2dd4bf' },
  { name = 'cyan', hex = '#22d3ee' },
  { name = 'sky', hex = '#38bdf8' },
  { name = 'indigo', hex = '#818cf8' },
  { name = 'violet', hex = '#a78bfa' },
  { name = 'fuchsia', hex = '#e879f9' },
  { name = 'pink', hex = '#f472b6' },
}

-- How long "there is no git repo here" is believed, so that `git init` shows
-- up soon without searching the disk on every update.
local NO_REPO_RECHECK_SECONDS = 5

-- How many updates in a row the tint is put back after something removed it.
local MAX_RESTORES = 3

local config_opts = {
  palette = palette,
  show_badge = true,
  show_tab_index = false,
  set_retro_tab_bar = true,
}

local project_colors = {}
local project_roots = {}
local used_indices = {}
local used_index_count = 0
local window_state = {}
-- Goes up at each workspace switch, see apply_window_tint.
local workspace_now = nil
local workspace_switches = 0
-- The user's own config table, so their colors can be kept while tinting.
local user_config = {}
local handlers_registered = false

local function fnv1a(str)
  local hash = 2166136261
  for i = 1, #str do
    hash = hash ~ string.byte(str, i)
    hash = (hash * 16777619) & 0xffffffff
  end
  return hash
end

local function hash_to_index(seed, count)
  return (fnv1a(tostring(seed or 'default')) % count) + 1
end

local function hex_to_hue(hex)
  if type(hex) ~= 'string' or #hex < 7 then
    return 0
  end
  local r = (tonumber(hex:sub(2, 3), 16) or 0) / 255
  local g = (tonumber(hex:sub(4, 5), 16) or 0) / 255
  local b = (tonumber(hex:sub(6, 7), 16) or 0) / 255
  local max = math.max(r, g, b)
  local min = math.min(r, g, b)
  local d = max - min
  if d == 0 then
    return 0
  end
  local h
  if max == r then
    h = ((g - b) / d) % 6
  elseif max == g then
    h = (b - r) / d + 2
  else
    h = (r - g) / d + 4
  end
  return (h * 60) % 360
end

local function hue_distance(a, b)
  local d = math.abs(a - b) % 360
  if d > 180 then
    d = 360 - d
  end
  return d
end

local palette_hues = nil
local palette_hues_for = nil
local function ensure_palette_hues()
  local colors = config_opts.palette
  if palette_hues_for == colors then
    return
  end
  palette_hues = {}
  for i, c in ipairs(colors) do
    palette_hues[i] = hex_to_hue(c.hex)
  end
  palette_hues_for = colors
end

local is_windows = tostring(wezterm.target_triple):find('windows') ~= nil

local function trim_slashes(path)
  return (path:gsub('/+$', ''))
end

local function home_dir()
  local home = os.getenv('HOME') or wezterm.home_dir or ''
  if is_windows then
    home = home:gsub('\\', '/')
  end
  return trim_slashes(home)
end

-- Opening for reading works on files and folders on macOS and Linux and never
-- touches the disk. Windows cannot open a folder, so look for a file inside.
-- Error 1 means "it is there, but you may not read it". Error 13 can mean that
-- too, or that `dir` itself is closed to you. Then any name in it gives 13.
local function is_repo(dir)
  local path = trim_slashes(dir) .. '/.git'
  local file, _, code = io.open(path, 'r')
  if code == 13 then
    local other, _, other_code = io.open(path .. '-is-this-folder-open', 'r')
    if other then
      other:close()
    end
    return other_code ~= 13
  end
  if not file and code ~= 1 then
    file, _, code = io.open(path .. '/HEAD', 'r')
  end
  if file then
    file:close()
  end
  return file ~= nil or code == 1 or code == 13
end

local function dirname(path)
  local parent = path:match('^(.*)/[^/]+$')
  if not parent then
    return nil
  end
  parent = trim_slashes(parent)
  return parent == '' and '/' or parent
end

-- my-mac, my-mac.local and my-mac.lan are one computer. An IP address counts whole.
local function short_host(host)
  host = host:lower()
  return host:match('^[%d.]+$') or host:match('^[^.]*')
end

-- macOS can rename the computer when it joins another network, while shells that
-- are already open keep reporting the old name. So every name seen since WezTerm
-- started counts as this computer. It is checked when the config is loaded, which
-- is before the first shell starts, and on every update.
local own_hosts = {}
local own_hosts_saved = false

local function see_own_host()
  local ok, own = pcall(wezterm.hostname)
  if ok and type(own) == 'string' and own ~= '' and not own_hosts[short_host(own)] then
    own_hosts[short_host(own)] = true
    own_hosts_saved = false
  end
end

-- Keeps the names through a config reload. Not called while the config is being
-- loaded, because WezTerm loads it again for every tint.
local function remember_own_hosts()
  see_own_host()
  if own_hosts_saved then
    return
  end
  own_hosts_saved = true
  pcall(function()
    for name in pairs(wezterm.GLOBAL.wezterm_window_tint_hosts or {}) do
      own_hosts[name] = true
    end
    wezterm.GLOBAL.wezterm_window_tint_hosts = own_hosts
  end)
end

local function is_local_host(host)
  if type(host) ~= 'string' or host == '' then
    return true
  end
  local short = short_host(host)
  if short == 'localhost' or short == '127.0.0.1' or short == '[::1]' then
    return true
  end
  remember_own_hosts()
  -- Without a name of its own to compare with, treat everything as local.
  return next(own_hosts) == nil or own_hosts[short] == true
end

-- Returns the folder, and the host name if the folder is on another computer.
local function folder_from_url(url)
  if not url then
    return nil
  end
  local ok, path, host = pcall(function()
    return url.file_path, url.host
  end)
  if not ok or type(path) ~= 'string' or path == '' then
    return nil
  end
  if is_windows then
    -- /C:/Users/will
    path = path:gsub('^/(%a:)', '%1')
  end
  if is_local_host(host) then
    return path
  end
  return path, host
end

local function project_root_for_url(url)
  local cwd, remote_host = folder_from_url(url)
  if not cwd then
    return nil
  end
  local dir = trim_slashes(cwd)
  if dir == '' then
    dir = '/'
  end
  if remote_host then
    -- The folder is not on this disk, so there is no looking for .git.
    return remote_host .. ':' .. dir
  end

  local known = project_roots[dir]
  if known then
    local age = os.time() - known.checked_at
    if known.is_repo or (age >= 0 and age < known.recheck_after) then
      return known.root
    end
  end

  local stop = home_dir()
  local started = os.time()
  local root, found = dir, false
  local candidate = dir
  while candidate do
    if is_repo(candidate) then
      root, found = candidate, true
      break
    end
    if candidate == stop or candidate == '/' then
      break
    end
    candidate = dirname(candidate)
  end

  -- A disk that does not answer, such as a network folder after leaving that
  -- network, freezes every WezTerm window while it is read. Don't look again.
  local now = os.time()
  project_roots[dir] = {
    root = root,
    is_repo = found,
    checked_at = now,
    recheck_after = now - started >= 2 and math.huge or NO_REPO_RECHECK_SECONDS,
  }
  return root
end

local function pick_diverse_index(root)
  ensure_palette_hues()
  local colors = config_opts.palette
  local n = #colors
  if used_index_count >= n then
    return hash_to_index(root, n)
  end
  if used_index_count == 0 then
    return hash_to_index(root, n)
  end

  local best_score = -1
  local best = {}
  for i = 1, n do
    if not used_indices[i] then
      local min_d = 360
      for j = 1, n do
        if used_indices[j] then
          local d = hue_distance(palette_hues[i], palette_hues[j])
          if d < min_d then
            min_d = d
          end
        end
      end
      if min_d > best_score then
        best_score = min_d
        best = { i }
      elseif min_d == best_score then
        best[#best + 1] = i
      end
    end
  end

  if #best == 0 then
    return hash_to_index(root, n)
  end
  return best[hash_to_index(root, #best)]
end

-- A config reload starts a new Lua state and forgets every table above.
-- wezterm.GLOBAL survives that (but not quitting), so the colors and the
-- windows that show a badge are noted there. Colors are stored by hex because
-- the palette may be edited between reloads.
local remembered_loaded = false
local badge_windows = {}

local function load_remembered()
  if remembered_loaded then
    return
  end
  remembered_loaded = true
  pcall(function()
    local saved = wezterm.GLOBAL.wezterm_window_tint
    if not saved then
      return
    end
    -- pairs() on GLOBAL gives wrapped values that equal no string. Indexing
    -- gives the string itself.
    for root in pairs(saved.colors) do
      local hex = saved.colors[root]
      for index, entry in ipairs(config_opts.palette) do
        if entry.hex == hex then
          project_colors[root] = { name = entry.name, hex = hex, root = root, index = index }
          if not used_indices[index] then
            used_indices[index] = true
            used_index_count = used_index_count + 1
          end
          break
        end
      end
    end
    for id in pairs(saved.badge_windows) do
      badge_windows[id] = true
    end
  end)
end

local function remember()
  local colors = {}
  for root, color in pairs(project_colors) do
    -- GLOBAL refuses text that is not valid UTF-8.
    if not color.ephemeral and utf8.len(root) then
      colors[root] = color.hex
    end
  end
  pcall(function()
    wezterm.GLOBAL.wezterm_window_tint = { colors = colors, badge_windows = badge_windows }
  end)
end

local function assign_color(root, ephemeral)
  if not root or root == '' then
    return nil
  end
  load_remembered()
  if project_colors[root] then
    return project_colors[root]
  end

  local colors = config_opts.palette
  local index = pick_diverse_index(root)

  if not ephemeral and not used_indices[index] then
    used_indices[index] = true
    used_index_count = used_index_count + 1
  end
  local color = {
    name = colors[index].name,
    hex = colors[index].hex,
    root = root,
    index = index,
    ephemeral = ephemeral,
  }
  project_colors[root] = color
  if not ephemeral then
    remember()
  end
  return color
end

local function color_for_pane(pane)
  if not pane then
    return nil
  end

  local root = project_root_for_url(pane:get_current_working_dir())
  if not root then
    return assign_color('pane:' .. tostring(pane:pane_id()), true)
  end
  return assign_color(root)
end

local function merge_table(base, patch)
  local result = {}
  for key, value in pairs(base or {}) do
    result[key] = value
  end
  for key, value in pairs(patch or {}) do
    result[key] = value
  end
  return result
end

local function compact_root(root)
  -- wezterm.format refuses text that is not valid UTF-8.
  if not utf8.len(root) then
    root = root:gsub('[\x80-\xff]', '?')
  end
  local home = home_dir()
  if home ~= '' and (root == home or root:sub(1, #home + 1) == home .. '/') then
    return '~' .. root:sub(#home + 1)
  end
  return root
end

local function copy(value)
  if type(value) ~= 'table' then
    return value
  end
  local result = {}
  for key, item in pairs(value) do
    result[key] = copy(item)
  end
  return result
end

local function same(a, b)
  if type(a) ~= 'table' or type(b) ~= 'table' then
    return a == b
  end
  for key, item in pairs(a) do
    if not same(item, b[key]) then
      return false
    end
  end
  for key in pairs(b) do
    if a[key] == nil then
      return false
    end
  end
  return true
end

-- WezTerm replaces a whole config key (`colors`, `window_frame`) with the
-- window's override, so an override has to contain the user's settings too.
--   user:    what wezterm.lua says
--   current: what the window's override holds now
--   written: what this plugin put there last time
--   tint:    the keys this plugin sets
-- A key in `current` that differs from `written` was set by someone else, such
-- as a key binding, and is kept.
local function with_tint(user, current, written, tint)
  local result = copy(user or {})
  for key, value in pairs(current or {}) do
    if not same(value, written[key]) then
      result[key] = copy(value)
    end
  end
  for key, value in pairs(tint) do
    result[key] = copy(value)
  end
  return result
end

local function in_palette(hex)
  for _, entry in ipairs(config_opts.palette) do
    if entry.hex == hex then
      return true
    end
  end
  return false
end

local function apply_window_tint(window, pane, color)
  if not window or not color then
    return
  end

  local id = tostring(window:window_id())
  local signature = color.root .. ':' .. color.hex
  local overrides = window:get_config_overrides() or {}
  local frame_now = overrides.window_frame or {}
  local shown = frame_now.border_left_color
  local tinted = shown ~= nil
  local state = window_state[id]
  -- The border color is missing when something else, such as a key binding,
  -- cleared the overrides. Then the tint has to be put back. When it is gone
  -- again every time, another handler clears it on every update. Give up then:
  -- each round reloads the config twice.
  local restores = 0
  -- Switching workspaces shows another window, with another id, in the same
  -- frame. The overrides and badge belong to the frame, so what is there now can
  -- be the tint of the window that was shown before.
  -- With more projects than colors, that tint can be the same color, so also
  -- write everything once after each switch.
  local ok, workspace = pcall(function()
    return window:active_workspace()
  end)
  if ok and workspace ~= workspace_now then
    workspace_now = workspace
    workspace_switches = workspace_switches + 1
  end
  local from_other = (tinted and shown ~= color.hex and in_palette(shown))
    or (state ~= nil and state.switches ~= workspace_switches)
  if state and state.signature == signature and not from_other then
    -- A key binding can also clear only `colors`, which leaves the border.
    if tinted and overrides.colors and overrides.colors.tab_bar then
      state.restores = 0
      return
    end
    if state.restores >= MAX_RESTORES then
      return
    end
    restores = state.restores + 1
  end

  local frame_tint = {
    active_titlebar_bg = color.hex,
    inactive_titlebar_bg = '#161616',
    active_titlebar_fg = '#111111',
    inactive_titlebar_fg = '#9a9a9a',
    border_left_color = color.hex,
    border_right_color = color.hex,
    border_bottom_color = color.hex,
    border_top_color = color.hex,
    border_left_width = '0.12cell',
    border_right_width = '0.12cell',
    border_bottom_height = '0.12cell',
    border_top_height = '0.12cell',
  }
  local tab_bar_tint = {
    background = '#111111',
    active_tab = {
      bg_color = color.hex,
      fg_color = '#111111',
      intensity = 'Bold',
    },
    inactive_tab = {
      bg_color = '#1c1c1c',
      fg_color = '#c6c6c6',
    },
    inactive_tab_hover = {
      bg_color = '#262626',
      fg_color = color.hex,
    },
    new_tab = {
      bg_color = '#111111',
      fg_color = color.hex,
    },
  }

  local user_colors = user_config.colors or {}
  local user_frame = user_config.window_frame or {}
  local colors_now = overrides.colors or {}
  local tab_bar_now = colors_now.tab_bar or {}
  local written = state and state.written
  if not written then
    written = { colors = {}, tab_bar = {}, window_frame = {} }
    if tinted then
      -- This window was tinted before the config was reloaded. What it holds is
      -- a copy of the old settings, so start again from the new ones.
      colors_now, tab_bar_now, frame_now = {}, {}, {}
    end
  end

  overrides.colors = with_tint(user_colors, colors_now, written.colors, {
    tab_bar = with_tint(user_colors.tab_bar, tab_bar_now, written.tab_bar, tab_bar_tint),
  })
  overrides.window_frame = with_tint(user_frame, frame_now, written.window_frame, frame_tint)
  window:set_config_overrides(overrides)

  window_state[id] = {
    signature = signature,
    restores = restores,
    switches = workspace_switches,
    -- Without the keys other people set, or they would be dropped next time.
    written = {
      colors = with_tint(user_colors, nil, nil, {}),
      tab_bar = with_tint(user_colors.tab_bar, nil, nil, tab_bar_tint),
      window_frame = with_tint(user_frame, nil, nil, frame_tint),
    },
  }

  if config_opts.show_badge then
    window:set_left_status(wezterm.format({
      { Background = { Color = color.hex } },
      { Foreground = { Color = '#111111' } },
      { Attribute = { Intensity = 'Bold' } },
      { Text = '  ' .. string.upper(color.name) .. '  ' },
      { Background = { Color = '#111111' } },
      { Foreground = { Color = color.hex } },
      { Text = ' ' .. compact_root(color.root) .. ' ' },
    }))
    if not badge_windows[id] then
      badge_windows[id] = true
      remember()
    end
  elseif badge_windows[id] then
    -- show_badge was turned off since this window got its badge.
    window:set_left_status('')
    badge_windows[id] = nil
    remember()
  end
end

local function tab_title(tab, config)
  local title = tab.tab_title
  if not title or #title == 0 then
    title = (tab.active_pane and tab.active_pane.title) or 'wezterm'
  end
  if config_opts.show_tab_index and tab.tab_index then
    local first = config and config.tab_and_split_indices_are_zero_based and 0 or 1
    title = (tab.tab_index + first) .. ': ' .. title
  end
  return title
end

local function warn(text)
  wezterm.log_warn('wezterm-window-tint: ' .. text)
end

-- WezTerm reads #f00 as #f00000 and refuses #rrggbbaa. Turn both, and hex without
-- the #, into #rrggbb, as the Hyper and Ghostty plugins do. The last two of eight
-- digits are transparency, which is dropped.
local function six_digits(hex)
  local digits = hex:match('^#?(%x+)$') or ''
  if #digits == 3 then
    return '#' .. digits:gsub('%x', '%0%0')
  elseif #digits == 6 or #digits == 8 then
    return '#' .. digits:sub(1, 6)
  end
  return hex
end

-- Drops palette entries WezTerm could not draw. Named colors are fine.
local function usable_palette(wanted)
  if type(wanted) ~= 'table' then
    warn('palette must be a list of { name, hex }, using the default palette')
    return palette
  end
  if wanted == palette then
    return palette
  end
  local colors = {}
  for i, entry in ipairs(wanted) do
    local hex = type(entry) == 'table' and entry.hex
    hex = type(hex) == 'string' and six_digits(hex)
    if hex and pcall(wezterm.color.parse, hex) then
      colors[#colors + 1] = {
        name = type(entry.name) == 'string' and entry.name ~= '' and entry.name or hex,
        hex = hex,
      }
    else
      warn(('palette entry %d has no usable hex color, skipped'):format(i))
    end
  end
  if #colors == 0 then
    warn('no usable palette entries, using the default palette')
    return palette
  end
  return colors
end

-- WezTerm wants a whole number of milliseconds and refuses the entire config
-- otherwise. Below a tenth of a second it would be busy doing nothing else.
local function interval_ms(seconds)
  local number = tonumber(seconds)
  if not number or number ~= number then
    warn('retint_interval_seconds must be a number, using 1')
    number = 1
  end
  number = math.max(0.1, math.min(number, 86400))
  return math.floor(number * 1000)
end

function M.apply_to_config(config, opts)
  user_config = config
  see_own_host()
  if opts ~= nil and type(opts) ~= 'table' then
    warn('options must be a table, using the defaults')
    opts = nil
  end
  config_opts = merge_table(config_opts, opts)
  config_opts.palette = usable_palette(config_opts.palette)

  if config_opts.set_retro_tab_bar then
    config.use_fancy_tab_bar = false
  end
  if config_opts.retint_interval_seconds ~= nil then
    config.status_update_interval = interval_ms(config_opts.retint_interval_seconds)
  elseif config.status_update_interval == nil then
    config.status_update_interval = 1000
  end

  if handlers_registered then
    return
  end
  handlers_registered = true

  wezterm.on('update-status', function(window, pane)
    remember_own_hosts()
    -- The launcher, the debug overlay and similar belong to no tab. They are
    -- not a project, so leave the window as it is while one is open.
    if pane and not pane:tab() then
      return
    end
    apply_window_tint(window, pane, color_for_pane(pane))
  end)

  wezterm.on('format-tab-title', function(tab, tabs, panes, config_, hover, max_width)
    local pane_info = tab.active_pane
    local color = nil
    if pane_info and pane_info.current_working_dir then
      local root = project_root_for_url(pane_info.current_working_dir)
      color = assign_color(root)
    end
    local title = wezterm.truncate_right(tab_title(tab, config_), math.max(1, max_width - 3))

    if tab.is_active and color then
      return {
        { Background = { Color = color.hex } },
        { Foreground = { Color = '#111111' } },
        { Attribute = { Intensity = 'Bold' } },
        { Text = ' ' .. title .. ' ' },
      }
    end

    if color then
      return {
        { Background = { Color = '#1c1c1c' } },
        { Foreground = { Color = color.hex } },
        { Text = ' ' .. title .. ' ' },
      }
    end

    return {
      { Text = ' ' .. title .. ' ' },
    }
  end)
end

return M
