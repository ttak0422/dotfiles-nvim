{
  pkgs,
  lib,
  sources,
  definitions,
  luaConfig,
  inputs',
}:
let
  # LLDB 23.1.7 cannot find codesign in the Darwin sandbox. Keep the same
  # CodeLLDB release from 26.11 in the Lua package's test inputs only.
  rustaceanvim =
    if pkgs.stdenv.hostPlatform.isDarwin then
      pkgs.neovimUtils.buildNeovimPlugin {
        checkInputs = [ pkgs.vimPlugins.neotest ];
        luaAttr = pkgs.neovim-unwrapped.lua.pkgs.rustaceanvim.overrideAttrs (old: {
          nativeCheckInputs = map (
            dep:
            if lib.getName dep == "vscode-lldb-adapter" then
              inputs'.nixpkgs-stable.legacyPackages.vscode-extensions.vadimcn.vscode-lldb.adapter
            else
              dep
          ) old.nativeCheckInputs;
        });
      }
    else
      pkgs.vimPlugins.rustaceanvim;
in
{
  doc = ''
    # rustaceanvim

    ## 概要
    rust-analyzer 固有機能を Neovim から利用する Rust 開発支援。

    ## 主な機能
    - Rust 用 LSP を自動設定し、コードアクションやホバー操作を拡張する。
    - 実行対象の選択や、任意のデバッグ連携を提供する。

    ## 使い方
    Rust ファイルを開くと初期化され、`setup()` は不要。`:RustLsp codeAction`、`:RustLsp hover actions`、`:RustLsp runnables` を使う。rust-analyzer の LSP を別途重複設定しない。

    ## 要件
    Neovim 0.12 以上と rust-analyzer。Cargo プロジェクトには cargo、デバッグにはアダプターと nvim-dap、クレートグラフには Graphviz の dot が必要。

    ## 出典
    [固定バージョンの README](https://github.com/mrcjkb/rustaceanvim/blob/v9.2.4/README.md)
  '';

  plugin = rustaceanvim.overrideAttrs {
    runtimeDeps = [ pkgs.rust-analyzer-unwrapped ];
  };
  config = luaConfig (
    # lua
    ''
      vim.g.rustaceanvim = {
        server = {
          default_settings = {
            ["rust-analyzer"] = {
              files = {
                excludeDirs = { ".direnv", ".git", ".venv", "bin", "node_modules", "target" },
              },
            },
          },
        },
      }
    ''
  );
}
