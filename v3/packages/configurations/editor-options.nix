{
  pkgs,
  lib,
  sources,
  definitions,
  luaConfig,
  inputs',
}:
with sources;
{
  preConfig = luaConfig (
    # lua
    ''
      vim.o.expandtab = true
      vim.o.tabstop = 2
      vim.o.shiftwidth = 2
      vim.o.showmatch = true
      -- Keep the terminal highlight and blink settings when changing its shape.
      vim.o.guicursor = vim.o.guicursor:gsub("t:block", "t:ver25")
      vim.o.ph = 20
      vim.o.virtualedit = "block"
      vim.opt.fillchars:append({
        eob = " ",
        fold = " ",
        foldopen = "▾",
        foldsep = " ",
        foldclose = "▸",
        foldinner = " ",
        -- Keep split boundaries and their intersections blank, including
        -- the statusline cells used between horizontally split windows.
        stl = " ",
        stlnc = " ",
        vert = " ",
        horiz = " ",
        vertleft = " ",
        vertright = " ",
        horizup = " ",
        horizdown = " ",
        verthoriz = " ",
      })
      vim.opt.nrformats:append("unsigned")
    ''
  );
}
