{ pkgs, inputs' }:
let
  shared = import ./shared.nix {
    inherit pkgs inputs';
    environment = "nagi";
    afterCoreConfig = ''
      if vim.g.nagi then
        for key, direction in pairs({ j = "down", k = "up" }) do
          local motion = "g" .. key
          local function move()
            if vim.bo.filetype ~= "markdown" or vim.v.count > 0 then
              return motion
            end
            -- The line after a diagram and wrapped table cells need this too.
            local md = nagi and nagi.markdown
            return md and md.scroll_key and md.scroll_key(direction) or motion
          end
          if vim.fn.maparg(key, "n") == motion then
            vim.keymap.set("n", key, move, { expr = true, silent = true })
          end
          if vim.fn.mapcheck(motion, "n") == "" then
            vim.keymap.set("n", motion, move, { expr = true, silent = true })
          end
        end

        -- Older versions handle double clicks in the GUI and only accept the cursor as a target.
        local overlay = vim.api.nvim_get_commands({ builtin = false }).NagiMarkdownOverlay
        local click = vim.fn.mapcheck("<2-LeftMouse>", "n")
        if overlay and overlay.nargs == "?" and (click == "" or click == "<Plug>(matchup-double-click)") then
          local fallback = click == "" and "<2-LeftMouse>" or click
          vim.keymap.set("n", "<2-LeftMouse>", function()
            return nagi.markdown.open_overlay("mouse") and "" or fallback
          end, { expr = true, silent = true })
        end
      end
    '';
  };
in
shared // {
  startupConfig = shared.startupConfig + ''
    if vim.g.nagi then
      vim.o.guifont = "PlemolJP Console NF:h15"

      -- Register before the initial colorscheme and core's StatusLineNC relink.
      -- Some themes inherit the border foreground from StatusLineNC.
      vim.api.nvim_create_autocmd("ColorScheme", {
        desc = "Match Nagi's native border background to the float",
        callback = function()
          local float = vim.api.nvim_get_hl(0, { name = "NormalFloat", link = false })
          local border = vim.api.nvim_get_hl(0, { name = "FloatBorder", link = false })
          if border.bg ~= float.bg or border.ctermbg ~= float.ctermbg then
            border.bg, border.ctermbg = float.bg, float.ctermbg
            vim.api.nvim_set_hl(0, "FloatBorder", border)
          end
        end,
      })

      vim.keymap.set({ "n", "x", "s", "i", "c", "t" }, "<D-v>", function()
        local text = vim.fn.getreg("+")
        if text ~= "" then
          vim.api.nvim_paste(text, true, -1)
        end
      end, { desc = "Paste from the system clipboard" })

      local function zoom(factor)
        return function()
          local md = nagi.markdown
          if md and md.get_media_size and md.set_media_size then
            local width = md.get_media_size(0)
            if width then
              md.set_media_size(0, width * factor)
              return
            end
          end
          local size = nagi.get_font_size(0) * factor
          nagi.set_font_size(0, math.max(1, math.min(128, size)))
        end
      end
      local factor = 1.1
      vim.keymap.set("n", "<C-=>", zoom(factor))
      vim.keymap.set("n", "<C-+>", zoom(factor))
      vim.keymap.set("n", "<C-->", zoom(1 / factor))
    end
  '';
}
