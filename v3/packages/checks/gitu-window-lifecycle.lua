local api = vim.api
local root = vim.fn.tempname()
vim.fn.mkdir(root, "p")
assert(vim.system({ "git", "init", "-q", root }):wait().code == 0)
vim.cmd.cd(root)

-- Use a real terminal and job exit, but replace the daemon/child in the profile
-- check so it is independent of sockets and Gitu's own key configuration.
local pterm = require("pterm")
local connected, job, terminal
pterm.list = function() return {} end
pterm.is_connected = function() return connected end
pterm.open = function(name)
  terminal = api.nvim_create_buf(true, false)
  api.nvim_set_current_buf(terminal)
  for option, value in pairs({ number = false, relativenumber = false, signcolumn = "no", wrap = false }) do
    api.nvim_set_option_value(option, value, { win = api.nvim_get_current_win() })
  end
  job = vim.fn.jobstart({ "sh", "-c", "read -r line" }, {
    term = true,
    on_exit = vim.schedule_wrap(function()
      connected = false
      vim.schedule(function()
        if api.nvim_buf_is_valid(terminal) then api.nvim_buf_delete(terminal, { force = true }) end
      end)
    end),
  })
  assert(job > 0)
  api.nvim_buf_set_name(terminal, "pterm://" .. name)
  connected = true
end

local function count() return #api.nvim_tabpage_list_wins(0) end
local function quit_gitu()
  vim.cmd.stopinsert()
  local closed_buf = terminal
  api.nvim_chan_send(job, "quit\n")
  assert(vim.wait(5000, function() return not api.nvim_buf_is_valid(closed_buf) end))
end
local function normal_buf(count_lines)
  local buf = api.nvim_create_buf(true, false)
  api.nvim_buf_set_lines(buf, 0, -1, false,
    vim.tbl_map(function(n) return ("line %d"):format(n) end, vim.fn.range(count_lines)))
  return buf
end

-- With one editing window, open and close only the temporary split.
local first_win = api.nvim_get_current_win()
local first_buf = normal_buf(100)
api.nvim_win_set_buf(first_win, first_buf)
vim.cmd.Gitu()
assert(count() == 2 and api.nvim_get_current_win() ~= first_win)
quit_gitu()
assert(count() == 1 and api.nvim_get_current_win() == first_win and api.nvim_get_current_buf() == first_buf)

-- With two windows, preserve their identities, the original buffer, and its
-- view and window options, even if a different window is focused at exit.
vim.cmd.vsplit()
local reused = api.nvim_get_current_win()
local original = normal_buf(100)
api.nvim_win_set_buf(reused, original)
api.nvim_win_set_cursor(reused, { 43, 3 })
vim.fn.winrestview({ topline = 31 })
local view = vim.fn.winsaveview()
vim.wo[reused].number = true
vim.wo[reused].relativenumber = true
vim.wo[reused].signcolumn = "yes"
vim.wo[reused].wrap = true
vim.cmd.Gitu()
assert(count() == 2 and api.nvim_win_get_buf(reused) == terminal)
vim.cmd.stopinsert()
api.nvim_set_current_win(first_win)
quit_gitu()
assert(count() == 2 and api.nvim_get_current_win() == first_win)
assert(api.nvim_win_get_buf(first_win) == first_buf and api.nvim_win_get_buf(reused) == original)
assert(vim.wo[reused].number and vim.wo[reused].relativenumber and vim.wo[reused].wrap)
assert(vim.wo[reused].signcolumn == "yes")
local restored = api.nvim_win_call(reused, vim.fn.winsaveview)
assert(restored.lnum == view.lnum and restored.col == view.col and restored.topline == view.topline)

-- Reopen a hidden Gitu terminal in a different split. Its old window has been
-- repurposed, and only the newly reused window should be restored at exit.
api.nvim_set_current_win(reused)
vim.cmd.Gitu()
vim.cmd.stopinsert()
local other = normal_buf(10)
api.nvim_win_set_buf(reused, other)
api.nvim_set_current_win(first_win)
vim.cmd.Gitu()
assert(api.nvim_win_get_buf(first_win) == terminal)
quit_gitu()
assert(count() == 2)
assert(api.nvim_win_get_buf(reused) == other and api.nvim_win_get_buf(first_win) == first_buf)
