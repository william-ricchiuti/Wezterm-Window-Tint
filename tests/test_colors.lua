-- Which project gets which color, and what a default window looks like. These
-- pin the look people already have: they passed before any fix was made.
return function(t)
  local mock, test, equal = t.mock, t.test, t.equal

  local function sequence(state, paths)
    local window = mock.window(0)
    local names = {}
    for _, path in ipairs(paths) do
      state.tick(window, mock.pane(path))
      table.insert(names, (window.status:match('^%s*(%S+)')))
    end
    return table.concat(names, ' ')
  end

  test('14 projects opened in order get the colors they always had', function()
    local paths = {}
    for i = 1, 14 do
      paths[i] = '/no-such-place/project-' .. i
    end
    equal(sequence(mock.load({ home = '/Users/will' }).apply(), paths),
      'ORANGE SKY FUCHSIA LIME EMERALD VIOLET PINK ROSE INDIGO AMBER TEAL CYAN CYAN LIME')
  end)

  test('the first 12 projects get 12 different colors', function()
    local state, seen, count = mock.load({ home = '/Users/will' }).apply(), {}, 0
    local window = mock.window(0)
    for i = 1, 12 do
      state.tick(window, mock.pane('/no-such-place/p' .. i))
      if not seen[window:tint()] then
        seen[window:tint()], count = true, count + 1
      end
    end
    equal(count, 12)
  end)

  test('a default window: frame, tab bar and badge', function()
    local state = mock.load({ home = '/Users/will' }).apply()
    local window = mock.window(0)
    state.tick(window, mock.pane('/Users/will/code/alpha'))
    local hex = '#22d3ee'
    equal(state.config, { use_fancy_tab_bar = false, status_update_interval = 1000 }, 'config')
    equal(window.overrides, {
      window_frame = {
        active_titlebar_bg = hex,
        inactive_titlebar_bg = '#161616',
        active_titlebar_fg = '#111111',
        inactive_titlebar_fg = '#9a9a9a',
        border_left_color = hex,
        border_right_color = hex,
        border_bottom_color = hex,
        border_top_color = hex,
        border_left_width = '0.12cell',
        border_right_width = '0.12cell',
        border_bottom_height = '0.12cell',
        border_top_height = '0.12cell',
      },
      colors = {
        tab_bar = {
          background = '#111111',
          active_tab = { bg_color = hex, fg_color = '#111111', intensity = 'Bold' },
          inactive_tab = { bg_color = '#1c1c1c', fg_color = '#c6c6c6' },
          inactive_tab_hover = { bg_color = '#262626', fg_color = hex },
          new_tab = { bg_color = '#111111', fg_color = hex },
        },
      },
    }, 'overrides')
    equal(window.status, '  CYAN   ~/code/alpha ', 'badge')
  end)

  test('an unchanged project does not reload the config again', function()
    local state = mock.load({ home = '/Users/will' }).apply()
    local window = mock.window(0)
    for _ = 1, 5 do
      state.tick(window, mock.pane('/Users/will/code/alpha'))
    end
    equal(window.reloads, 1)
  end)

  test('a git repo and its subfolders share one color', function()
    local root = t.folders({ 'repo/.git', 'repo/src/deep' })
    local state = mock.load({ home = root }).apply()
    local window = mock.window(0)
    state.tick(window, mock.pane(root .. '/repo/src/deep'))
    equal(window.status:match('~%S*'), '~/repo')
    state.tick(window, mock.pane(root .. '/repo/'))
    equal(window.reloads, 1)
  end)

  test('a worktree, whose .git is a file, counts as a repo', function()
    local root = t.folders({ 'tree/src' })
    local file = assert(io.open(root .. '/tree/.git', 'w'))
    file:write('gitdir: elsewhere\n')
    file:close()
    local state = mock.load({ home = root }).apply()
    local window = mock.window(0)
    state.tick(window, mock.pane(root .. '/tree/src'))
    equal(window.status:match('~%S*'), '~/tree')
  end)

  test('tabs: color of an active and an inactive tab', function()
    local state = mock.load({ home = '/Users/will' }).apply()
    equal(state.tab(mock.tab_info('/Users/will/code/alpha', 'a', true)),
      { text = ' a ', bg = '#22d3ee', fg = '#111111' })
    equal(state.tab(mock.tab_info('/Users/will/code/alpha', 'a', false)),
      { text = ' a ', bg = '#1c1c1c', fg = '#22d3ee' })
    equal(state.tab(mock.tab_info(nil, 'a', true)), { text = ' a ' })
  end)
end
