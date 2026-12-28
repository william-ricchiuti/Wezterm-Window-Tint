-- The user's own settings have to survive the tint.
return function(t)
  local mock, test, equal = t.mock, t.test, t.equal
  local home = '/Users/will'

  local function mine()
    return {
      colors = {
        foreground = '#aabbcc',
        ansi = { '#000000', '#ff0000' },
        tab_bar = {
          inactive_tab_edge = '#575757',
          new_tab_hover = { bg_color = '#333333', fg_color = '#eeeeee' },
          background = '#222222',
        },
      },
      window_frame = { font_size = 14, border_left_width = '1cell' },
    }
  end

  test('config.colors and config.window_frame are kept', function()
    local state = mock.load({ home = home }).apply(nil, mine())
    local window = mock.window(0)
    state.tick(window, mock.pane(home .. '/a'))
    local got = window:effective()
    equal(got.colors.foreground, '#aabbcc')
    equal(got.colors.ansi, { '#000000', '#ff0000' })
    equal(got.colors.tab_bar.inactive_tab_edge, '#575757')
    equal(got.colors.tab_bar.new_tab_hover.bg_color, '#333333')
    equal(got.window_frame.font_size, 14)
    -- The tint itself still wins.
    equal(got.colors.tab_bar.background, '#111111')
    equal(got.window_frame.border_left_width, '0.12cell')
  end)

  test('the tint does not change the user config table', function()
    local config = mine()
    local state = mock.load({ home = home }).apply(nil, config)
    state.tick(mock.window(0), mock.pane(home .. '/a'))
    equal(config.colors, mine().colors)
    equal(config.window_frame, mine().window_frame)
  end)

  test('settings made after apply_to_config are kept too', function()
    local state = mock.load({ home = home }).apply()
    state.config.colors = { background = '#010203' }
    local window = mock.window(0)
    state.tick(window, mock.pane(home .. '/a'))
    equal(window:effective().colors.background, '#010203')
  end)

  test('edited and removed settings take effect after a reload', function()
    local window = mock.window(0)
    mock.load({ home = home }).apply(nil, mine()).tick(window, mock.pane(home .. '/a'))
    local config = mine()
    config.colors.foreground = '#ffffff'
    config.colors.ansi = nil
    config.window_frame.font_size = nil
    mock.load({ home = home }).apply(nil, config).tick(window, mock.pane(home .. '/a'))
    local got = window:effective()
    equal(got.colors.foreground, '#ffffff')
    equal(got.colors.ansi, nil)
    equal(got.window_frame.font_size, nil)
  end)

  test('colors set by a key binding stay through later tints', function()
    local state = mock.load({ home = home }).apply(nil, mine())
    local window = mock.window(0)
    -- Also when the key binding ran before the first tint.
    window:set_config_overrides({ colors = { cursor_bg = '#0000ff' }, font_size = 20 })
    state.tick(window, mock.pane(home .. '/a'))
    local overrides = window:get_config_overrides()
    overrides.colors.background = '#00ff00'
    overrides.colors.tab_bar.inactive_tab_edge = '#123456'
    overrides.window_frame.font_size = 9
    window:set_config_overrides(overrides)
    for _, name in ipairs({ '/b', '/c', '/d' }) do
      state.tick(window, mock.pane(home .. name))
    end
    local got = window:effective()
    equal(got.colors.cursor_bg, '#0000ff')
    equal(got.colors.background, '#00ff00')
    equal(got.colors.foreground, '#aabbcc')
    equal(got.colors.tab_bar.inactive_tab_edge, '#123456')
    equal(got.window_frame.font_size, 9)
    equal(got.font_size, 20)
  end)

  test('the tint comes back after something clears the overrides', function()
    local state = mock.load({ home = home }).apply()
    local window = mock.window(0)
    state.tick(window, mock.pane(home .. '/a'))
    local hex = window:tint()
    window:set_config_overrides({})
    state.tick(window, mock.pane(home .. '/a'))
    equal(window:tint(), hex)
  end)

  test('the tab bar tint comes back after a key binding clears only the colors', function()
    local state = mock.load({ home = home }).apply(nil, mine())
    local window = mock.window(0)
    state.tick(window, mock.pane(home .. '/a'))
    local overrides = window:get_config_overrides()
    overrides.colors = nil
    window:set_config_overrides(overrides)
    state.tick(window, mock.pane(home .. '/a'))
    local got = window:effective()
    equal(got.colors.tab_bar.active_tab.bg_color, window:tint())
    equal(got.colors.foreground, '#aabbcc')
  end)

  test('clearing the overrides now and then never wears the tint out', function()
    local state = mock.load({ home = home }).apply()
    local window = mock.window(0)
    for _ = 1, 10 do
      window:set_config_overrides({})
      state.tick(window, mock.pane(home .. '/a'))
      state.tick(window, mock.pane(home .. '/a'))
      equal(window:tint() ~= nil, true)
    end
  end)

  test('a handler that replaces all overrides on every update is not fought forever', function()
    local state = mock.load({ home = home }).apply()
    local window = mock.window(0)
    local function rounds(count, folder)
      local before = window.reloads
      for _ = 1, count do
        window:set_config_overrides({ window_background_opacity = 0.9 })
        state.tick(window, mock.pane(home .. folder))
      end
      return window.reloads - before
    end
    -- The first tint and three more, each cleared again: two reloads a time.
    equal(rounds(20, '/a'), 9)
    equal(rounds(20, '/a'), 0)
    -- Another project is worth trying again.
    equal(rounds(20, '/b') > 0, true)
  end)

  test('another plugin that sets its own border color is not fought', function()
    local state = mock.load({ home = home }).apply()
    local window = mock.window(0)
    state.tick(window, mock.pane(home .. '/a'))
    local overrides = window:get_config_overrides()
    overrides.window_frame.border_left_color = '#ffffff'
    window:set_config_overrides(overrides)
    local reloads = window.reloads
    state.tick(window, mock.pane(home .. '/a'))
    equal(window.reloads, reloads)
  end)
end
