return function(t)
  local mock, test, equal = t.mock, t.test, t.equal

  local function text(options, title, index, opts)
    local state = mock.load({ home = '/Users/will' }).apply(options)
    return state.tab(mock.tab_info('/Users/will/a', title, true, index), opts).text
  end

  test('tab numbers are off by default', function()
    equal(text(nil, 'zsh', 0), ' zsh ')
  end)

  test('show_tab_index puts the tab number back', function()
    equal(text({ show_tab_index = true }, 'zsh', 0), ' 1: zsh ')
    equal(text({ show_tab_index = true }, 'zsh', 1,
      { config = { tab_and_split_indices_are_zero_based = true } }), ' 1: zsh ')
  end)

  test('a long title still fits with the number', function()
    equal(utf8.len(text({ show_tab_index = true }, ('x'):rep(40), 11)) <= 16, true)
  end)
end
