-- A stand-in for the parts of WezTerm this plugin touches. It copies these
-- behaviours from the WezTerm source (paths are in github.com/wezterm/wezterm):
--
-- * Window overrides replace a whole config key, they are not merged into it.
--   (config/src/config.rs, default_config_with_overrides_applied)
-- * Values are copied when they are handed over, and a table that is met a
--   second time in the same value is dropped. (luahelper, lua_value_to_dynamic)
-- * Setting the overrides a window already has does nothing; anything else is a
--   full config reload. (wezterm-gui/src/termwindow/mod.rs, SetConfigOverrides)
-- * A working directory is a Url object with percent-decoded `file_path` and a
--   `host` that is nil when empty. `?` and `#` end the path. (url-funcs)
-- * An overlay pane belongs to no tab, so pane:tab() is nil. (pane/tab.md)
-- * Only the first format-tab-title handler runs. It runs twice per tab: first
--   with tab_max_width, then with the length of the first result on stable
--   20240203, or tab_max_width again on newer builds. (wezterm-gui/src/tabbar.rs)
-- * wezterm.GLOBAL holds only strings, numbers, booleans and tables, refuses
--   text that is not UTF-8, wants text keys, and survives a config reload.
--   Indexing it gives plain values, but the values from pairs() are userdata
--   that equal no string or number. (lua-api-crates/share-data)
-- * status_update_interval must be a whole number, not 500.0. (wezterm-dynamic)
--
-- It is a model, not WezTerm: nothing here draws a window.

local mock = {}

local function hand_over(value, seen)
  if type(value) ~= 'table' then
    return value
  end
  if seen[value] then
    return nil
  end
  seen[value] = true
  local copy = {}
  for key, item in pairs(value) do
    copy[key] = hand_over(item, seen)
  end
  return copy
end

function mock.same(a, b)
  if type(a) ~= 'table' or type(b) ~= 'table' then
    return a == b
  end
  for key, item in pairs(a) do
    if not mock.same(item, b[key]) then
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

-- wezterm.GLOBAL. Real values are userdata: pairs() and [] work, next() does not.
local shared = {}
local function to_shared(value)
  local kind = type(value)
  if kind == 'string' then
    assert(utf8.len(value), 'invalid utf-8')
  end
  assert(kind ~= 'function' and kind ~= 'thread', 'can only assign simple values')
  if kind ~= 'table' then
    return value
  end
  local items = {}
  for key, item in pairs(rawget(value, 'shared_items') or value) do
    assert(type(key) == 'string', 'this mock only takes text keys')
    items[key] = to_shared(item)
  end
  return setmetatable({ shared_items = items }, shared)
end
shared.__index = function(self, key)
  assert(type(key) == 'string', 'can only index objects using string values')
  return rawget(self, 'shared_items')[key]
end
shared.__newindex = function(self, key, value)
  assert(type(key) == 'string', 'can only index objects using string values')
  rawget(self, 'shared_items')[key] = to_shared(value)
end
shared.__pairs = function(self)
  local items = rawget(self, 'shared_items')
  return function(_, previous)
    local key, value = next(items, previous)
    if key ~= nil and getmetatable(value) ~= shared then
      local plain = value
      value = setmetatable({}, { __tostring = function() return tostring(plain) end })
    end
    return key, value
  end, self, nil
end

function mock.new_global()
  return to_shared({})
end

function mock.url(text)
  local scheme, host, path = text:gsub('[?#].*$', ''):match('^(%a+)://([^/]*)(/.*)$')
  assert(scheme, 'cannot parse ' .. text)
  path = path:gsub('%%(%x%x)', function(hex)
    return string.char(tonumber(hex, 16))
  end)
  return setmetatable({ file_path = path, host = host ~= '' and host or nil }, {
    __tostring = function()
      return text
    end,
  })
end

-- Loads the plugin the way a config load does: a fresh Lua state every time.
-- `opts`: home, env, global, hostname, target_triple, clock (a function), and
-- open, which stands in for io.open.
function mock.load(opts)
  opts = opts or {}
  local handlers = {}
  local warnings = {}
  local env = opts.env or {}
  if opts.home then
    env.HOME = opts.home
  end

  local wezterm = {
    GLOBAL = opts.global or mock.new_global(),
    home_dir = opts.home_dir or opts.home,
    target_triple = opts.target_triple or 'aarch64-apple-darwin',
    url = { parse = mock.url },
    color = {
      parse = function(text)
        assert(type(text) == 'string', 'expected a string')
        -- Hex without # is fine, and may have transparency. (color-types)
        local digits = #(text:match('^%x+$') or '')
        if text == 'red' or text:match('^#%x%x%x$') or text:match('^#%x%x%x%x%x%x$')
          or digits == 3 or digits == 6 or digits == 8 then
          return { text }
        end
        error('unknown color ' .. text)
      end,
    },
    on = function(name, handler)
      handlers[name] = handlers[name] or {}
      table.insert(handlers[name], handler)
    end,
    log_warn = function(text)
      table.insert(warnings, text)
    end,
    hostname = function()
      return opts.hostname or 'my-mac.local'
    end,
    format = function(items)
      local text = ''
      for _, item in ipairs(items) do
        assert(utf8.len(item.Text or ''), 'invalid utf-8')
        text = text .. (item.Text or '')
      end
      return text
    end,
    truncate_right = function(text, columns)
      assert(math.type(columns) == 'integer' and columns >= 0)
      local stop = utf8.offset(text, columns + 1)
      return stop and text:sub(1, stop - 1) or text
    end,
  }

  local sandbox = setmetatable({
    os = setmetatable({
      getenv = function(name)
        return env[name]
      end,
      time = opts.clock,
    }, { __index = os }),
    io = setmetatable({ open = opts.open }, { __index = io }),
    require = function(name)
      assert(name == 'wezterm')
      return wezterm
    end,
  }, { __index = _G })

  local state = {
    plugin = assert(loadfile(mock.module_path, 't', sandbox))(),
    wezterm = wezterm,
    warnings = warnings,
    config = {},
  }

  function state.apply(options, config)
    state.config = config or {}
    state.plugin.apply_to_config(state.config, options)
    local interval = state.config.status_update_interval
    assert(
      interval == nil or (math.type(interval) == 'integer' and interval >= 0),
      'WezTerm refuses status_update_interval = ' .. tostring(interval)
    )
    return state
  end

  -- One status update of `window` with `pane` in front.
  function state.tick(window, pane)
    window.config = state.config
    for _, handler in ipairs(handlers['update-status'] or {}) do
      handler(window, pane)
    end
  end

  -- What WezTerm would draw for a tab. `opts.max` is tab_max_width.
  function state.tab(info, opts2)
    opts2 = opts2 or {}
    local handler = handlers['format-tab-title'][1]
    local max = opts2.max or 16
    local function run(columns)
      return handler(info, { info }, {}, opts2.config or {}, opts2.hover or false, columns)
    end
    local items = run(max)
    if opts2.stable then
      items = run(math.min(max, utf8.len(wezterm.format(items))))
    end
    local drawn = { text = wezterm.format(items) }
    for _, item in ipairs(items) do
      if item.Background then
        drawn.bg = item.Background.Color
      elseif item.Foreground then
        drawn.fg = item.Foreground.Color
      end
    end
    return drawn
  end

  return state
end

function mock.window(id)
  local window = { reloads = 0, status = nil, config = {} }
  function window:window_id()
    return id
  end
  function window:get_config_overrides()
    return hand_over(self.overrides, {})
  end
  function window:set_config_overrides(overrides)
    overrides = hand_over(overrides, {})
    if not mock.same(overrides, self.overrides) then
      self.overrides = overrides
      self.reloads = self.reloads + 1
    end
  end
  function window:set_left_status(text)
    self.status = text
  end
  -- The config this window really uses.
  function window:effective()
    local result = {}
    for key, value in pairs(self.config) do
      result[key] = value
    end
    for key, value in pairs(self.overrides or {}) do
      result[key] = value
    end
    return result
  end
  function window:tint()
    local frame = self.overrides and self.overrides.window_frame
    return frame and frame.border_left_color
  end
  return window
end

-- `where` is a path, a file:// address, or nil for a pane without a known folder.
function mock.pane(where, opts)
  opts = opts or {}
  local url = where and mock.url(where:match('^file:') and where or 'file://' .. where)
  return {
    pane_id = function()
      return opts.id or 1
    end,
    get_current_working_dir = function()
      return url
    end,
    tab = function()
      if opts.overlay then
        return nil
      end
      return { tab_id = function() return 1 end }
    end,
  }
end

function mock.tab_info(where, title, active, index)
  return {
    tab_index = index or 0,
    tab_title = '',
    is_active = active or false,
    active_pane = {
      title = title,
      current_working_dir = where and mock.url(where:match('^file:') and where or 'file://' .. where),
    },
  }
end

return mock
