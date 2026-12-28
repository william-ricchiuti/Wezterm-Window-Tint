'use strict'

const { test } = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const { spawnSync } = require('node:child_process')

const root = path.join(__dirname, '..')

// npm users get the root file, WezTerm's plugin loader reads plugin/init.lua.
test('both copies of the Lua module are the same', () => {
  const plugin = fs.readFileSync(path.join(root, 'plugin', 'init.lua'), 'utf8')
  const copy = fs.readFileSync(path.join(root, 'wezterm-window-tint.lua'), 'utf8')
  assert.ok(plugin === copy, 'run: cp plugin/init.lua wezterm-window-tint.lua')
})

function findLua() {
  const names = process.env.LUA ? [process.env.LUA] : ['lua5.4', 'lua-5.4', 'lua']
  return names.find((name) => {
    const result = spawnSync(name, ['-e', 'assert(_VERSION == "Lua 5.4")'])
    return !result.error && result.status === 0
  })
}

const lua = findLua()

// Lua may be missing on a contributor's machine. CI sets REQUIRE_LUA so that a
// missing Lua fails there instead of being skipped.
test('Lua tests', { skip: !lua && !process.env.REQUIRE_LUA && 'Lua 5.4 not found' }, () => {
  assert.ok(lua, 'Lua 5.4 not found')
  const result = spawnSync(lua, ['tests/run.lua'], { cwd: root, encoding: 'utf8' })
  console.log(result.stdout)
  assert.equal(result.status, 0, result.stdout + result.stderr)
})
