'use strict'

const { test, beforeEach, afterEach } = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const os = require('node:os')
const path = require('node:path')
const { spawnSync } = require('node:child_process')

const installer =
  process.env.WINDOW_TINT_INSTALLER ||
  path.join(__dirname, '..', 'bin', 'wezterm-window-tint.js')
const moduleText = fs.readFileSync(path.join(__dirname, '..', 'wezterm-window-tint.lua'), 'utf8')

let home

beforeEach(() => {
  home = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'window-tint-')))
})

afterEach(() => {
  fs.rmSync(home, { recursive: true, force: true })
})

// Runs the real installer in an empty home folder, with none of the caller's
// WezTerm or XDG settings.
function run(args, env = {}) {
  const result = spawnSync(process.execPath, [installer, ...args], {
    cwd: home,
    encoding: 'utf8',
    env: { PATH: process.env.PATH, HOME: home, USERPROFILE: home, ...env },
  })
  return { code: result.status, out: result.stdout, err: result.stderr }
}

function inHome(...parts) {
  return path.join(home, ...parts)
}

test('install copies the module into ~/.config/wezterm', () => {
  const result = run(['install'])
  assert.equal(result.code, 0, result.err)
  const file = inHome('.config', 'wezterm', 'wezterm-window-tint.lua')
  assert.equal(fs.readFileSync(file, 'utf8'), moduleText)
})

test('--dry-run writes nothing', () => {
  assert.equal(run(['install', '--dry-run']).code, 0)
  assert.deepEqual(fs.readdirSync(home), [])
})

test('a different file is kept unless --force is given', () => {
  const file = inHome('wezterm-window-tint.lua')
  fs.writeFileSync(file, 'mine')
  const refused = run(['install', '--config-dir', home])
  assert.equal(refused.code, 1)
  assert.match(refused.err, /already exists/)
  assert.equal(fs.readFileSync(file, 'utf8'), 'mine')
  assert.equal(run(['install', '--force', '--config-dir', home]).code, 0)
  assert.equal(fs.readFileSync(file, 'utf8'), moduleText)
})

test('an unknown command or option fails', () => {
  assert.equal(run(['instal']).code, 1)
  assert.equal(run(['install', '--forse']).code, 1)
})
