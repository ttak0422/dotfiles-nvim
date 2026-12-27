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
    # track

    ## 概要
    Go 製 CLI / LSP エンジン、SQLite 索引、Neovim フロントエンドを組み合わせた journal / Zettelkasten ノートツール。

    ## 主な機能
    - ノートの解析・索引・リンク解決を共通エンジンで処理。
    - CLI、LSP ナビゲーション、ローカル Web workspace を提供。

    ## 使い方
    `:Track open` でノートを開き、`:Track follow` でカーソル下のリンク先へ移動する。
    `<Leader>tf` はページの本文、`<Leader>tF` はページのタイトルを検索する。記録は `:Track search_title --kind record`、日誌は `:Track search_body --kind journal` のように種類を指定する。
    `:Track web` で保存済みのノートをローカルの読み取り専用ビューアーで開く。Nagi では `:Track webSplit` で分割表示できる。停止は `:Track webStop`。
    `:Track backup` は本文と `.track/` のメタデータをまとめて保存する。保存先は vault の外を指定する。
    起動時の vault は `track vault current` に従う。`TRACK_VAULT`、設定の `default_vault`、`vault_dir`、`~/track` の順に選ぶ。

    ## 要件
    README の Nix 対応環境は x86_64 / aarch64 Linux と Apple silicon macOS。Nix 版プラグインは対応する track / track-lsp のパスを組み込む。最低 Neovim バージョンは未記載。

    ## 出典
    [固定リビジョンの README](https://github.com/ttak0422/track/blob/1b1ebcf92a28b1652322a44c7cdc17f662fe5626/README.md)
  '';
  lazy = true;
  onCommands = [ "Track" ];
  onFiletypes = [ "markdown" ];
  onModules = [ "track" ];
  plugin = sources.track;
  dependPlugins = [
    definitions.plenary-nvim
  ];
  extraPackages = with pkgs; [ track-cli ];
  config = luaConfig (
    # lua
    ''
      -- setup exports TRACK_VAULT. Keep the CLI selection when the first
      -- Markdown buffer loads, including a registered default_vault.
      local current, err = require("track.vault").current()
      if not current or not current.path then
        vim.notify(err or "Track could not resolve its vault", vim.log.levels.WARN)
        return
      end
      require("track").setup({
        vault_dir = current.path,
        -- The v3 Markdown query already keeps fences visible. Track's
        -- global replacement would restore host highlights for every note.
        reveal_code_fences = false,
      })
      dofile("${../support/telescope/open-from-prompt.lua}").setup_track()
    ''
  );
  tests.track-vault = luaCheck {
    name = "track-vault";
    script = builtins.readFile ../checks/track-vault.lua;
  };
}
