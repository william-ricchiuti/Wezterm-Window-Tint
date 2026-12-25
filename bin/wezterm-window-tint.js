#!/usr/bin/env node

'use strict'

const fs = require('fs')
const os = require('os')
const path = require('path')

const packageRoot = path.resolve(__dirname, '..')
const moduleName = 'wezterm-window-tint.lua'
const sourceFile = path.join(packageRoot, moduleName)

// The folders WezTerm searches when wezterm.lua says require('...'), with the
// usual one first. From make_lua_context in its config/src/lua.rs. WezTerm's own
// order differs: it looks in the XDG_CONFIG_DIRS folders before the usual one.
function searchedDirs() {
  const base = process.env.XDG_CONFIG_HOME || path.join(os.homedir(), '.config')
  const dirs = [path.join(base, 'wezterm')]
  if (process.platform !== 'win32' && process.env.XDG_CONFIG_DIRS) {
    for (const dir of process.env.XDG_CONFIG_DIRS.split(':').filter(Boolean)) {
      dirs.push(path.join(dir, 'wezterm'))
    }
  }
  dirs.push(path.join(os.homedir(), '.wezterm'))
  return dirs.map((dir) => path.resolve(dir))
}

// WezTerm sets WEZTERM_CONFIG_DIR in its own shells to the folder of the
// config file. With ~/.wezterm.lua that is the home folder, which it does not
// search for modules, so only follow it to a folder that is searched.
function defaultConfigDir() {
  const dirs = searchedDirs()
  const hint = process.env.WEZTERM_CONFIG_DIR
  return hint && dirs.includes(path.resolve(hint)) ? path.resolve(hint) : dirs[0]
}

// The config file WezTerm loads, in its own order.
function configFile() {
  if (process.env.WEZTERM_CONFIG_FILE) {
    return path.resolve(process.env.WEZTERM_CONFIG_FILE)
  }
  const inDirs = searchedDirs()
    .slice(0, -1)
    .map((dir) => path.join(dir, 'wezterm.lua'))
  const candidates = [path.join(os.homedir(), '.wezterm.lua'), ...inDirs]
  return candidates.find((file) => fs.existsSync(file)) || inDirs[0]
}

function printHelp() {
  console.log(`WezTerm Window Tint

Usage:
  wezterm-window-tint install [--force] [--dry-run] [--config-dir <path>]
  wezterm-window-tint help

Options:
  --force              Overwrite an existing ${moduleName} file.
  --dry-run            Show what would happen without writing files.
  --config-dir <path>  Install into another folder.
                       Default: ${defaultConfigDir()}
  --help, -h           Show this help.
  --version, -v        Show the version.

Recommended native WezTerm install:
  local window_tint = wezterm.plugin.require('https://github.com/william-ricchiuti/Wezterm-Window-Tint')
`)
}

// Shells leave the ~ in --config-dir=~/folder as it is.
function parseDir(value) {
  if (!value || value.startsWith('-')) {
    throw new Error('--config-dir requires a path')
  }
  if (value === '~' || value.startsWith('~/')) {
    return path.join(os.homedir(), value.slice(1))
  }
  return path.resolve(value)
}

function parseArgs(argv) {
  const options = { command: null, configDir: null, dryRun: false, force: false }

  for (let index = 0; index < argv.length; index += 1) {
    const arg = argv[index]

    if (arg === '--help' || arg === '-h') {
      return { command: 'help' }
    } else if (arg === '--version' || arg === '-v') {
      return { command: 'version' }
    } else if (arg === '--force') {
      options.force = true
    } else if (arg === '--dry-run') {
      options.dryRun = true
    } else if (arg === '--config-dir') {
      index += 1
      options.configDir = parseDir(argv[index])
    } else if (arg.startsWith('--config-dir=')) {
      options.configDir = parseDir(arg.slice('--config-dir='.length))
    } else if (arg.startsWith('-')) {
      throw new Error(`Unknown option: ${arg}`)
    } else if (options.command) {
      throw new Error(`Unexpected argument: ${arg}`)
    } else {
      options.command = arg
    }
  }

  if (!options.command) {
    if (argv.length > 0) {
      throw new Error('Missing command, did you mean install?')
    }
    options.command = 'help'
  }

  return options
}

function printNextSteps(targetDir) {
  const searched = searchedDirs().includes(targetDir)
  const pathLine = searched
    ? ''
    : `  package.path = ${JSON.stringify(path.join(targetDir, '?.lua'))} .. ';' .. package.path\n`

  if (!searched) {
    console.log(`
Note: WezTerm does not look for modules in ${targetDir} by itself.
The package.path line below tells it to.`)
  }

  console.log(`
Add this to ${configFile()} before "return config":

${pathLine}  require('wezterm-window-tint').apply_to_config(config, {
    show_badge = true,
    set_retro_tab_bar = true,
  })

WezTerm reloads when that file is saved. To reload by hand, press Cmd+R on
macOS or Ctrl+Shift+R.
`)
}

function lstat(file) {
  return fs.lstatSync(file, { throwIfNoEntry: false })
}

function install(options) {
  const targetDir = options.configDir || defaultConfigDir()
  const targetFile = path.join(targetDir, moduleName)

  if (!fs.existsSync(sourceFile)) {
    throw new Error(`Package file is missing: ${sourceFile}`)
  }

  const present = lstat(targetFile)
  const isLink = Boolean(present && present.isSymbolicLink())
  const linkTarget = isLink ? path.resolve(targetDir, fs.readlinkSync(targetFile)) : null

  if (present && fs.existsSync(targetFile)) {
    if (!fs.statSync(targetFile).isFile()) {
      throw new Error(`${targetFile} is not a file.`)
    }
    if (fs.readFileSync(targetFile).equals(fs.readFileSync(sourceFile))) {
      console.log(`Already up to date: ${targetFile}`)
      printNextSteps(targetDir)
      return
    }
  }

  if (present && !options.force) {
    throw new Error(
      `${targetFile} already exists${isLink ? ` (a link to ${linkTarget})` : ''}. ` +
        'Re-run with --force to overwrite it.'
    )
  }

  if (isLink) {
    console.log(`Note: ${targetFile} is a link. The file it points to is written: ${linkTarget}`)
  }

  if (options.dryRun) {
    console.log(`Would create directory: ${targetDir}`)
    console.log(`Would copy: ${sourceFile}`)
    console.log(`To: ${targetFile}`)
    printNextSteps(targetDir)
    return
  }

  fs.mkdirSync(targetDir, { recursive: true })
  fs.copyFileSync(sourceFile, targetFile)

  console.log(`Installed ${targetFile}`)
  printNextSteps(targetDir)
}

function main() {
  const options = parseArgs(process.argv.slice(2))

  if (options.command === 'help') {
    printHelp()
  } else if (options.command === 'version') {
    console.log(require('../package.json').version)
  } else if (options.command === 'install') {
    install(options)
  } else {
    throw new Error(`Unknown command: ${options.command}`)
  }
}

try {
  main()
} catch (error) {
  console.error(`Error: ${error.message}`)
  console.error('Run `wezterm-window-tint help` for usage.')
  process.exitCode = 1
}
