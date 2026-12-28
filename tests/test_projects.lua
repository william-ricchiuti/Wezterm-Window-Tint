-- Which folder counts as the project, and what the badge calls it.
return function(t)
  local mock, test, equal = t.mock, t.test, t.equal

  local function badge(window)
    return (window.status:gsub('^%s*%S+%s+', ''):gsub('%s+$', ''))
  end

  local last_window = 100
  local function badge_for(state, where, opts)
    last_window = last_window + 1
    local window = mock.window(last_window)
    state.tick(window, mock.pane(where, opts))
    return badge(window)
  end

  test('/ gets a color of its own', function()
    local state = mock.load({ home = '/Users/will' }).apply()
    local window = mock.window(0)
    state.tick(window, mock.pane('/Users/will/a'))
    local before = window:tint()
    state.tick(window, mock.pane('/'))
    equal(badge(window), '/')
    equal(window:tint() ~= before, true, 'a different color')
  end)

  test('opening an overlay leaves the window as it is', function()
    local state = mock.load({ home = '/Users/will' }).apply()
    local window = mock.window(0)
    state.tick(window, mock.pane('/Users/will/a'))
    local status, reloads = window.status, window.reloads
    state.tick(window, mock.pane(nil, { id = 57, overlay = true }))
    equal(window.status, status)
    equal(window.reloads, reloads)
  end)

  test('a real pane without a known folder still gets its own color', function()
    local state = mock.load({ home = '/Users/will' }).apply()
    local window = mock.window(0)
    state.tick(window, mock.pane('/Users/will/a'))
    state.tick(window, mock.pane(nil, { id = 57 }))
    equal(badge(window), 'pane:57')
  end)

  test('only the home folder itself is shortened to ~', function()
    local state = mock.load({ home = '/Users/will' }).apply()
    equal(badge_for(state, '/Users/will'), '~')
    equal(badge_for(state, '/Users/will/app'), '~/app')
    equal(badge_for(state, '/Users/willy/app'), '/Users/willy/app')
    equal(badge_for(mock.load({ home = '/Users/will/' }).apply(), '/Users/will/app'), '~/app')
  end)

  test('a folder name that is not UTF-8 still gets a badge', function()
    local state = mock.load({ home = '/Users/will' }).apply()
    equal(badge_for(state, '/Users/will/caf%E9'), '~/caf?')
  end)

  test('git init is noticed a few seconds later', function()
    local root = t.folders({ 'new/src' })
    local now = 1000
    local state = mock.load({ home = root, clock = function() return now end }).apply()
    equal(badge_for(state, root .. '/new/src'), '~/new/src')
    t.mkdir(root .. '/new/.git')
    now = now + 5
    equal(badge_for(state, root .. '/new/src'), '~/new')
  end)

  test('the disk is not searched again on every update', function()
    local root = t.folders({ 'new/src' })
    local state = mock.load({ home = root, clock = function() return 1000 end }).apply()
    badge_for(state, root .. '/new/src')
    t.mkdir(root .. '/new/.git')
    equal(badge_for(state, root .. '/new/src'), '~/new/src')
  end)

  test('a disk that does not answer is not asked again and again', function()
    -- For example a network folder after the laptop left that network. Every
    -- read freezes all of WezTerm until it times out.
    local now, reads = 1000, 0
    local function open(path)
      if path:find('/Volumes/nas', 1, true) == 1 then
        now, reads = now + 30, reads + 1
      end
      return nil, path .. ': No such file or directory', 2
    end
    local clock = function() return now end
    local state = mock.load({ home = '/Users/will', open = open, clock = clock }).apply()
    badge_for(state, '/Volumes/nas/docs')
    local first = reads
    for _ = 1, 20 do
      now = now + 10
      badge_for(state, '/Volumes/nas/docs')
    end
    equal(reads, first)
  end)

  test('a git repo above the home folder is not used, home itself is', function()
    local root = t.folders({ '.git', 'home/notes' })
    local state = mock.load({ home = root .. '/home' }).apply()
    equal(badge_for(state, root .. '/home/notes'), '~/notes')
    t.mkdir(root .. '/home/.git')
    state = mock.load({ home = root .. '/home' }).apply()
    equal(badge_for(state, root .. '/home/notes'), '~')
  end)

  test('a folder you may not enter belongs to the repo around it', function()
    -- Folders of other users, for example of a database. Root may enter them
    -- all, so the error is made here instead of on the disk.
    local root = t.folders({ 'app/.git', 'app/data/x' })
    local function open(path, mode)
      if path:find('/app/data/', 1, true) then
        return nil, path .. ': Permission denied', 13
      end
      return io.open(path, mode)
    end
    local state = mock.load({ home = root, open = open }).apply()
    equal(badge_for(state, root .. '/app/data'), '~/app')
    equal(badge_for(state, root .. '/app/data/x'), '~/app')
  end)

  test('a .git you may not read still makes a repo', function()
    local root = t.folders({ 'app/src' })
    local function open(path, mode)
      if path == root .. '/app/.git' or path:find('/app/.git/', 1, true) then
        return nil, path .. ': Permission denied', 13
      end
      return io.open(path, mode)
    end
    local state = mock.load({ home = root, open = open }).apply()
    equal(badge_for(state, root .. '/app/src'), '~/app')
  end)

  test('a folder on another computer is not looked up on this one', function()
    local root = t.folders({ 'app/.git', 'app/src' })
    local state = mock.load({ home = root }).apply()
    equal(badge_for(state, 'file://prod.example' .. root .. '/app/src'),
      'prod.example:' .. root .. '/app/src')
    equal(badge_for(state, 'file://prod.example/'), 'prod.example:/')
    equal(badge_for(state, 'file://10.0.0.5/srv'), '10.0.0.5:/srv')
  end)

  test('every way of naming this computer is local', function()
    local root = t.folders({ 'app/.git', 'app/src' })
    for own, names in pairs({
      ['my-mac.local'] = { '', 'localhost', '127.0.0.1', '[::1]', 'localhost.localdomain',
        'my-mac.local', 'my-mac', 'My-Mac.lan' },
      ['my-mac'] = { 'my-mac.local' },
      ['192.168.1.9'] = { '192.168.1.9' },
      [''] = { 'whatever' },
    }) do
      for _, name in ipairs(names) do
        local state = mock.load({ home = root, hostname = own }).apply()
        equal(badge_for(state, 'file://' .. name .. root .. '/app/src'), '~/app', name)
      end
    end
  end)

  test('a shell opened before the computer was renamed stays local', function()
    -- macOS takes a name from the network, and the shell keeps the one it had.
    local root = t.folders({ 'app/.git', 'app/src' })
    local opts = { home = root, hostname = 'my-mac.local', global = mock.new_global() }
    local state = mock.load(opts).apply()
    local window = mock.window(0)
    local function show(name)
      state.tick(window, mock.pane('file://' .. name .. root .. '/app/src'))
      return badge(window)
    end
    -- Renamed before the first update. A shell that started in between knows
    -- only the name from when the config was loaded.
    opts.hostname = 'dhcp-77.example.net'
    equal(show('my-mac.local'), '~/app')
    local reloads = window.reloads
    opts.hostname = 'my-mac-2.local'
    for _, name in ipairs({ 'my-mac.local', 'dhcp-77.example.net', 'my-mac-2.local' }) do
      equal(show(name), '~/app', name)
    end
    equal(window.reloads, reloads, 'no new tint')
    -- And after a config reload, when only the newest name is left to ask for.
    state = mock.load(opts).apply()
    for _, name in ipairs({ 'my-mac.local', 'dhcp-77.example.net', 'my-mac-2.local' }) do
      equal(show(name), '~/app', name)
    end
    equal(show('prod.example.net'), 'prod.example.net:' .. root .. '/app/src')
  end)

  test('another address in the same network is another computer', function()
    local state = mock.load({ home = '/Users/will', hostname = '192.168.1.9' }).apply()
    equal(badge_for(state, 'file://192.168.1.5/srv'), '192.168.1.5:/srv')
  end)

  test('Windows drive paths (model only, never run on Windows)', function()
    local state = mock.load({
      home_dir = 'C:\\Users\\will',
      target_triple = 'x86_64-pc-windows-msvc',
    }).apply()
    equal(badge_for(state, '/C:/Users/will/app'), '~/app')
    equal(badge_for(state, '/D:/work'), 'D:/work')
  end)

  test('switching workspaces and back brings the right tint and badge', function()
    -- WezTerm reuses the frame: the overrides stay, window_id() changes.
    -- (wezterm-gui/src/termwindow/mod.rs, SwitchToMuxWindow)
    local state = mock.load({ home = '/Users/will' }).apply()
    local id = 0
    local window = mock.window(0)
    function window:window_id()
      return id
    end
    state.tick(window, mock.pane('/Users/will/a'))
    local first = window:tint()
    id = 1
    state.tick(window, mock.pane('/Users/will/b'))
    local second = window:tint()
    equal(second ~= first, true, 'two colors')
    for _ = 1, 5 do
      id = 0
      state.tick(window, mock.pane('/Users/will/a'))
      equal(badge(window), '~/a')
      equal(window:tint(), first)
      id = 1
      state.tick(window, mock.pane('/Users/will/b'))
      equal(badge(window), '~/b')
      equal(window:tint(), second)
    end
  end)

  test('switching workspaces updates the badge when two projects share a color', function()
    local state = mock.load({ home = '/Users/will' }).apply()
    local window, id = mock.window(0), 0
    function window:window_id()
      return id
    end
    function window:active_workspace()
      return 'workspace ' .. id
    end
    -- Open projects until one repeats the first one's color.
    state.tick(window, mock.pane('/Users/will/p1'))
    local first, twin = window:tint(), nil
    for i = 2, 200 do
      state.tick(window, mock.pane('/Users/will/p' .. i))
      if window:tint() == first then
        twin = i
        break
      end
    end
    equal(twin ~= nil, true, 'a second project with this color')
    id = 1
    state.tick(window, mock.pane('/Users/will/p1'))
    id = 2
    state.tick(window, mock.pane('/Users/will/p' .. twin))
    equal(badge(window), '~/p' .. twin)
    id = 1
    state.tick(window, mock.pane('/Users/will/p1'))
    equal(badge(window), '~/p1')
    local reloads = window.reloads
    for _ = 1, 5 do
      state.tick(window, mock.pane('/Users/will/p1'))
    end
    equal(window.reloads, reloads, 'no more reloads')
  end)
end
