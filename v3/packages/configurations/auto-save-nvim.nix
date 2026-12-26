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
    # auto-save.nvim

    ## 概要
    編集内容をイベントに応じて自動保存するプラグイン。

    ## 主な機能
    - 保存条件・発火イベント・通知を設定可能。
    - 保存のデバウンスと実行前後のコールバック。

    ## 使い方
    Markdown と Norg は `InsertLeave` と `TextChanged` で自動保存する。
    `:ASToggle` で自動保存を切り替える。

    Track のノートは、編集中の外部更新を保存時に行単位で統合する。
    同じ箇所の変更が重なったときは、確認ダイアログを出さずにそのノートの保存を保留する。
    `:TrackDiff` でディスク上の内容と比較できる。外部の変更を取り込むには、編集中の側で該当箇所にカーソルを置いて `do` を押す。
    編集で競合が解消すると自動保存が再開する。

    ## 要件
    Neovim 0.5.0 以上。

    ## 出典
    [固定リビジョンの README](https://github.com/pocco81/auto-save.nvim/blob/979b6c82f60cfa80f4cf437d77446d0ded0addf0/README.md)
  '';
  plugin = sources.auto-save-nvim.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ../support/auto-save-quiet.patch ];
  });
  config = luaConfig (
    # lua
    ''
      local targets = { md = true, markdown = true, norg = true, neorg = true }
      require("auto-save").setup({
        trigger_events = { "InsertLeave", "TextChanged" },
        debounce_delay = 500,
        execution_message = { message = false, dim = 0 },
        write_buffer = dofile("${../support/track-autosave.lua}"),
        condition = function(buf)
          return vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].modifiable
            and targets[vim.bo[buf].filetype] == true
        end,
      })
    ''
  );
  tests.auto-save-track = luaCheck {
    name = "auto-save-track";
    ui = true;
    script = builtins.readFile ../checks/auto-save-track.lua;
  };
}
