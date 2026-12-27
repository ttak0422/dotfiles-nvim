vim.o.columns, vim.o.lines = 120, 40

-- Keep the actual Track commands and asynchronous Telescope finder, but isolate
-- the vault and note writes. Worktab uses real Neovim tabs.
require("track")
local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
local file = tmp .. "/existing.md"
vim.fn.writefile({ "fixture" }, file)
local cli = tmp .. "/track"
local payload = vim.json.encode({ cached = true, results = { { title = "foo123", path = file, note_id = 1 } } })
vim.fn.writefile({
  "#!/bin/sh",
  [[case "$1 $2" in]],
  [[  "search --refresh-only") echo '{"refreshed":true}' ;;]],
  [[  "search --cached") printf '%s\n' ]] .. vim.fn.shellescape(payload) .. " ;;",
  [[  *) exit 1 ;;]],
  "esac",
}, cli)
vim.fn.setfperm(cli, "rwx------")
require("track.client").bin = function() return cli end
package.loaded["track.vault"] = { current_name = function() return "" end }
local created, opened = {}, {}
package.loaded["track.create"] = { open_page = function(title) created[#created + 1] = title end }
require("track.editor_view").open = function(path) opened[#opened + 1] = path; return true end

local function picker()
  local buf = vim.api.nvim_get_current_buf()
  assert(vim.bo[buf].filetype == "TelescopePrompt")
  return buf, require("telescope.actions.state").get_current_picker(buf)
end
local function press(key, mode)
  local callback = vim.fn.maparg(key, mode or "i", false, true).callback
  assert(type(callback) == "function", "missing mapping: " .. key)
  callback()
end
local function selected(value, track_picker)
  assert(vim.wait(5000, function()
    local entry = require("telescope.actions.state").get_selected_entry()
    return entry and value(entry.value)
      and (not track_picker or (track_picker.finder:can_select("foo") and track_picker.finder:owns(entry)))
  end, 10), "fixture result was not selected")
end

assert(not package.loaded.telescope, "Track setup loaded Telescope before its first search")
vim.cmd("Track search_title foo")
local _, title = picker()
assert(title.finder.kind == "page")
selected(function(value) return value.path == file end, title)
title:set_prompt("  exact title  ")
press("<C-o>", "n")
assert(vim.deep_equal(created, { "exact title" }) and #opened == 0)

vim.cmd("Track search_body foo")
local buf, body = picker()
selected(function(value) return value.path == file end, body)
body:set_prompt("   ")
press("<C-o>")
assert(vim.api.nvim_buf_is_valid(buf) and #created == 1)
body:set_prompt("exact body")
press("<C-o>")
assert(vim.deep_equal(created, { "exact title", "exact body" }))

vim.cmd("Telescope track search_body kind=page default_text=foo")
local _, extension_body = picker()
extension_body:set_prompt("from extension")
press("<C-o>")
assert(vim.deep_equal(created, { "exact title", "exact body", "from extension" }))

for kind, command in pairs({
  record = "Track search_title --kind record foo",
  journal = "Telescope track search_body kind=journal default_text=foo",
}) do
  vim.cmd(command)
  local prompt, search = picker()
  assert(search.finder.kind == kind)
  for _, mode in ipairs({ "i", "n" }) do
    assert(vim.fn.maparg("<C-o>", mode, false, true).buffer ~= 1,
      "page creation must not be mapped in " .. kind .. " searches")
  end
  require("telescope.actions").close(prompt)
end

vim.cmd("Telescope track search_title default_text=foo")
local _, extension_search = picker()
selected(function(value) return value.path == file end, extension_search)
press("<CR>")
assert(vim.deep_equal(opened, { file }), "Track Enter no longer opens the selected note")

local worktab = require("worktab")
local home = vim.api.nvim_get_current_tabpage()
local longer = worktab.tabnew("foo123")
vim.api.nvim_set_current_tabpage(home)
vim.cmd("Telescope worktab default_text=foo")
picker()
selected(function(value) return value.handle == longer end)
press("<C-o>")
local exact = vim.api.nvim_get_current_tabpage()
assert(exact ~= longer and worktab.get_name() == "foo")
local count = #vim.api.nvim_list_tabpages()
vim.api.nvim_set_current_tabpage(home)
vim.cmd("Telescope worktab default_text=foo123")
local tab_prompt, tabs = picker()
tabs:set_prompt("  ")
press("<C-o>", "n")
assert(vim.api.nvim_get_current_buf() == tab_prompt and #vim.api.nvim_list_tabpages() == count)
tabs:set_prompt("foo")
press("<C-o>", "n")
assert(vim.api.nvim_get_current_tabpage() == exact and #vim.api.nvim_list_tabpages() == count)
vim.api.nvim_set_current_tabpage(home)
vim.cmd("Telescope worktab default_text=foo123")
picker()
selected(function(value) return value.handle == longer end)
press("<CR>")
assert(vim.api.nvim_get_current_tabpage() == longer and #vim.api.nvim_list_tabpages() == count)

vim.cmd("Telescope worktab default_text=foo123")
local stale_prompt, closing_tabs = picker()
selected(function(value) return value.handle == longer end)
local state = require("telescope.actions.state")
local completor = closing_tabs.get_result_completor
local during_search = false
closing_tabs.get_result_completor = function(self, results_buf, find_id, prompt, update_status)
  if prompt == "unmatched" and not during_search then
    assert(state.get_current_line() == prompt)
    assert(state.get_selected_entry().value.handle == longer)
    press("<C-x>")
    during_search = true
  end
  return completor(self, results_buf, find_id, prompt, update_status)
end
closing_tabs:set_prompt("unmatched")
press("<C-x>")
assert(vim.wait(5000, function() return during_search and closing_tabs:get_selection() == nil end, 10))
assert(vim.api.nvim_get_current_buf() == stale_prompt and vim.api.nvim_tabpage_is_valid(longer))

local function ready()
  return state.get_current_line() == "foo123" and closing_tabs:get_selection()
    and closing_tabs:get_selection().value.handle == longer
end
closing_tabs:set_prompt("foo123")
assert(vim.wait(5000, ready, 10))
press("<C-x>", "n")
assert(vim.api.nvim_tabpage_is_valid(longer), "close must be dispatched")
closing_tabs:set_prompt("unmatched")
assert(vim.wait(5000, function()
  return state.get_current_line() == "unmatched" and closing_tabs:get_selection() == nil
end, 10))
assert(vim.api.nvim_tabpage_is_valid(longer), "dispatch must not close after a prompt change")
closing_tabs:set_prompt("foo123")
assert(vim.wait(5000, ready, 10))
press("<C-x>", "n")
assert(vim.wait(5000, function() return not vim.api.nvim_tabpage_is_valid(longer) end, 10))
assert(vim.api.nvim_tabpage_is_valid(exact))

vim.fn.delete(tmp, "rf")
