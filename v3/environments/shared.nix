{
  pkgs,
  inputs',
  environment,
  profile ? environment,
  slackbufAuthMode ? "session",
}:
let
  luaCheck = import ../packages/plugin-check.nix;
  packages = import ../packages { inherit pkgs inputs' environment profile; };
in
with packages;
{
  startupConfig = ''
    -- The SlackBuf backend reads this policy from its process environment.
    vim.env.SLACKBUF_AUTH_MODE = "${slackbufAuthMode}"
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
            else if environment == "nagi" then "vim.g.nagi = true"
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
              local size, previews = 10, 0
              _G.nagi = {
                markdown = {
                  zoom = function()
                    previews = previews + 1
                    return true
                  end,
                },
                get_font_size = function() return size end,
                set_font_size = function(_, value) size = value end,
              }
              local function press(key)
                vim.fn.maparg(key, "n", false, true).callback()
              end
              press("<C-=>")
              press("<C-+>")
              press("<C-->")
              assert(previews == 3 and size == 10)
              nagi.markdown.zoom = function() return false end
              press("<C-=>")
              assert(size == 11)
              press("<C-->")
              assert(size == 10)
              nagi.markdown = nil
              press("<C-+>")
              assert(size == 11)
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
        ];
        preConfig = configurations.editorPreConfig;
        config = pkgs.lib.concatStringsSep "\n" [
          configurations.editorConfig
          core.definition.config
        ];
      }
    )
  ];
}
