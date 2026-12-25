-- Runs the Lua tests: lua5.4 tests/run.lua
-- To test another copy of the module: WINDOW_TINT_MODULE=/path/to/it lua5.4 tests/run.lua

local here = arg[0]:match('^(.*)/[^/]*$') or '.'
package.path = here .. '/?.lua;' .. package.path

local mock = require 'mock'
mock.module_path = os.getenv('WINDOW_TINT_MODULE') or (here .. '/../plugin/init.lua')

local t = { mock = mock }
local passed, failed = 0, 0

function t.test(name, run)
  local ok, problem = xpcall(run, debug.traceback)
  if ok then
    passed = passed + 1
    print('ok    ' .. name)
  else
    failed = failed + 1
    print('FAIL  ' .. name .. '\n' .. problem)
  end
end

function t.equal(got, want, what)
  if not mock.same(got, want) then
    error(('%s: got %s, want %s'):format(what or 'value', tostring(got), tostring(want)), 2)
  end
end

-- A temporary folder that stands in for the disk. Names ending in .git are repos.
local sandboxes = {}
function t.folders(list)
  local pipe = assert(io.popen('cd "$(mktemp -d)" && pwd -P'))
  local root = pipe:read('l')
  pipe:close()
  table.insert(sandboxes, root)
  for _, name in ipairs(list) do
    t.mkdir(root .. '/' .. name)
  end
  return root
end

function t.mkdir(path)
  assert(os.execute("mkdir -p '" .. path .. "'"))
end

local files = {
  'test_colors',
  'test_user_config',
  'test_projects',
  'test_options',
  'test_reload',
  'test_tabs',
}
for _, name in ipairs(files) do
  require(name)(t)
end

for _, root in ipairs(sandboxes) do
  if root:match('/tmp') or root:match('/T/') then
    os.execute("rm -r '" .. root .. "'")
  end
end

print(('\n%d passed, %d failed'):format(passed, failed))
os.exit(failed == 0 and 0 or 1)
