# v3 environments

The profiles share `shared.nix`, core, and the same plugin definitions.

- `nix run .#v3/default`: terminal/default Neovim, including image.nvim and bg.nvim.
- `nix run .#v3/nagi -- README.md` opens the file with the pinned Nagi GUI and the v3 Neovim configuration.
- `nix run .#v3/nagi --override-input v3-nagi ../nagi -- README.md` uses a sibling Nagi checkout without changing the lock file.
- `nix build .#v3/nagi` builds the Neovim wrapper for use with `NAGI_NVIM="$PWD/result/bin/nvim" nagi`.
- `nix run .#v3/neovide`: Neovide with the dedicated Neovim wrapper and GUI settings.
- `nix build .#v3/neovide`: the dedicated `bin/nvim` wrapper, suitable for an existing Neovide with `--neovim-bin ./result/bin/nvim`.

The profiles currently retain the existing aarch64-darwin support boundary.
Each profile sets its own `NVIM_APPNAME`. Nagi uses `nvim-v3-nagi` and keeps
image.nvim and bg.nvim enabled. Nagi reads its own window settings from
`$XDG_CONFIG_HOME/nagi/config.toml` (default `~/.config/nagi/config.toml`).
Neovide excludes the terminal-graphics image.nvim and terminal-color bg.nvim
from the dependency graph, including Obsidian's optional image dependency.
Image clipboard operations (img-clip.nvim) remain available.

Neovide settings live in `neovide-settings.nix`; shared core has no GUI settings.
The existing `v3/graph` output still describes the default profile.
Inline environment checks are part of each profile's Divine checks; Neovide
check output names have a `neovide-` prefix to avoid collisions.
