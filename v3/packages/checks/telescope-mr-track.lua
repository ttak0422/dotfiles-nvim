local api = vim.api
vim.env.TRACK_VAULT = vim.env.HOME .. "/Track Vault"
vim.env.TRACK_EDITOR_VIEW = vim.env.HOME .. "/Track Links"
local function track(...)
  local result = vim.system({ "track", ... }, { text = true }):wait()
  assert(result.code == 0, result.stderr)
  return vim.json.decode(result.stdout)
end

track("init")
local note = track("new", "--kind", "page", "--title", "履歴 テスト", "--body", "before")
local buf = assert(require("track.editor_view").open(note.path))
local link = api.nvim_buf_get_name(buf)
assert(vim.uv.fs_lstat(link).type == "link" and link:find(note.title, 1, true), link)
api.nvim_set_current_line("after")
vim.cmd.write()
assert(vim.fn.readfile(note.path)[1] == "after", "write through the title link did not reach the note")
assert(not package.loaded.telescope, "opening a note must not load Telescope")
api.nvim_buf_delete(buf, {})

vim.o.lines, vim.o.columns = 60, 220
for _, kind in ipairs({ "mru", "mrw" }) do
  local cache = vim.fn.expand(vim.g["mr#" .. kind .. "#filename"])
  assert(vim.wait(3000, function()
    return vim.fn.filereadable(cache) == 1 and vim.fn.readfile(cache)[1] == link
  end), kind .. " must persist the title link")
  local list = vim.fn["mr#" .. kind .. "#list"]
  assert(not vim.tbl_contains(list(), note.path), kind .. " recorded the numeric filename")

  vim.cmd("Telescope mr " .. kind)
  local prompt = api.nvim_get_current_buf()
  local picker = require("telescope.actions.state").get_current_picker(prompt)
  assert(vim.wait(3000, function()
    return picker:get_selection() ~= nil
  end), kind .. " picker has no selection")
  local entry = picker:get_selection()
  assert(entry.value == link and entry.ordinal == link and vim.startswith(entry:display(), note.title),
    kind .. " must search and display the title link")
  require("telescope.actions").select_default(prompt)
  assert(vim.wait(3000, function()
    return api.nvim_buf_get_name(0) == link
  end), "picker lost the link")
  api.nvim_buf_delete(0, {})

  -- A legacy entry for the ID may coexist with the new title link.
  vim.fn["mr#" .. kind .. "#stop_recording"]()
  vim.fn.writefile({ link, note.path }, cache)
  vim.fn["mr#" .. kind .. "#delete"](link)
  assert(vim.wait(3000, function() return vim.deep_equal(vim.fn.readfile(cache), { note.path }) end),
    kind .. " must delete only the named link")
end
