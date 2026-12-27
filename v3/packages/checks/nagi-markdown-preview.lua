-- The real Nagi runtime enables preview after FileType, before the GUI's
-- first redraw. A delayed change to the host highlighter can undo that.
local api, ts = vim.api, vim.treesitter
local path = vim.fn.tempname() .. ".md"
vim.fn.writefile({ "# Example", "", "**body** and [link](url)", "", "last row" }, path)
vim.cmd("silent edit " .. vim.fn.fnameescape(path))
local buf = api.nvim_get_current_buf()
local host = ts.get_parser(buf, "markdown")

local function preview_tree()
  local drained = false
  vim.schedule(function()
    drained = true
  end)
  assert(vim.wait(1000, function()
    return drained
  end))
  local active = assert(ts.highlighter.active[buf], "Nagi preview lost its highlighter")
  assert(active.tree ~= host, "host replaced Nagi's preview parser")
  active.tree:parse(true)
  assert(active.tree:children().markdown_inline, "Nagi preview lost inline formatting")
  return active.tree
end

local preview = preview_tree()
api.nvim_buf_set_lines(buf, 3, 4, false, { "```lua", "local x = 1", "```" })
assert(preview_tree() == preview and preview:children().lua)
vim.cmd.NagiMarkdown()
assert(ts.highlighter.active[buf].tree == host, "turning off the preview must restore the host")
host:parse(true)
assert(host:children().lua and not host:children().markdown_inline)
vim.cmd.NagiMarkdown()
assert(preview_tree():children().lua)
assert(vim.v.errmsg == "", vim.v.errmsg)
