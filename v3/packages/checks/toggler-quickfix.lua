local api, fn = vim.api, vim.fn
local function toggle()
  require("toggler").toggle("qf")
end
local function quickfix()
  return fn.getqflist({ winid = 0 }).winid
end

local item = { bufnr = api.nvim_get_current_buf(), lnum = 1, text = "fixture" }
fn.setqflist({ item })
toggle()
local original = quickfix()
assert(original ~= 0)
vim.cmd.tabnew()
local owner = api.nvim_get_current_win()
assert(quickfix() == 0)
toggle()
assert(quickfix() ~= 0 and api.nvim_get_current_win() == owner, "another tab's quickfix blocked the toggle")
toggle()
assert(quickfix() == 0 and api.nvim_win_is_valid(original))
vim.cmd.tabclose()
assert(quickfix() == original)
vim.cmd.cclose()

owner = api.nvim_get_current_win()
fn.setloclist(0, { item })
vim.cmd.lopen()
local location = api.nvim_get_current_win()
api.nvim_set_current_win(owner)
toggle()
assert(quickfix() ~= 0 and api.nvim_get_current_win() == owner, "the location list blocked the toggle")
toggle()
assert(quickfix() == 0 and fn.getloclist(0, { winid = 0 }).winid == location)
assert(vim.v.errmsg == "", vim.v.errmsg)
