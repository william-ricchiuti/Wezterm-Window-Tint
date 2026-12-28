# Changelog

Entries for 0.1.1 through 0.1.6 were reconstructed from git tags and commits.
Dates are the tagged commit dates.

## 0.2.0 - 2026-12-28

The default look is the same: the same projects opened in the same order get the
same colors. None of this was tried in a real WezTerm window yet.

### Fixed

- Your own `config.colors` and `config.window_frame` settings are kept. They
  went back to WezTerm's defaults about a second after a window opened.
- The tint comes back after a key binding clears the window's overrides or colors. It stops
  after three times in a row, so it does not fight another handler forever.
- Saving `wezterm.lua` no longer starts the colors over. Quitting still does.
- `/` gets a color. It used to keep the previous project's.
- Switching workspaces and back shows the right project's tint and badge.
- Opening the launcher or debug overlay no longer changes the tint and badge.
- `git init` in a folder you already visited is noticed after a few seconds.
  Folders on a disk that answers too slowly are not checked again.
- With OSC 7 over SSH, remote folders are no longer looked up on the local disk.
  They show as `host:/path`. Your own folders stay local when macOS renames the
  computer on another network.
- `/Users/willy` is no longer shortened to `~y` when your home is `/Users/will`.
- Repos on read-only disks are found.
- Palette colors such as `#f00`, `#ff000080` and `ff0000` are all read as
  `#ff0000`. WezTerm refused the second, and the others were not spread by hue.
- Bad palette entries are skipped with a warning instead of an error on every
  update. `retint_interval_seconds` accepts fractions such as `0.5`, which used
  to make WezTerm refuse the whole config.
- Your own `status_update_interval` is kept unless you pass
  `retint_interval_seconds`.
- Turning `show_badge` off also removes badges that are already shown.
- npm installer: installs where WezTerm looks for modules, also inside WezTerm
  with a `~/.wezterm.lua` and with `XDG_CONFIG_HOME` set. It understands
  `--config-dir=~/folder`, refuses an empty path, accepts installing the same
  file twice, and tells you when the file is a link.
- Docs: how to update the plugin, the reload shortcut, when colors change, and
  shell snippets that work for folders with `#`, `?`, `%` or `;` in the name.
  The fish snippet only runs in interactive shells.

### Added

- `show_tab_index` option, off by default, to show tab numbers.
- `--help` and `--version` for the npm installer.
- Tests for the Lua module and the installer, run by CI on Linux and macOS.
- The minimum WezTerm version is stated: 20240127. Older versions gave errors.

## 0.1.6 - 2026-06-28

- Color selection now picks the unused palette slot farthest in hue from the
  colors already in use, so nearby tabs no longer land on similar shades. Ties
  are broken per project root for stability. (483eefb)
- Removed the unused random seed helper. (483eefb)

## 0.1.5 - 2026-06-22

- Fixed duplicate tab colors caused by palette exhaustion: color assignment
  always searches for an unused palette slot instead of falling back to an
  unchecked random pick. (010959e)
- Temporary `pane:<id>` roots used before cwd reporting arrives no longer use
  up palette slots. (010959e)
- Project root detection stops walking up at `$HOME`. (010959e)
- `apply_to_config` registers its WezTerm event handlers once per process.
  (010959e)

## 0.1.4 - 2026-05-30

- npm package renamed to the unscoped `wezterm-window-tint`; README install
  commands updated to `npx wezterm-window-tint install`. (865bb7b)
- First version available on the npm registry.

## 0.1.3 - 2026-05-30

- Version bump only (580c407). The commit changes nothing but the version in
  `package.json`, and the history does not record why. No user-facing changes.

## 0.1.2 - 2026-05-30

- npm package renamed to `@william.ricchiuti/wezterm-window-tint`. (d8d963f)
  This scoped name is not on the npm registry.

## 0.1.1 - 2026-05-30

- Added an npm installer package that copies the Lua module into the WezTerm
  config directory, with `--dry-run`, `--force` and `--config-dir` options.
  (a5dd175)
- Package name at this version was `@willytop8/wezterm-window-tint`. This
  scoped name is not on the npm registry.

## 0.1.0 - 2026-05-19

- Initial shareable Lua module.
- Native WezTerm plugin entrypoint via `wezterm.plugin.require`.
- Project root detection by nearest `.git` parent.
- Runtime-scoped palette assignment with first-12 collision avoidance.
- Active window, frame, tab bar, active tab, and status badge tinting.
- Live cwd retint support via WezTerm cwd reporting / OSC 7.
