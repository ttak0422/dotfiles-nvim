{
  inputs',
  lib,
  definitions,
  profile,
  luaCheck,
}:
let
  packages = inputs'.v3-mimori.packages;
  hasToggle = packages.neovim.hasToggle or false;
  hasPanel = packages.neovim.hasPanel or false;
  toggleKey = "<C-Space>";
  business = builtins.elem profile [ "biz" "neovide-biz" ];
  scope = if business then "business" else "personal";
in
{
  plugin = packages.neovim;
  lazy = true;
  onCommands = [
    "Mimori"
    "MimoriNew"
    "MimoriSend"
    "MimoriProfile"
    "MimoriRefresh"
    "MimoriAll"
    "MimoriStop"
    "MimoriStatus"
  ] ++ lib.optional hasToggle "MimoriToggle";
  onKeys = lib.optionals hasToggle [
    toggleKey
    { lhs = toggleKey; mode = "i"; }
  ];
  onModules = [ "mimori" ];
  dependPlugins = [ definitions.goda-vim ];
  config = ''
    -- NVIM_APPNAME varies by frontend. A single account scope shares one daemon root.
    local root = vim.env.MIMORI_STATE_DIR
    if not root or root == "" then
      root = vim.fs.joinpath(vim.fs.dirname(vim.fn.stdpath("state")), "mimori-v2", "${scope}")
    end
    require("mimori").setup({
      binary = "${packages.default}/bin/mimori-goda",
      state_dir = root,
      history = (vim.g.mimori or {}).history == true,
      ${if hasPanel then ''panel = dofile("${../support/mimori/panel.lua}"),'' else ''split = "right",''}
    })
  '' + lib.optionalString hasToggle ''
    vim.keymap.set({ "n", "i" }, "${toggleKey}", "<Cmd>MimoriToggle<CR>", {
      silent = true, desc = "Toggle the Mimori session",
    })
    vim.api.nvim_create_autocmd("TermOpen", {
      callback = function(event)
        if vim.b[event.buf].mimori_terminal then
          vim.keymap.set("t", "${toggleKey}", [[<C-\><C-n><Cmd>MimoriToggle<CR>]], {
            buffer = event.buf, silent = true, desc = "Hide the Mimori terminal",
          })
        end
      end,
    })
  '';
  doc = ''
    # Mimori

    `:Mimori` でスレッド一覧、`:MimoriNew` で新規入力を開く。
    ${lib.optionalString hasPanel "`Ctrl-Space` / `:MimoriToggle` で右のセッションを開閉する。会話・返信・差分を同じ枠で切り替える。"}
    初回は利用可能なハーネスを選ぶ。次回からはこの環境で前回選んだものを使う。
    `:MimoriProfile` で新規スレッドのハーネスを選び直せる。
    `:KomadoMimori` で左の `Agent Status` に移動し、Enter で右に会話を開く。
    ${lib.optionalString hasPanel "右の見出しには会話名とモデルを表示する。初回送信前に `/name 会話名`、返信時に `/rename 新しい会話名` で名前を指定できる。"}
    送信・承認・中断は mimori の画面で行う。
  '';
  tests.mimori-client = luaCheck {
    name = "mimori-client";
    script = ''
      local scope = "${scope}"
      local has_toggle = ${lib.boolToString hasToggle}
      local has_panel = ${lib.boolToString hasPanel}
    '' + builtins.readFile ../checks/mimori-client.lua;
  };
}
