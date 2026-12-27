{
  pkgs,
  inputs',
  environment,
  profile ? environment,
  slackbufAuthMode ? "session",
  afterCoreConfig ? "",
}:
let
  dotnetSdk = pkgs.dotnetCorePackages.sdk_11_0;
  luaCheck = import ../packages/plugin-check.nix;
  packages = import ../packages { inherit pkgs inputs' environment profile; };
in
with packages;
{
  startupConfig = ''
    -- The SlackBuf backend reads this policy from its process environment.
    vim.env.SLACKBUF_AUTH_MODE = "${slackbufAuthMode}"
    vim.env.DOTNET_ROOT = "${dotnetSdk}/share/dotnet"
    vim.o.termguicolors = true
    -- Fyler clears netrw's group even when netrw is disabled before startup.
    vim.api.nvim_create_augroup("FileExplorer", { clear = false })
    vim.g.python3_host_prog = "${pkgs.python3.withPackages (ps: [ ps.pynvim ])}/bin/python3"
    ${core.startupConfig}
    vim.api.nvim_create_autocmd("VimEnter", {
      once = true,
      desc = "Show the vNext message on empty startup",
      callback = function()
        local win = vim.api.nvim_get_current_win()
        local buf = vim.api.nvim_get_current_buf()
        if vim.fn.argc(-1) > 0 or #vim.api.nvim_list_uis() == 0
          or #vim.api.nvim_list_wins() ~= 1 or #vim.fn.getbufinfo({ buflisted = 1 }) ~= 1
          or vim.api.nvim_buf_get_name(buf) ~= "" or vim.bo[buf].buftype ~= "" or vim.bo[buf].modified
          or vim.api.nvim_buf_line_count(buf) ~= 1 or vim.api.nvim_get_current_line() ~= "" then
          return
        end

        vim.opt.shortmess:append("I")
        local group = vim.api.nvim_create_augroup("DotfilesStartupMessage", { clear = true })
        local function refresh_hud()
          local hud = package.loaded.hud
          if hud then
            hud.refresh()
          end
        end
        local banner = require("snacks").win({
          relative = "win",
          win = win,
          text = "vNext",
          width = 5,
          height = 1,
          border = "none",
          backdrop = false,
          focusable = false,
          wo = { wrap = false, winhighlight = "NormalFloat:Normal" },
          on_close = function()
            vim.api.nvim_del_augroup_by_id(group)
            if vim.api.nvim_win_is_valid(win) then
              vim.w[win].dotfiles_startup_banner = nil
            end
            refresh_hud()
          end,
        })
        vim.w[win].dotfiles_startup_banner = true
        refresh_hud()
        -- :edit can reload the same buffer and clear its buffer-local autocmds.
        vim.api.nvim_create_autocmd({ "BufLeave", "BufReadPost", "BufNewFile", "WinLeave", "InsertEnter", "TextChanged" }, {
          group = group,
          callback = function(event)
            if event.buf == buf then
              banner:close()
            end
          end,
        })
      end,
    })
  '';
  extraPackages = with pkgs; [
    jq
    git
    dotnetSdk
  ]
  ++ configurations.extraPackages;
  plugins = configurations.plugins ++ [
    (
      core.definition
      // {
        test = luaCheck {
          name = "environment-${profile}";
          preInit =
            if environment == "neovide" then "vim.g.neovide = true"
            else if environment == "nagi" then ''
              vim.g.nagi = true
              vim.api.nvim_create_user_command("NagiMarkdownOverlay", function() end, { nargs = "?" })
            ''
            else "";
          script = ''
            local gui = vim.g.neovide == true or vim.g.nagi == true
            assert(vim.env.NVIM_APPNAME == "nvim-v3-${profile}")
            assert(vim.env.SLACKBUF_AUTH_MODE == "${slackbufAuthMode}")
            assert(vim.o.guicursor:find("t:ver25", 1, true), vim.o.guicursor)
            local image = vim.api.nvim_get_runtime_file("lua/image/init.lua", true)
            assert((#image == 0) == gui, "unexpected terminal image plugin selection")
            local bg = vim.api.nvim_get_runtime_file("plugin/bg.lua", true)
            assert((#bg == 0) == gui, "unexpected terminal color plugin selection")
            assert((vim.fn.exists(":ToggleNeovideBlur") == 2) == (vim.g.neovide == true))
            if gui then
              assert(vim.o.guifont == "PlemolJP Console NF:h15")
            end
            if vim.g.nagi then
              for _, mode in ipairs({ "n", "x", "s", "i", "c", "t" }) do
                assert(vim.fn.maparg("<D-v>", mode) ~= "", mode)
              end
              local size, width = 10, 200
              _G.nagi = {
                markdown = {
                  zoom = function() error("resize keys must not open the overlay") end,
                  get_media_size = function(win)
                    assert(win == 0)
                    return width
                  end,
                  set_media_size = function(win, value)
                    assert(win == 0 and width)
                    width = value
                  end,
                },
                get_font_size = function() return size end,
                set_font_size = function(_, value) size = value end,
              }
              local function press(key)
                return vim.fn.maparg(key, "n", false, true).callback()
              end
              local function check_motion(down, up)
                assert(press("j") == down and press("gj") == down)
                assert(press("k") == up and press("gk") == up)
              end
              nagi.markdown.scroll_key = function() error("non-Markdown motion called Nagi") end
              check_motion("gj", "gk")
              vim.bo.filetype = "markdown"
              nagi.markdown.scroll_key = nil
              check_motion("gj", "gk")
              -- A table or the first text line below a tall preview has no media at the cursor.
              nagi.markdown.media_at_cursor = function() return nil end
              nagi.markdown.scroll_key = function(direction)
                if direction == "down" then return "3<C-e>" end
                if direction == "up" then return "3<C-y>" end
              end
              check_motion("3<C-e>", "3<C-y>")
              nagi.markdown.scroll_key = function() return nil end
              check_motion("gj", "gk")
              local over_preview = false
              nagi.markdown.open_overlay = function(target)
                assert(target == "mouse")
                return over_preview
              end
              assert(press("<2-LeftMouse>") == "<Plug>(matchup-double-click)")
              over_preview = true
              assert(press("<2-LeftMouse>") == "")
              for _, key in ipairs({ "<C-=>", "<C-+>" }) do
                width = 200
                press(key)
                assert(math.abs(width - 220) < 1e-6 and size == 10)
                press("<C-->")
                assert(math.abs(width - 200) < 1e-6 and size == 10)
                width = nil
                press(key)
                assert(size == 11)
                press("<C-->")
                assert(size == 10)
              end
              -- Older builds expose only the overlay or no Markdown API at all.
              nagi.markdown.get_media_size, nagi.markdown.set_media_size = nil, nil
              press("<C-+>")
              assert(size == 11)
              press("<C-->")
              assert(size == 10)
              nagi.markdown = nil
              check_motion("gj", "gk")
              press("<C-+>")
              assert(size == 11)
            else
              assert(vim.fn.maparg("j", "n") == "gj" and vim.fn.maparg("k", "n") == "gk")
            end
            if vim.g.neovide then
              assert(vim.g.neovide_padding_top == 10)
              assert(vim.fn.maparg("<D-v>", "i") ~= "")
            else
              assert(vim.g.neovide_padding_top == nil)
            end
          '';
        };
        dependPlugins = with configurations.definitions; [
          snacks-nvim
          sorairo
          nvim-config-local
        ] ++ pkgs.lib.optional (environment == "nagi") vim-matchup;
        preConfig = configurations.editorPreConfig;
        config = pkgs.lib.concatStringsSep "\n" ([
          configurations.editorConfig
          core.definition.config
        ] ++ pkgs.lib.optional (afterCoreConfig != "") afterCoreConfig);
      }
    )
  ];
}
