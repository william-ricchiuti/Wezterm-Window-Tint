-- A config reload loads the plugin into a new Lua state. Only wezterm.GLOBAL
-- is carried over. Quitting WezTerm clears that too.
return function(t)
  local mock, test, equal = t.mock, t.test, t.equal
  local home = '/Users/will'

  local function colors(state, names)
    local window, result = mock.window(50), {}
    for _, name in ipairs(names) do
      state.tick(window, mock.pane(home .. name))
      result[name] = window:tint()
    end
    return result
  end

  test('projects keep their color through a reload, in any order', function()
    local global = mock.new_global()
    local names = { '/a', '/b', '/c' }
    local before = colors(mock.load({ home = home, global = global }).apply(), names)
    local after = colors(mock.load({ home = home, global = global }).apply(), { '/c', '/b', '/a' })
    equal(after, before)
  end)

  test('a new project after a reload avoids the colors in use', function()
    local names = {}
    for i = 1, 12 do
      names[i] = '/p' .. i
    end
    local first = { table.unpack(names, 1, 6) }
    local global = mock.new_global()
    colors(mock.load({ home = home, global = global }).apply(), first)
    local after = colors(mock.load({ home = home, global = global }).apply(), names)
    equal(after, colors(mock.load({ home = home }).apply(), names))
  end)

  test('colors no longer in the palette are given out anew', function()
    local global = mock.new_global()
    colors(mock.load({ home = home, global = global }).apply(), { '/a' })
    local state = mock.load({ home = home, global = global })
    state.apply({ palette = { { name = 'ok', hex = '#123456' } } })
    equal(colors(state, { '/a' }), { ['/a'] = '#123456' })
  end)

  test('quitting forgets the colors', function()
    colors(mock.load({ home = home }).apply(), { '/a', '/b' })
    equal(colors(mock.load({ home = home }).apply(), { '/b' }),
      colors(mock.load({ home = home }).apply(), { '/b' }))
  end)

  test('loading the config writes nothing to wezterm.GLOBAL', function()
    -- WezTerm runs wezterm.lua again, in a throwaway state, for every tint.
    local global = mock.new_global()
    mock.load({ home = home, global = global }).apply()
    equal(global.wezterm_window_tint, nil)
    equal(global.wezterm_window_tint_hosts, nil)
  end)

  test('a folder name that is not UTF-8 does not stop the others being kept', function()
    local global = mock.new_global()
    local names = { '/a', '/bad\xff', '/c' }
    local before = colors(mock.load({ home = home, global = global }).apply(), names)
    local after = colors(mock.load({ home = home, global = global }).apply(), { '/c', '/a' })
    equal(after['/a'], before['/a'])
    equal(after['/c'], before['/c'])
  end)

  test('turning show_badge off clears the old badge once', function()
    local global = mock.new_global()
    local window = mock.window(0)
    mock.load({ home = home, global = global }).apply().tick(window, mock.pane(home .. '/a'))
    local state = mock.load({ home = home, global = global }).apply({ show_badge = false })
    state.tick(window, mock.pane(home .. '/a'))
    equal(window.status, '')
    window.status = 'written by the user'
    state.tick(window, mock.pane(home .. '/b'))
    equal(window.status, 'written by the user')
    -- A window that never had a badge is not touched.
    local other = mock.window(1)
    state.tick(other, mock.pane(home .. '/a'))
    equal(other.status, nil)
  end)
end
