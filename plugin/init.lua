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

-- How many updates in a row the tint is put back after something removed it.
local MAX_RESTORES = 3

local config_opts = {
  palette = palette,
  show_badge = true,
  retint_interval_seconds = 1,
  set_retro_tab_bar = true,
}

local project_colors = {}
local project_roots = {}
local used_indices = {}
local used_index_count = 0
local window_state = {}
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

local function exists(path)
  if not path or path == '' then
    return false
  end
  local ok = os.rename(path, path)
  return ok == true
end

local function dirname(path)
  if not path or path == '' or path == '/' then
    return nil
  end
  local trimmed = path:gsub('/+$', '')
  local parent = trimmed:match('^(.*)/[^/]+$')
  if parent == '' then
    return '/'
  end
  return parent
end

local function cwd_from_uri(uri)
  if not uri then
    return nil
  end

  if type(uri) == 'userdata' or type(uri) == 'table' then
    local ok, path = pcall(function()
      return uri.file_path
    end)
    if ok and type(path) == 'string' and path ~= '' then
      return path
    end
  end

  local value = tostring(uri)
  local path = value:match('^file://[^/]*(/.*)$')
  if path then
    local ok, parsed = pcall(wezterm.url.parse, value)
    if ok and parsed and parsed.file_path then
      return parsed.file_path
    end
  end
  return value ~= '' and value or nil
end

local function project_root_for_cwd(cwd)
  if not cwd or cwd == '' then
    return nil
  end
  if project_roots[cwd] then
    return project_roots[cwd]
  end

  local dir = cwd:gsub('/+$', '')
  local home = os.getenv('HOME')
  local stop = (home and home ~= '' and home:gsub('/+$', '')) or nil
  local root = dir
  while dir do
    if exists(dir .. '/.git') then
      root = dir
      break
    end
    if stop and dir == stop then
      break
    end
    dir = dirname(dir)
  end

  project_roots[cwd] = root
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

local function assign_color(root, ephemeral)
  if not root or root == '' then
    return nil
  end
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
  }
  project_colors[root] = color
  return color
end

local function color_for_pane(pane)
  if not pane then
    return nil
  end

  local cwd = cwd_from_uri(pane:get_current_working_dir())
  local root = project_root_for_cwd(cwd)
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
  local home = os.getenv('HOME')
  if home and home ~= '' and root:sub(1, #home) == home then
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

local function apply_window_tint(window, pane, color)
  if not window or not color then
    return
  end

  local id = tostring(window:window_id())
  local signature = color.root .. ':' .. color.hex
  local overrides = window:get_config_overrides() or {}
  local frame_now = overrides.window_frame or {}
  local tinted = frame_now.border_left_color ~= nil
  local state = window_state[id]
  -- The border color is missing when something else, such as a key binding,
  -- cleared the overrides. Then the tint has to be put back. When it is gone
  -- again every time, another handler clears it on every update. Give up then:
  -- each round reloads the config twice.
  local restores = 0
  if state and state.signature == signature then
    if tinted then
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
  end
end

local function tab_title(tab)
  local title = tab.tab_title
  if title and #title > 0 then
    return title
  end
  return (tab.active_pane and tab.active_pane.title) or 'wezterm'
end

function M.apply_to_config(config, opts)
  user_config = config
  config_opts = merge_table(config_opts, opts or {})
  if type(config_opts.palette) ~= 'table' or #config_opts.palette == 0 then
    config_opts.palette = palette
  end

  if config_opts.set_retro_tab_bar then
    config.use_fancy_tab_bar = false
  end
  config.status_update_interval = config_opts.retint_interval_seconds * 1000

  if handlers_registered then
    return
  end
  handlers_registered = true

  wezterm.on('update-status', function(window, pane)
    apply_window_tint(window, pane, color_for_pane(pane))
  end)

  wezterm.on('format-tab-title', function(tab, tabs, panes, config_, hover, max_width)
    local pane_info = tab.active_pane
    local color = nil
    if pane_info and pane_info.current_working_dir then
      local root = project_root_for_cwd(cwd_from_uri(pane_info.current_working_dir))
      color = assign_color(root)
    end
    local title = wezterm.truncate_right(tab_title(tab), math.max(1, max_width - 3))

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
