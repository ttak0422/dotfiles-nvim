{
  lib,
  sources,
  luaConfig,
  luaCheck,
  environment,
}:
let
  isNagi = environment == "nagi";
in
{
  plugin = sources.tiny-cmdline-nvim;
  doc = ''
    # tiny-cmdline.nvim

    ## 概要
    Neovim の native ui2 を使い、コマンドラインを中央のフロートに配置する。

    ## 主な機能
    - UIEnter での自動初期化。
    - ウィンドウの幅などを vim.g または setup から調整。

    ## 使い方
    ui2 を明示的に有効化したうえで利用する。`vim.g.tiny_cmdline` を読み込み前に設定するか、`require("tiny-cmdline").setup()` にオプションを渡す。

    ## 要件
    Neovim 0.12 以降と `require("vim._core.ui2").enable({})` による ui2 の有効化。README は `cmdheight=0` を推奨する。

    ## 出典
    - [上流 README（固定リビジョン）](https://github.com/rachartier/tiny-cmdline.nvim/blob/b6bb66ee46421b7965cbc961c9fae89310a87bd1/README.md)
  '';
  config = luaConfig (
    # lua
    ''
      local cmdline = require("tiny-cmdline")
      cmdline.setup({
        -- Keep search prompts centered as well as Ex commands.
        native_types = {},
      })
    '' + lib.optionalString isNagi ''
      -- setup() links the input to MsgArea, which may lack the native frame's background.
      local function match_float_background()
        local input = vim.api.nvim_get_hl(0, { name = "TinyCmdlineNormal", link = false })
        local float = vim.api.nvim_get_hl(0, { name = "NormalFloat", link = false })
        if input.bg ~= float.bg or input.ctermbg ~= float.ctermbg then
          input.bg, input.ctermbg = float.bg, float.ctermbg
          vim.api.nvim_set_hl(0, "TinyCmdlineNormal", input)
        end
      end
      match_float_background()
      vim.api.nvim_create_autocmd("ColorScheme", { callback = match_float_background })
    ''
  );
  tests.tiny-cmdline-colors = luaCheck {
    name = "tiny-cmdline-colors";
    script = ''
      local function color(name)
        return vim.api.nvim_get_hl(0, { name = name, link = false })
      end
      local function check()
        local input, message = color("TinyCmdlineNormal"), color("MsgArea")
        ${if isNagi then ''
          local float = color("NormalFloat")
          assert(input.fg == message.fg, "keep the command-line foreground")
          assert(input.bg == float.bg and input.ctermbg == float.ctermbg, "match the float background")
          assert(input.bg == color("TinyCmdlineBorder").bg, "match the native border")
          if vim.g.colors_name == "sorairo" then
            assert(message.bg == nil, "ordinary messages must keep their original background")
          end
        '' else ''
          assert(vim.deep_equal(input, message), "keep tiny-cmdline's default colors outside Nagi")
        ''}
      end
      check()
      vim.cmd.colorscheme("morimo2")
      check()
      vim.cmd.colorscheme("sorairo")
      check()
      vim.o.background = "light"
      check()
    '';
  };
}
