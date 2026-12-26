-- Komado owns the split. Only Mimori renders or disposes its buffers.
local api = vim.api
local M = {}

function M.win()
  local komado = package.loaded.komado
  local right = komado and komado.get_state("right")
  local win = right and right.winid
  if win and api.nvim_win_is_valid(win) and api.nvim_win_get_tabpage(win) == api.nvim_get_current_tabpage()
    and api.nvim_win_get_buf(win) == right.bufnr then
    return win
  end
end

function M.open(buf)
  local komado = require("komado")
  if not M.win() then
    vim.t.mimori_before_open = { vim.o.columns, vim.o.lines, vim.fn.winlayout(), vim.fn.winrestcmd() }
  end
  return komado.open("right", { bufnr = buf, focus = true }).winid
end

function M.close()
  local win = M.win()
  if not win then return end
  local editor = api.nvim_get_current_win() == win and require("komado.state").provider_win()
  local saved = vim.t.mimori_before_open
  vim.t.mimori_before_open = nil
  require("komado").close("right")
  if editor and api.nvim_win_is_valid(editor) then api.nvim_set_current_win(editor) end
  -- Only replay sizes for the same editor splits and screen dimensions.
  if saved and saved[1] == vim.o.columns and saved[2] == vim.o.lines
    and vim.deep_equal(saved[3], vim.fn.winlayout()) and saved[4] ~= vim.fn.winrestcmd() then
    vim.cmd(saved[4])
  end
end

return M
