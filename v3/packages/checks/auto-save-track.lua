local api = vim.api
local vault = vim.fn.tempname() .. "/Track Vault"
vim.fn.mkdir(vault, "p")
vim.env.TRACK_VAULT = vault
local function track(...)
  local result = vim.system({ "track", ... }, { text = true }):wait()
  assert(result.code == 0, result.stderr)
  return vim.json.decode(result.stdout)
end
assert(vim.uv.fs_realpath(track("vault", "current").path) == vim.uv.fs_realpath(vault))
track("init")
local path = track("new", "--kind", "page", "--title", "Concurrent edits", "--body", "one\ntwo\nthree").path
local buf = assert(require("track.editor_view").open(path))
assert(vim.bo[buf].filetype == "markdown")
assert(vim.uv.fs_realpath(vim.env.TRACK_VAULT) == vim.uv.fs_realpath(vault), "Track setup changed the selected vault")
local function edit(line, value)
  api.nvim_buf_set_lines(buf, line - 1, line, true, { value })
  api.nvim_exec_autocmds("TextChanged", { buffer = buf, group = "AutoSave" })
end
local function saved(expected)
  assert(vim.wait(3000, function() return not vim.bo[buf].modified end), "autosave did not finish")
  local disk = vim.fn.readfile(path)
  assert(vim.deep_equal(disk, expected), vim.inspect(disk))
  assert(vim.deep_equal(api.nvim_buf_get_lines(buf, 0, -1, true), disk), "buffer and disk diverged")
end

edit(1, "human")
saved({ "human", "two", "three" })

-- CLI appends start immediately after the line a person is often editing.
edit(3, "draft")
track("append", "--path", path, "--body", "from CLI")
saved({ "human", "two", "draft", "", "from CLI" })

-- Check both orderings: the watcher runs first, or an explicit write
-- happens before Neovim has noticed the external edit.
edit(2, "local")
vim.fn.writefile({ "remote", "two", "draft", "", "from CLI" }, path)
vim.cmd.checktime(buf)
saved({ "remote", "local", "draft", "", "from CLI" })
edit(3, "last")
api.nvim_win_set_cursor(0, { 3, 2 })
vim.fn.writefile({ "added", "remote", "local", "draft", "", "appended" }, path)
vim.cmd.write()
saved({ "added", "remote", "local", "last", "", "appended" })
assert(vim.deep_equal(api.nvim_win_get_cursor(0), { 4, 2 }), "cursor left the edited line")

edit(3, "my draft")
vim.fn.writefile({ "added", "remote", "their edit", "last", "", "appended" }, path)
vim.cmd.checktime(buf)
vim.wait(750)
assert(vim.bo[buf].modified and vim.fn.getline(3) == "my draft")
assert(vim.fn.readfile(path)[3] == "their edit")
assert(not pcall(vim.cmd.write), "a manual write must also stop on conflicting edits")
assert(vim.bo[buf].modified and vim.fn.readfile(path)[3] == "their edit")
assert(not api.nvim_get_mode().mode:match("^r"), "unexpected prompt")
vim.cmd.TrackDiff()
assert(api.nvim_get_current_buf() == buf and vim.wo.diff)
vim.cmd("wincmd p")
assert(vim.wo.diff and not vim.bo.modifiable and vim.fn.getline(3) == "their edit")
vim.cmd.close()
vim.cmd.diffoff()
edit(3, "their edit")
edit(5, "resolved")
saved({ "added", "remote", "their edit", "last", "resolved", "appended" })

-- A clean note must still follow disk updates, including the merge base.
vim.fn.writefile({ "new", "base" }, path)
vim.cmd.checktime(buf)
assert(vim.fn.getline(1) == "new")
edit(1, "mine")
vim.fn.writefile({ "new", "theirs" }, path)
saved({ "mine", "theirs" })

-- A queued save belongs to its original buffer even after a switch.
edit(2, "local again")
vim.fn.writefile({ "external", "theirs" }, path)
local plain = vim.fn.tempname() .. ".md"
vim.fn.writefile({ "original" }, plain)
vim.cmd("hide edit " .. vim.fn.fnameescape(plain))
assert(vim.fn.exists(":TrackDiff") == 0)
api.nvim_set_current_line("changed")
api.nvim_exec_autocmds("InsertLeave", { buffer = 0, group = "AutoSave" })
saved({ "external", "local again" })
assert(api.nvim_get_current_buf() ~= buf)
assert(vim.wait(2000, function() return not vim.bo.modified end), "ordinary Markdown did not autosave")
assert(vim.fn.readfile(plain)[1] == "changed")
assert(vim.v.errmsg == "", vim.v.errmsg)
