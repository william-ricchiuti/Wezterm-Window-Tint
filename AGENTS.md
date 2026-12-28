# AGENTS.md

This repository contains a small WezTerm Lua config module.

- Keep the module dependency-free.
- Prefer compatibility with the stable WezTerm release for macOS.
- Do not add generated package artifacts.
- Do not push, tag or publish without William's explicit approval.
- Edit `plugin/init.lua`, then `cp plugin/init.lua wezterm-window-tint.lua`. The
  two must stay the same: WezTerm's plugin loader uses the first, npm the second.
- Run `npm test` before committing. It needs Lua 5.4 for the module tests.
