# Changelog

Entries for 0.1.1 through 0.1.6 were reconstructed from git tags and commits.
Dates are the tagged commit dates.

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
