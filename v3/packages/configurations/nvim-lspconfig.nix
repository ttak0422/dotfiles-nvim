{
  pkgs,
  lib,
  sources,
  definitions,
  luaConfig,
  luaCheck,
  inputs',
}:
with sources;
{
  doc = ''
    # nvim-lspconfig

    ## 概要
    Neovim 標準 LSP クライアント向けのサーバー設定集。

    ## 主な機能
    - 言語サーバーごとの起動・ルート検出設定を提供する。
    - `vim.lsp.config()` による設定拡張に対応する。

    ## 使い方
    `vim.lsp.enable("pyright")` のように設定を有効にする。`:LspInfo` または `:checkhealth vim.lsp` で状態を確認する。旧 `require("lspconfig").….setup()` は非推奨。

    C# はプロジェクトまたはソリューション内の `*.cs` を開くと csharp-ls が起動する。
    `gd` で定義へ移動し、`gr` で参照を検索する。F# は Ionide が担当する。

    Markdown は markdown-oxide を使用する。`.git`・`.obsidian`・`.moxide.toml` をルートとして、
    ノート・見出し・ブロックへのリンク補完、`gd` による移動、`gr` による参照元検索を提供する。
    ファイル監視の動的登録を有効にし、外部で追加したノートも索引に反映する。
    補完はノート名で検索する（例: `[[Target Note#He`）。v0.25.12 ではハイフンを含むブロック ID は解決できないため、`^blockid` のような ID を使う。
    Track のノートでは `[[ノート名]]` や `[[id:123|表示名]]`、アクションリンクに対する markdown-oxide の `Unresolved Reference` を非表示にする。
    通常の Markdown リンク、同じファイル内の `[[#見出し]]`、track-lsp の診断はそのまま表示する。

    ## 要件
    Neovim 0.11.3 以上。各言語サーバーを別途導入し、必要なルートマーカーや実行パスを設定する。

    ## 出典
    - [固定バージョンの README](https://github.com/neovim/nvim-lspconfig/blob/f196f193519c804a86a0bf84d31663c3e80f6625/README.md)
    - [markdown-oxide の Neovim 設定](https://github.com/Feel-ix-343/markdown-oxide/blob/v0.25.12/README.md#neovim)
  '';

  plugin = sources.nvim-lspconfig.overrideAttrs {
    dependencies = [ ];
  };
  dependPlugins = [
    definitions.cmp-nvim-lsp
  ];
  config = luaConfig ({
    code = # lua
      ''
        vim.lsp.log.set_level(vim.log.levels.ERROR)
        local severity = vim.diagnostic.severity
        local diagnostic_min_severity = { kotlin_lsp = severity.INFO }
        local publish_diagnostics = vim.lsp.handlers["textDocument/publishDiagnostics"]
        vim.lsp.handlers["textDocument/publishDiagnostics"] = function(err, result, ctx, config)
          local client = vim.lsp.get_client_by_id(ctx.client_id)
          local threshold = client and diagnostic_min_severity[client.name]
          if threshold and result and result.diagnostics then
            result.diagnostics = vim.tbl_filter(function(diagnostic)
              return not diagnostic.severity or diagnostic.severity <= threshold
            end, result.diagnostics)
          end
          return publish_diagnostics(err, result, ctx, config)
        end
        vim.diagnostic.config({
          severity_sort = true,
          signs = {
            text = {
              [severity.ERROR] = "",
              [severity.WARN] = "",
              [severity.INFO] = "",
              [severity.HINT] = "",
            },
            numhl = {
              [severity.ERROR] = "",
              [severity.WARN] = "",
              [severity.INFO] = "",
              [severity.HINT] = "",
            },
          },
          update_in_insert = false,
          virtual_text = false,
        })
        vim.api.nvim_create_autocmd("LspAttach", {
          desc = "register lsp keymaps",
          callback = function(event)
            dofile(args.attach_path)({
              buf = event.buf,
              client = vim.lsp.get_client_by_id(event.data.client_id),
            })
          end,
        })
        local function is_track_reference(buf, cache, diagnostic)
          if not vim.startswith(diagnostic.message, "Unresolved Reference") then
            return false
          end
          local start, finish = diagnostic.range.start, diagnostic.range["end"]
          if start.line ~= finish.line then return false end
          -- Oxide groups references by line. Keep only the current row for
          -- this notification, so edits and other buffers cannot reuse it.
          if cache.row ~= start.line then
            cache.row = start.line
            cache.text = vim.api.nvim_buf_get_lines(buf, start.line, start.line + 1, false)[1]
          end
          local line = cache.text
          if not line then return false end
          -- Oxide 0.25.12 counts Unicode characters, even for non-BMP text.
          local first = vim.str_byteindex(line, "utf-32", start.character, false)
          local last = vim.str_byteindex(line, "utf-32", finish.character, false)
          local ref = line:sub(first + 1, last)
          if vim.startswith(ref, "[[") then
            -- Track needs a note key. Oxide still owns local [[#anchors]].
            return not ref:match("^%[%[%s*#")
          end
          local action = require("track.action")
          local link = action.markdown_link_at_cursor(ref, 1)
          return link and action.parse_action(link.action_target) ~= nil
        end

        local function publish_oxide_diagnostics(err, result, ctx, config)
          -- Use the notification's buffer and Track's own vault/alias detection.
          if not err and result and result.diagnostics and #result.diagnostics > 0 and package.loaded.track then
            local buf = vim.fn.bufnr(vim.uri_to_fname(result.uri))
            if buf > 0 and vim.api.nvim_buf_is_loaded(buf) and require("track.util").vault_of(buf) then
              local cache = {}
              result = vim.tbl_extend("force", {}, result, {
                diagnostics = vim.tbl_filter(function(diagnostic)
                  return not is_track_reference(buf, cache, diagnostic)
                end, result.diagnostics),
              })
            end
          end
          return vim.lsp.handlers["textDocument/publishDiagnostics"](err, result, ctx, config)
        end

        -- Merge with nvim-lspconfig's command, filetypes and root markers.
        vim.lsp.config("markdown_oxide", {
          handlers = { ["textDocument/publishDiagnostics"] = publish_oxide_diagnostics },
          capabilities = vim.tbl_deep_extend("force",
            require("cmp_nvim_lsp").default_capabilities(), {
              workspace = {
                didChangeWatchedFiles = { dynamicRegistration = true },
              },
            }),
        })
        vim.lsp.config("csharp_ls", {
          capabilities = require("cmp_nvim_lsp").default_capabilities(),
          root_dir = dofile("${../support/dotnet-root.lua}")(vim.lsp.config.csharp_ls.root_dir),
          -- csharp-ls expects an object for the csharp workspace section, even with defaults.
          settings = { csharp = vim.empty_dict() },
        })
        vim.lsp.enable({
          "bashls", "csharp_ls", "cssls", "dartls", "denols", "dhall_lsp_server", "eslint",
          "fennel_ls", "gopls", "html", "jsonls", "lua_ls", "markdown_oxide", "nil_ls",
          "pyright", "rubocop", "ruff", "solargraph", "taplo", "teal_ls",
          "terraformls", "vtsls", "yamlls",
        })
      '';
    args.attach_path = ../core/lsp-attach.lua;
  });
  tests.dotnet = luaCheck {
    name = "dotnet";
    script = builtins.readFile ../checks/dotnet.lua;
  };
  tests.markdown-oxide = luaCheck {
    name = "markdown-oxide";
    script = builtins.readFile ../checks/markdown-oxide.lua;
  };
  extraPackages = with pkgs; [
    bash-language-server
    csharp-ls
    dart
    deno
    dhall-lsp-server
    fennel-ls
    flutter
    go
    go-tools
    google-java-format
    gopls
    lua-language-server
    luajitPackages.teal-language-server
    markdown-oxide
    nil
    nixd
    pyright
    rubyPackages.solargraph
    rubyPackages.rubocop
    ruff
    rust-analyzer
    taplo
    terraform-ls
    typescript
    kotlin-lsp
    vscode-langservers-extracted
    vtsls
    yaml-language-server
  ];
}
