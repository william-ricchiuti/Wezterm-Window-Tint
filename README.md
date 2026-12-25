# WezTerm Window Tint

Colors each [WezTerm](https://wezterm.org/) window by the project in its active
tab or pane, so you can tell your terminals apart at a glance.

A project is the nearest folder with a `.git`, looking upward from the pane's
folder. Without one, the folder itself counts as the project. The color shows in
the window border, the tab bar, the tabs, and a badge with the color's name and
the project path.

![WezTerm Window Tint showing project-colored terminal tabs and window chrome](docs/screenshot.png)

It needs WezTerm 20240127 or newer. The tests use a stand-in for WezTerm, not a
real window, and nobody has tried it on Windows. Issues welcome.

I built it to replace [Hyper-WindowTint](https://github.com/william-ricchiuti/Hyper-WindowTint),
and there is a version for Ghostty too:
[Ghostty-Window-Tint](https://github.com/william-ricchiuti/Ghostty-Window-Tint).

## Install

### Native WezTerm plugin

Add this to `~/.config/wezterm/wezterm.lua`:

```lua
local wezterm = require 'wezterm'
local config = wezterm.config_builder()

local window_tint = wezterm.plugin.require('https://github.com/william-ricchiuti/Wezterm-Window-Tint')

window_tint.apply_to_config(config, {
  show_badge = true,
  set_retro_tab_bar = true,
})

return config
```

If you already have a `wezterm.lua`, add only the `wezterm.plugin.require(...)`
and `window_tint.apply_to_config(config, ...)` lines before `return config`.

WezTerm reloads by itself when you save the file. To reload by hand, press
`Cmd+R` on macOS or `Ctrl+Shift+R`.

To update later, press `Ctrl+Shift+L` to open WezTerm's debug overlay, run this
line there, then reload:

```lua
wezterm.plugin.update_all()
```

Do not put that line in `wezterm.lua`. WezTerm runs that file again each time
the tint changes, so it would check for updates each time.

### npm

This copies the Lua module into your WezTerm config folder:

```sh
npx wezterm-window-tint install
```

Then add this to your `wezterm.lua` before `return config`:

```lua
require('wezterm-window-tint').apply_to_config(config, {
  show_badge = true,
  set_retro_tab_bar = true,
})
```

To update later, run `npx wezterm-window-tint@latest install --force`, then
reload. `--dry-run` shows what would happen, and `--config-dir <path>` installs
into another folder. Without it, the file goes into `$XDG_CONFIG_HOME/wezterm`,
or `~/.config/wezterm` when that is not set.

### By hand

Copy `wezterm-window-tint.lua` into `~/.config/wezterm/`, then add the same
lines as for npm.

### Uninstall

1. Remove the plugin's lines from `wezterm.lua`.
2. If you used npm or copied the file, delete `wezterm-window-tint.lua` from
   your config folder.
3. Quit and reopen WezTerm. Windows that are already open keep their last tint.

## Changing color when you `cd`

WezTerm can often see the folder of a local shell by itself. If changing
directories does not change the color, or you want it to work over SSH, let the
shell report its folder with an escape sequence called OSC 7. Add the lines for
your shell, then restart it. WezTerm's own
[shell integration](https://wezterm.org/shell-integration.html) does the same.

These were run in zsh 5.9, bash 5.2 and fish 3.7 on Linux, also with folder names
like `c#` and `100%`. The bash 3.2 that comes with macOS was not tested.

### zsh

Add to `~/.zshrc`:

```zsh
_osc7_cwd() {
  emulate -L zsh -o extendedglob -o no_multibyte
  local LC_ALL=C
  printf '\e]7;file://%s%s\e\\' "${HOST:-localhost}" \
    "${PWD//(#m)[^A-Za-z0-9\/._~-]/%${(l:2::0:)$(( [##16] #MATCH ))}}"
}
autoload -Uz add-zsh-hook
add-zsh-hook chpwd _osc7_cwd
add-zsh-hook precmd _osc7_cwd
```

### bash

Add to the end of `~/.bashrc` (on a Mac: `~/.bash_profile`):

```bash
_osc7_cwd() {
  local status=$? LC_ALL=C i c out=
  for (( i = 0; i < ${#PWD}; i++ )); do
    c=${PWD:i:1}
    case $c in
      [a-zA-Z0-9/._~-]) out+=$c ;;
      *) printf -v c '%d' "'$c"; printf -v c '%%%02X' $(( c & 255 )); out+=$c ;;
    esac
  done
  printf '\e]7;file://%s%s\e\\' "${HOSTNAME:-localhost}" "$out"
  return $status
}
if [[ ${PROMPT_COMMAND[*]} != *_osc7_cwd* ]]; then
  PROMPT_COMMAND="_osc7_cwd${PROMPT_COMMAND:+; $PROMPT_COMMAND}"
fi
```

### fish

Add to `~/.config/fish/config.fish`:

```fish
if status is-interactive
    function _osc7_cwd --on-event fish_prompt
        printf '\e]7;file://%s%s\e\\' $hostname (string escape --style=url -- $PWD)
    end
end
```

## Settings

```lua
window_tint.apply_to_config(config, {
  show_badge = true,
  show_tab_index = false,
  set_retro_tab_bar = true,
  retint_interval_seconds = 1,
  palette = {
    { name = 'rose', hex = '#fb7185' },
    { name = 'orange', hex = '#fb923c' },
    { name = 'amber', hex = '#fbbf24' },
  },
})
```

- `show_badge`: show a left status badge with the color name and project path.
- `show_tab_index`: put the tab number in front of the title, as in `1: zsh`.
- `set_retro_tab_bar`: set `use_fancy_tab_bar = false` for reliable tab tinting.
- `retint_interval_seconds`: how often to check the active pane's folder. The
  minimum is 0.1. Leave it out to keep a `status_update_interval` you already
  set.
- `palette`: your own colors instead of the 12 built-in ones. Entries WezTerm
  cannot read are skipped with a warning in the debug overlay. Text on the tint
  is near black (`#111111`), so dark colors are hard to read.

## How colors are picked

- Each new project takes the unused color farthest in hue from the ones in use,
  so the first 12 all differ. From the 13th on, colors repeat.
- The same projects opened in the same order get the same colors. In another
  order they can get others.
- A project keeps its color until you quit WezTerm, also when you reload the
  config. Closing a tab does not free its color.
- Folders outside a repo use up colors too.
- `git init` in a folder you already visited is noticed after a few seconds.
  If that folder was already inside another repo, such as a home folder kept in
  git, reload the config.

## Known limitations

- **Your config.** The plugin replaces the title bar colors, border colors and
  border sizes in `window_frame`, and `background`, `active_tab`, `inactive_tab`,
  `inactive_tab_hover` and `new_tab` in `colors.tab_bar`. Your other settings
  are kept.
- **Key tables.** Every color change reloads the config for that window. That
  ends an active key table, such as a resize mode.
- **Tab titles.** WezTerm only runs the first `format-tab-title` handler. To use
  your own, register it before `apply_to_config`. You lose the tab colors, not
  the window tint. The plugin's titles leave out WezTerm's progress indicator.
- **Left status.** The badge is only written when the project changes, so your
  own handler that writes the left status will win.
- **SSH.** If the remote shell reports its folder, every folder there counts as
  its own project, shown as `host:/path`. The plugin cannot look for `.git`
  there.
- **Symlinks.** A folder reached through a symlink counts as a different project
  from the real one.
- **Similar colors.** Some colors look nearly the same to color-blind people. In
  a simulation: sky and fuchsia, amber and lime, and indigo and violet with
  deuteranopia; indigo, violet and fuchsia with protanopia. The badge shows the
  name.

## How it works

On every status update, once a second by default, the plugin asks WezTerm for the
active pane's folder, finds the project, and sets its color as an override for
that window. If something else clears the override, it is put back, up to three
times in a row. The colors in use are kept in `wezterm.GLOBAL`, which survives a
config reload but not a restart.

## Tests

```sh
npm test
```

This needs Node and Lua 5.4. Without Lua, the module tests are skipped.

## License

MIT
