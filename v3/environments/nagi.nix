{ pkgs, inputs' }:
let
  shared = import ./shared.nix {
    inherit pkgs inputs';
    environment = "nagi";
  };
in
shared // {
  startupConfig = shared.startupConfig + ''
    if vim.g.nagi then
      vim.o.guifont = "PlemolJP Console NF:h15"
      vim.keymap.set({ "n", "x", "s", "i", "c", "t" }, "<D-v>", function()
        local text = vim.fn.getreg("+")
        if text ~= "" then
          vim.api.nvim_paste(text, true, -1)
        end
      end, { desc = "Paste from the system clipboard" })

      local function scale_font(factor)
        local size = nagi.get_font_size(0) * factor
        nagi.set_font_size(0, math.max(1, math.min(128, size)))
      end
      local function zoom_in()
        if nagi.markdown and nagi.markdown.zoom and nagi.markdown.zoom() then return end
        scale_font(1.1)
      end
      vim.keymap.set("n", "<C-=>", zoom_in)
      vim.keymap.set("n", "<C-+>", zoom_in)
      vim.keymap.set("n", "<C-->", function() scale_font(1 / 1.1) end)
    end
  '';
}
