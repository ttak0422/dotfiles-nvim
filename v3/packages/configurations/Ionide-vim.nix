{
  pkgs,
  lib,
  sources,
  definitions,
  luaConfig,
  inputs',
}:
with sources;
{
  plugin = sources.Ionide-vim.overrideAttrs (old: {
    # Keep project notifications quiet and route project lists, reloads and
    # configuration notifications to the server for the active solution.
    patches = (old.patches or [ ]) ++ [ ../../patches/ionide-workspace.patch ];
  });
  dependPlugins = [ definitions.cmp-nvim-lsp ];
  doc = ''
    # Ionide-Vim

    ## 概要
    FsAutoComplete を利用して Vim / Neovim に F# 開発支援を追加する。

    ## 主な機能
    - F# の構文強調、補完、診断とコード操作。
    - F# Interactive への式・バッファ送信。

    ## 使い方
    `*.fs`・`*.fsi`・`*.fsx` を開いて利用する。`:FSharpShowLoadedProjects` で現在のソリューションのプロジェクトを確認し、`:FSharpReloadWorkspace` で再読み込みする。`:FsiShow`・`:FsiEvalBuffer` で FSI を操作する。

    ## 要件
    Neovim または Vim 8 以降、.NET Core SDK、FsAutoComplete。組み込み LSP は Neovim 0.11.3 以降が必要で、Vim / 旧 Neovim では LanguageClient-neovim を使用する。

    ## 出典
    - [上流 README（固定リビジョン）](https://github.com/ionide/Ionide-vim/blob/30aac182c9652f37b5ce65942e5cc32371595995/README.mkd)
  '';
  preConfig = luaConfig (
    # lua
    ''
      vim.g["fsharp#lsp_auto_setup"] = 0
      vim.g["fsharp#lsp_recommended_colorscheme"] = 0
      vim.g["fsharp#lsp_codelens"] = 0
      -- Ionide's default ftplugin installs global mappings, even in other languages.
      vim.g["fsharp#fsi_keymap"] = "none"
    ''
  );
  config = luaConfig (
    # lua
    ''
      vim.lsp.config("ionide", {
        capabilities = require("cmp_nvim_lsp").default_capabilities(),
        root_dir = dofile("${../support/dotnet-root.lua}")(vim.lsp.config.ionide.root_dir),
        -- The upstream attach hook still uses the deprecated one-shot refresh.
        on_attach = function(_, buf)
          vim.lsp.codelens.enable(true, { bufnr = buf })
        end,
      })
      vim.lsp.enable("ionide")
      vim.api.nvim_create_autocmd("TermOpen", {
        pattern = "term://*dotnet fsi*",
        callback = function(event)
          vim.keymap.set("t", "<M-@>", [[<C-\><C-n><Cmd>call fsharp#toggleFsi()<CR>]],
            { buffer = event.buf, silent = true, desc = "Toggle F# Interactive" })
        end,
      })
    ''
  );
  extraPackages = [ pkgs.fsautocomplete ];
}
