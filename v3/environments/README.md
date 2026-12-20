# v3 environments

The profiles share `shared.nix`, core, and the same plugin definitions.

- `nix run .#v3/default`: terminal/default Neovim, including image.nvim and bg.nvim.
- `nix run .#v3/nagi -- README.md` opens the file with the pinned Nagi GUI and the v3 Neovim configuration.
- `nix run .#v3/nagi --override-input v3-nagi ../nagi -- README.md` uses a sibling Nagi checkout without changing the lock file.
- `nix build .#v3/nagi` builds the Neovim wrapper for use with `NAGI_NVIM="$PWD/result/bin/nvim" nagi`.
- `nix run .#v3/neovide`: Neovide with the dedicated Neovim wrapper and GUI settings.
- `nix build .#v3/neovide`: the dedicated `bin/nvim` wrapper, suitable for an existing Neovide with `--neovim-bin ./result/bin/nvim`.

The profiles currently retain the existing aarch64-darwin support boundary.
Each profile sets its own `NVIM_APPNAME`. Nagi uses `nvim-v3-nagi` and
reads its own window settings from
`$XDG_CONFIG_HOME/nagi/config.toml` (default `~/.config/nagi/config.toml`).
GUI profiles exclude image.nvim and bg.nvim, including the optional image
dependency of Obsidian. Their terminal backends require a TTY at startup.
Image clipboard operations (img-clip.nvim) remain available.

Neovide settings live in `neovide-settings.nix`; shared core has no GUI settings.
The existing `v3/graph` output still describes the default profile.
Inline environment checks are part of each profile's Divine checks; Neovide
check output names have a `neovide-` prefix to avoid collisions.

## Mimori sessions

The existing `v3-mimori` pin provides read-only observations. To try the managed
client, point that input at a checkout of Mimori v2 with the `neovim` package.
These commands leave the lock file unchanged. Replace `../mimori-agent-client`
with the path to that checkout.

```sh
nix run .#v3/default --override-input v3-mimori ../mimori-agent-client -- +Mimori
nix run .#v3/nagi --override-input v3-mimori ../mimori-agent-client
nix build --no-link --override-input v3-mimori ../mimori-agent-client \
  .#checks.aarch64-darwin.mimori-client .#checks.aarch64-darwin.komado-mimori
```

Use `:MimoriNew` to start a conversation. On first use the picker offers
Codex and Claude Code when their respective CLIs are available locally.
Mimori saves your choice locally and reuses it for new threads until you
change it with `:MimoriProfile`. Cancelling preserves your previous choice.
Configure authentication, provider and model in the selected CLI. For
Bedrock, configure Claude Code and select it in Mimori. Existing threads
keep their original adapter, including older Claude and Bedrock threads.

Use `:Mimori` to open the thread list. In Komado, press Enter on a status
row to open the corresponding thread in the editing area. Close the sidebar
to unsubscribe from its updates. The chat and any pending approvals remain
available in Mimori.

All profiles use the same runtime and discover harnesses at first use.
The default, Nagi and personal Neovide profiles share their selection and
sessions in `$XDG_STATE_HOME/mimori-v2/personal`. The `biz` and `neovide-biz`
profiles share a separate selection and sessions in
`$XDG_STATE_HOME/mimori-v2/business`. The state base defaults to
`~/.local/state`. An explicit `MIMORI_STATE_DIR` replaces the entire scope
directory. Keep separate paths for unrelated accounts and environments.

Mimori stores session metadata by default. To save conversation text for
turns sent from this editor, set `vim.g.mimori = { history = true }` before
the plugin loads. Saved text can be read by clients sharing the state directory.
