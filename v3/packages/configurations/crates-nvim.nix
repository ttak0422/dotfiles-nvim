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
    # crates.nvim

    ## 概要
    crates.io の依存関係管理を支援する Neovim 用プラグイン。

    ## 主な機能
    - Rust の crates.io 依存関係を扱う。

    ## 使い方
    `Cargo.toml` を開くと組み込みの言語サーバーが起動する。依存関係の詳細を hover で確認し、コードアクションから更新する。`:Crates` からも操作できる。

    ## 要件
    README に最低バージョンや追加の依存要件の記載はない。

    ## 出典
    [固定バージョンの README](https://github.com/saecki/crates.nvim/blob/c5c50753e2b067b0a78eb96e6b3abccd960f7b8d/README.md)
  '';

  plugin = sources.crates-nvim;
  lazy = true;
  onCommands = [ "Crates" ];
  onFiletypes = [ "toml" ];
  onModules = [ "crates" ];
  config = luaConfig (
    # lua
    ''
      require("crates").setup({
        lsp = {
          enabled = true,
          actions = true,
          hover = true,
          completion = false,
        },
      })
    ''
  );
  tests.crates-lsp = luaCheck {
    name = "crates-lsp";
    script = builtins.readFile ../checks/crates-lsp.lua;
  };
}
