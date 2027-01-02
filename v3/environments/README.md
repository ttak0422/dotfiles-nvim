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

In Nagi's normal mode, place the cursor on a rendered Mermaid diagram,
image or formula to resize it in place. `Ctrl+=` and `Ctrl++` multiply its
width by 1.1. `Ctrl+-` divides it by 1.1. Elsewhere, or on older Nagi
builds without inline resizing, the same keys adjust the current window's
font size by the same factor.

Use `:NagiMarkdownZoom reset` to restore the automatic width. Double-click
a preview or run `:NagiMarkdownOverlay` to open it in an overlay.
Use `+` and `-` to zoom, `0` to fit and `Esc` to close.

In Markdown previews, `j`, `k`, `gj` and `gk` use `nagi.markdown.scroll_key`
to visit wrapped table rows and scroll by one wheel step when a tall preview
hides the next line. This also works when moving up from the text just below
a diagram. Other movements keep the profile's usual `gj` and `gk` behavior.
The profile owns these mappings. No scroll setting is needed in Nagi.

To match Mermaid labels to the window font, set `optimize_size = true` in
the `[markdown]` section of Nagi's config. It defaults to `false`.

Neovide settings live in `neovide-settings.nix`; shared core has no GUI settings.
The existing `v3/graph` output still describes the default profile.
Inline environment checks are part of each profile's Divine checks; Neovide
check output names have a `neovide-` prefix to avoid collisions.

## C# and F#

All five profiles use the .NET 11 SDK from `shared.nix`. Open a `.cs` file in a
`.csproj`, `.sln` or `.slnx` workspace to start csharp-ls. Open `.fs`, `.fsi`
or `.fsx` for Ionide and FsAutoComplete. Run `dotnet restore` in a fresh
checkout before using project references. Both languages use the nearest
`.sln` or `.slnx` directory when solutions are nested.

Use `gd` for a definition and `gr` for references. In F# buffers,
`:FSharpShowLoadedProjects` shows the workspace, `:FsiShow` opens F#
Interactive and `:FsiEvalBuffer` sends the buffer to it. Use Alt+Enter on a
line or selection to evaluate it and Alt+@ to toggle F# Interactive.
Ionide uses one interactive session per Neovim process. Run `:FsiReset`
to clear that session before evaluating code in a different solution.
In `:checkhealth vim.lsp`, expect `csharp_ls` for C# and `ionide` for F#.
Ionide starts FsAutoComplete once per solution and reuses it for scripts.
If you open several solutions, `:FSharpShowLoadedProjects` and
`:FSharpReloadWorkspace` use the server attached to the current F# buffer.
The shared `null-ls` client provides Fantomas formatting for F#.
C# uses csharp-ls for formatting. Press Ctrl+Enter in normal mode to format.

To test both language servers in the default profile, run the following check.

```sh
nix build --no-link .#checks.aarch64-darwin.dotnet
```

## Mimori sessions

All five profiles include Mimori v2 and its Goda runtime. Start from the
repository root with the pinned dependencies.

```sh
nix run .#v3/default -- +Mimori
nix run .#v3/nagi -- +KomadoMimori +MimoriNew
nix build --no-link \
  .#checks.aarch64-darwin.mimori-client .#checks.aarch64-darwin.komado-mimori \
  .#checks.aarch64-darwin.mimori-context
```

To try a sibling Mimori checkout with both Komado panels open, run
the following from the dotfiles-nvim root. The override leaves the lock file unchanged.

```sh
nix run .#v3/nagi --override-input v3-mimori ../mimori -- +KomadoMimori +MimoriToggle
```

The center stays available for ordinary editing. The two panels open
and close independently.

- **Left** — Ctrl-O toggles the workspace. `:KomadoMimori`
  focuses **Agent Status**, opening the workspace if needed. Press Enter
  on the heading for the full list or on a status row for its conversation.
  Both open on the right. Press `n` for a new draft, `r` to refresh and `q`
  to close the left panel.
- **Right** — Ctrl-Space or `:MimoriToggle` hides or restores the current
  session view. The first press opens the full list. Press `n` to write
  the first prompt in the middle of the right panel. The conversation
  header shows the session name and model. Use `/name My task` before
  the first send or `/rename Updated task` in a reply. In a conversation,
  press `i` to reply below the messages. Page Up and Page Down scroll
  history while you type. Esc then `q` returns to the full conversation
  and keeps the draft. `D` opens changes, Enter
  shows a patch and Backspace returns to the file list. `T` opens a shell.
  These views use the same window. Press `q` in the main conversation or
  list to hide the session.

Ctrl-Space works in normal and insert mode and inside the Mimori shell.
Drafts survive the toggle and reopen in normal mode. Ctrl-N and Ctrl-P
move through completion candidates.

**Agent Status** shows up to 10 sessions by default. Set `status_limit` to a
positive integer in `vim.g.mimori` to change the left panel only. Press `r`
in the left panel to apply a change while it is open. Extra sessions appear
as `+N more`. Press Enter on that row to open the full list.

```lua
vim.g.mimori = vim.tbl_extend("force", vim.g.mimori or {}, { status_limit = 5 })
```

Use `dd` on a session to hide it from **Agent Status**. Use a count such
as `3dd`, or select rows with `V` and press `d`. Only session rows in the
selection are affected. Press `u` to restore the last batch. The right
list, conversation, unread flags and running tasks are unchanged.

The color of a session name shows its status. Press `K` on the heading for
the color key, or on a row for its full title, status, model, last update
and pending counts. Press `K` again or move the cursor to close the preview.

Hidden rows stay hidden through refreshes and panel toggles in the current
editor. Starting or finishing a turn, a new approval request or a queue
change brings the session back. Restarting the editor clears the filter.

Use `:MimoriNew` to start a conversation. On first use the picker offers
Codex and Claude Code when their respective CLIs are available locally.
Mimori saves your choice locally and reuses it for new threads until you
change it with `:MimoriProfile`. Cancelling preserves your previous choice.
Configure authentication, provider and model in the selected CLI. For
Bedrock, configure Claude Code and select it in Mimori. Existing threads
keep their original adapter, including older Claude and Bedrock threads.

Mimori v2 uses its own state directory. The v1 collector's SQLite history
stays in place and is not imported.
The default, Nagi and personal Neovide profiles share their selection and
sessions in `$XDG_STATE_HOME/mimori-v2/personal`. The `biz` and `neovide-biz`
profiles share a separate selection and sessions in
`$XDG_STATE_HOME/mimori-v2/business`. The state base defaults to
`~/.local/state`. An explicit `MIMORI_STATE_DIR` replaces the entire scope
directory. Keep separate paths for unrelated accounts and environments.

Mimori saves recent conversation text in plaintext by default. Clients
sharing the state directory can read it. Opening a local Codex session
without a transcript can recover and save its messages without sending a
prompt. Set `history = false` in `vim.g.mimori` before the plugin loads to
disable new saves and recovery. This leaves existing history intact.

Nagi renders Markdown tables and closed `mermaid` and `html` blocks in
the conversation. The buffer keeps its `mimori` filetype and mappings.
Pending approvals and questions stay visible as source.

### Work context

All profiles include the Mimori, GitHub and Track CLIs. Open the context
browser directly or start with the Komado panel.

```sh
nix run .#v3/default -- +MimoriContext
nix run .#v3/nagi -- +KomadoMimori +MimoriContext
```

Press Enter on **Work Context** on the left or press `C` in a draft on
the right. Use `:MimoriTrack search terms` to search the current vault.
Enter on a result shows the saved note. Press `a` to append a quote to
the original draft, or `l` to link the note to Work. `:MimoriWork`
shows saved references and sessions. Press Enter to reopen either. The
left panel shows the title, review and CI summary while the detail is visible.

`:MimoriPR` opens the current GitHub PR. `:MimoriIssue` lists issues.
The context menu also includes Git worktrees, Bitbucket Cloud, Linear,
Jira Cloud and Confluence Cloud. Configure each service as described
in the [Mimori context guide](https://github.com/ttak0422/mimori/blob/2cc77d1336f2bd2fa5f2420736fe94188aa604cc/docs/context.md).
GitHub writes require confirmation.

Personal profiles use Track's current vault by default. Opening a Markdown
file keeps the vault selected by `TRACK_VAULT` or Track's configuration.
For `biz` and `neovide-biz`, set `MIMORI_BUSINESS_TRACK_VAULT` to a registry name or
absolute path to enable Track in Mimori. An explicit
`vim.g.mimori.context.track_vault` takes precedence for any profile.
Set options before the first Mimori or Komado command.

```lua
vim.g.mimori = vim.tbl_extend("force", vim.g.mimori or {}, {
  context = { track_vault = "research", watch_interval = 60000 },
})
```
