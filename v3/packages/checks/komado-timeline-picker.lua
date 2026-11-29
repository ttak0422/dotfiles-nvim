vim.o.columns, vim.o.lines = 120, 40
require("komado") -- load the configured picker
require("telescope")
local pick = require("dotfiles.komado_timeline_picker")
local state = require("telescope.actions.state")
local projects = {
  { project_id = "foo123", title = "foo" },
  { project_id = "foo", title = "A different title" },
}
local chosen
local function open()
  pick(projects, function(project) chosen = project.project_id end)
  assert(vim.bo.filetype == "TelescopePrompt")
  return state.get_current_picker(vim.api.nvim_get_current_buf())
end
local function press(key, mode)
  local mapping = vim.fn.maparg(key, mode or "i", false, true)
  assert(type(mapping.callback) == "function", "missing " .. key)
  mapping.callback()
end
local picker = open()
local buf = vim.api.nvim_get_current_buf()
picker:set_prompt("   ")
press("<C-o>")
assert(not chosen and vim.api.nvim_get_current_buf() == buf)
picker:set_prompt("unknown")
press("<C-o>")
assert(not chosen and vim.api.nvim_get_current_buf() == buf)
picker:set_prompt("  foo  ")
press("<C-o>", "n")
assert(chosen == "foo" and vim.api.nvim_get_current_buf() ~= buf)
chosen = nil
picker = open()
picker:set_prompt("foo123")
assert(vim.wait(2000, function()
  local entry = picker:get_selection()
  return entry and entry.value.project_id == "foo123"
end, 10))
press("<CR>")
assert(chosen == "foo123")
