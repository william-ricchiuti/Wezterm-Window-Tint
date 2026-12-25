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

test('inside WezTerm with ~/.wezterm.lua, install into a folder WezTerm searches', () => {
  fs.writeFileSync(inHome('.wezterm.lua'), '')
  const result = run(['install'], { WEZTERM_CONFIG_DIR: home, WEZTERM_CONFIG_FILE: inHome('.wezterm.lua') })
  assert.equal(result.code, 0, result.err)
  assert.ok(!fs.existsSync(inHome('wezterm-window-tint.lua')))
  assert.ok(fs.existsSync(inHome('.config', 'wezterm', 'wezterm-window-tint.lua')))
  assert.ok(result.out.includes(`Add this to ${inHome('.wezterm.lua')} `))
})

test('WEZTERM_CONFIG_DIR is followed when WezTerm searches it', () => {
  assert.equal(run(['install'], { WEZTERM_CONFIG_DIR: inHome('.wezterm') }).code, 0)
  assert.ok(fs.existsSync(inHome('.wezterm', 'wezterm-window-tint.lua')))
})

test('XDG_CONFIG_HOME is used, and named in the next step', () => {
  const result = run(['install'], { XDG_CONFIG_HOME: inHome('xdg') })
  assert.equal(result.code, 0, result.err)
  assert.deepEqual(fs.readdirSync(home), ['xdg'])
  assert.ok(fs.existsSync(inHome('xdg', 'wezterm', 'wezterm-window-tint.lua')))
  assert.ok(result.out.includes(inHome('xdg', 'wezterm', 'wezterm.lua')))
})

test('~ in --config-dir is the home folder', () => {
  assert.equal(run(['install', '--config-dir=~/.wezterm']).code, 0)
  assert.ok(fs.existsSync(inHome('.wezterm', 'wezterm-window-tint.lua')))
  assert.equal(run(['install', '--config-dir', '~/x']).code, 0)
  assert.ok(fs.existsSync(inHome('x', 'wezterm-window-tint.lua')))
})

test('--config-dir without a path fails and writes nothing', () => {
  for (const args of [['--config-dir='], ['--config-dir'], ['--config-dir', ''], ['--config-dir', '--force']]) {
    const result = run(['install', ...args])
    assert.equal(result.code, 1, args.join(' '))
    assert.match(result.err, /requires a path/)
  }
  assert.deepEqual(fs.readdirSync(home), [])
})

test('a folder WezTerm does not search comes with the line that adds it', () => {
  const other = run(['install', '--config-dir', inHome('other')])
  assert.ok(other.out.includes(`package.path = "${inHome('other')}/?.lua" .. ';' .. package.path`))
  assert.ok(!run(['install']).out.includes('package.path'))
})

test('--help, --version and options before the command work', () => {
  assert.match(run(['install', '--help']).out, /Usage:/)
  assert.match(run([]).out, /Usage:/)
  assert.equal(run(['--version']).out.trim(), require('../package.json').version)
  assert.deepEqual(fs.readdirSync(home), [])
  assert.equal(run(['--dry-run', 'install']).code, 0)
  assert.equal(run(['--force']).code, 1)
})

test('installing the same file again is fine', () => {
  run(['install'])
  const again = run(['install'])
  assert.equal(again.code, 0, again.err)
  assert.match(again.out, /Already up to date/)
})

test('a linked file is named before it is written, even when the link is broken', () => {
  fs.mkdirSync(inHome('dotfiles'))
  const real = inHome('dotfiles', 'tint.lua')
  fs.symlinkSync(real, inHome('wezterm-window-tint.lua'))
  const refused = run(['install', '--config-dir', home])
  assert.equal(refused.code, 1)
  assert.ok(refused.err.includes(real))
  assert.ok(!fs.existsSync(real))
  const forced = run(['install', '--force', '--config-dir', home])
  assert.equal(forced.code, 0, forced.err)
  assert.ok(forced.out.includes(`is a link. The file it points to is written: ${real}`))
  assert.equal(fs.readFileSync(real, 'utf8'), moduleText)
})
