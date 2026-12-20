-- Keep the installed plugin and the real Komado lifecycle, spy on the public
-- status API to test visibility, layout and stable thread routing deterministically.
local api = vim.api
local mimori = require("mimori")
local status = require("mimori.status")
local callback, selected, opened_in, width
local current = { title = "FixtureOne", ref = { id = "one", profile = "codex" } }
status.snapshot = function() return current end
status.subscribe = function(update)
  assert(not callback, "duplicate sidebar subscription")
  callback = update
  update(current)
  return function() callback = nil end
end
status.rows = function(snapshot, opts)
  width = opts.width
  return {
    { text = snapshot.title, hl = "Comment", ref = snapshot.ref },
  }
end
mimori.open = function(ref)
  selected, opened_in = ref, api.nvim_get_current_win()
  vim.cmd("belowright new")
end

assert(not package.loaded.komado)
local editor = api.nvim_get_current_win()
vim.cmd("KomadoToggle")
local komado = require("komado")
local function sidebar() return komado.get_state() end
local function find(label)
  for n, line in ipairs(api.nvim_buf_get_lines(sidebar().bufnr, 0, -1, false)) do
    if line:find(label, 1, true) then return n end
  end
end
assert(vim.wait(1000, function() return callback and find("FixtureOne") end))
assert(api.nvim_get_current_win() == editor)
api.nvim_win_set_width(sidebar().winid, 35)
api.nvim_exec_autocmds("WinResized", {})
assert(vim.wait(1000, function() return width == 33 end), "status width must track sidebar padding")
current = { title = "FixtureTwo", ref = { id = "two", profile = "bedrock" } }
callback(current)
assert(vim.wait(1000, function() return find("FixtureTwo") and not find("FixtureOne") end))
local function activate(label)
  api.nvim_set_current_win(sidebar().winid)
  api.nvim_win_set_cursor(sidebar().winid, { find(label), 0 })
  api.nvim_feedkeys(vim.keycode("<CR>"), "mx", false)
  assert(opened_in == editor, "Mimori should open in the prior editing window")
  assert(api.nvim_get_current_win() ~= sidebar().winid and api.nvim_win_get_buf(sidebar().winid) == sidebar().bufnr)
  vim.cmd("close")
end
activate("FixtureTwo")
assert(vim.deep_equal(selected, current.ref), "use the selected row's full reference")
activate("Mimori")
assert(selected == nil, "header opens the thread list")
vim.cmd("tabnew")
assert(vim.wait(1000, function() return callback ~= nil and find("FixtureTwo") end))
editor = api.nvim_get_current_win()
activate("FixtureTwo")
vim.cmd("tabclose")
komado.close()
assert(vim.wait(1000, function() return callback == nil end))
komado.open()
assert(vim.wait(1000, function() return callback ~= nil end))
api.nvim_win_close(sidebar().winid, true)
assert(vim.wait(1000, function() return callback == nil end), "native close must release the subscription")
