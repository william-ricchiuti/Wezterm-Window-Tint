-- A mistake in the options should cost a warning, not the whole config.
return function(t)
  local mock, test, equal = t.mock, t.test, t.equal
  local home = '/Users/will'

  local function tinted_with(options)
    local state = mock.load({ home = home }).apply(options)
    local window = mock.window(0)
    state.tick(window, mock.pane(home .. '/a'))
    return window, state
  end

  test('bad palette entries are skipped with a warning', function()
    local window, state = tinted_with({
      palette = { '#ff0000', { name = 'no hex' }, { name = 'odd', hex = '#zzzzzz' }, { name = 'ok', hex = '#123456' } },
    })
    equal(window:tint(), '#123456')
    equal(#state.warnings, 3)
  end)

  test('a palette entry without a name shows its hex', function()
    equal(tinted_with({ palette = { { hex = '#abcdef' } } }).status, '  #ABCDEF   ~/a ')
    equal(tinted_with({ palette = { { name = '', hex = '#abcdef' } } }).status, '  #ABCDEF   ~/a ')
  end)

  test('named colors, and hex with 3 or 8 digits or without #', function()
    for hex, want in pairs({
      red = 'red', ['#f0a'] = '#ff00aa', f0a = '#ff00aa',
      ['#12345680'] = '#123456', ['12345680'] = '#123456', ['123456'] = '#123456',
    }) do
      local window, state = tinted_with({ palette = { { hex = hex } } })
      equal(window:tint(), want, hex)
      equal(window.status, '  ' .. want:upper() .. '   ~/a ')
      equal(state.warnings, {})
    end
  end)

  test('3-digit colors are told apart by hue like 6-digit ones', function()
    local function order(palette)
      local state = mock.load({ home = home }).apply({ palette = palette })
      local window, result = mock.window(0), {}
      for i = 1, #palette do
        state.tick(window, mock.pane(home .. '/p' .. i))
        result[i] = window:tint()
      end
      return result
    end
    local function named(...)
      local palette = {}
      for i, hex in ipairs({ ... }) do
        palette[i] = { name = 'c' .. i, hex = hex }
      end
      return palette
    end
    equal(order(named('#f00', '#fa0', '#0f0', '#0ff', '#00f', '#f0f')),
      order(named('#ff0000', '#ffaa00', '#00ff00', '#00ffff', '#0000ff', '#ff00ff')))
  end)

  test('an empty or wrong palette falls back to the default one', function()
    for _, palette in ipairs({ {}, 'blue', { 'blue' } }) do
      equal(tinted_with({ palette = palette }):tint(), tinted_with():tint())
    end
  end)

  test('options that are not a table are ignored with a warning', function()
    local window, state = tinted_with('show_badge')
    equal(window:tint(), tinted_with():tint())
    equal(#state.warnings, 1)
  end)

  test('retint_interval_seconds always becomes a valid whole number', function()
    for seconds, want in pairs({
      [0.5] = 500, [1.5] = 1500, [2] = 2000, [0] = 100, [-3] = 100,
      ['2'] = 2000, soon = 1000, [math.huge] = 86400000,
    }) do
      local _, state = tinted_with({ retint_interval_seconds = seconds })
      equal(state.config.status_update_interval, want, tostring(seconds))
      equal(math.type(state.config.status_update_interval), 'integer')
    end
  end)

  test("the user's own status_update_interval is kept unless the option is given", function()
    local state = mock.load({ home = home })
    equal(state.apply(nil, { status_update_interval = 5000 }).config.status_update_interval, 5000)
    equal(state.apply({ retint_interval_seconds = 2 }, { status_update_interval = 5000 }).config.status_update_interval, 2000)
  end)

  test('the options from the README give no warnings', function()
    local _, state = tinted_with({ show_badge = true, set_retro_tab_bar = true })
    equal(state.warnings, {})
    equal(state.config.status_update_interval, 1000)
  end)
end
