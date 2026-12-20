-- Use real Divine commands, Goda and the managed list transport, with local
-- metadata only. No provider process or authenticated account is needed.
local api = vim.api
assert(not package.loaded.komado and not package.loaded.mimori)
assert(vim.fn.exists(":Mimori") == 2 and vim.fn.exists(":MimoriNew") == 2)
local dir = vim.fs.joinpath(vim.env.XDG_STATE_HOME, "mimori-v2", scope, provider)
vim.fn.mkdir(dir, "p", 448)
local row = { ID = "fixture", Title = "Inbox fixture", Status = "completed",
  Cwd = vim.env.HOME, Updated = os.time() * 1000, Native = "fixture-native", Transcript = "PRIVATE_SHOW_IN_CHAT" }
vim.fn.writefile({ vim.json.encode({ row }) }, dir .. "/threads.json")
local function contents(buf)
  return table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
end
local function check(test, label)
  if not vim.wait(5000, test) then
    error(label .. " in " .. dir .. "\n" .. contents(0) .. "\n" .. vim.fn.execute("messages"))
  end
end
vim.cmd("Mimori")
assert(not package.loaded.komado, "Standalone Mimori must not load Komado")
check(function()
  return vim.bo.filetype == "mimori-list" and contents(0):find(row.Title, 1, true)
end, "Missing standalone thread list")
assert(not contents(0):find(row.Transcript, 1, true))

vim.cmd("KomadoToggle")
local komado = require("komado")
local sidebar = komado.get_state()
local function find_row()
  for i, line in ipairs(api.nvim_buf_get_lines(sidebar.bufnr, 0, -1, false)) do
    if line:find(row.Title, 1, true) then return i end
  end
end
check(find_row, "Missing status in Komado")
assert(not contents(sidebar.bufnr):find(row.Transcript, 1, true))
api.nvim_set_current_win(sidebar.winid)
api.nvim_win_set_cursor(sidebar.winid, { find_row(), 0 })
api.nvim_feedkeys(vim.keycode("<CR>"), "mx", false)
check(function()
  return vim.bo.filetype == "mimori" and contents(0):find(row.Transcript, 1, true)
end, "Did not open thread in editor")
assert(api.nvim_get_current_win() ~= sidebar.winid and api.nvim_win_get_buf(sidebar.winid) == sidebar.bufnr)
assert(not contents(sidebar.bufnr):find(row.Transcript, 1, true))
komado.close()
assert(vim.bo.filetype == "mimori" and contents(0):find(row.Transcript, 1, true))
