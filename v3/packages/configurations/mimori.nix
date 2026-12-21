{
  inputs',
  definitions,
  profile,
  luaCheck,
}:
let
  packages = inputs'.v3-mimori.packages;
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
    })
  '';
  doc = ''
    # Mimori

    `:Mimori` でスレッド一覧、`:MimoriNew` で新規入力を開く。
    初回は利用可能なハーネスを選ぶ。次回からはこの環境で前回選んだものを使う。
    `:MimoriProfile` で新規スレッドのハーネスを選び直せる。
    Komado の状態行で Enter を押すと、編集領域に対応する会話を開く。
    送信・承認・中断は mimori の画面で行う。
  '';
  tests.mimori-client = luaCheck {
    name = "mimori-client";
    script = ''
      local scope = "${scope}"
    '' + builtins.readFile ../checks/mimori-client.lua;
  };
}
