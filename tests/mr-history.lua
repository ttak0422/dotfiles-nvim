-- Pause one writer after its read, then ask another Neovim to flush.
-- Without serialization the first writer replaces the second one's entry.
local dir = arg[2] or vim.fn.tempname()
local file, ready = dir .. "/mru", dir .. "/ready"
local a, b = dir .. "/A.md", dir .. "/B.md"
vim.opt.runtimepath:prepend(arg[1])
vim.g["mr#mru#filename"] = file
vim.g["mr#delay"] = 60000
vim.g.mr_mrr_disabled = 1
vim.g.mr_mrd_disabled = 1
local mr = require("config.mr")
mr.setup()

local function open(path)
  vim.fn.writefile({ path }, path)
  vim.cmd.edit(vim.fn.fnameescape(path))
end

if arg[2] then
  open(b)
  mr.set_recording("mru", false)
  vim.fn.writefile({}, ready)
  assert(vim.wait(5000, function()
    return vim.fn.filereadable(file) == 1 and vim.fn.readfile(file)[1] == b
  end), "second writer did not retry")
  return
end

vim.fn.mkdir(dir, "p")
open(a)
local child
local list = mr.list
mr.list = function(kind)
  local entries = list(kind)
  child = vim.system({ vim.v.progpath, "--headless", "-n", "-i", "NONE", "-u", "NONE", "-l", arg[0], arg[1], dir })
  assert(vim.wait(5000, function() return vim.fn.filereadable(ready) == 1 end), "second writer blocked")
  return entries
end
mr.set_recording("mru", false)
mr.list = list
local result = assert(child):wait(7000)
assert(result.code == 0, result.stderr)
local entries = vim.fn.readfile(file)
assert(vim.deep_equal(entries, { b, a }), vim.inspect(entries))

-- A failed read must release the lock and leave the deletion pending.
local notify, warning = vim.notify
vim.notify = function(msg) warning = msg end
mr.list = function() error("read failure") end
mr.delete("mru", a)
mr.set_recording("mru", false)
vim.notify, mr.list = notify, list
assert(warning and warning:find("read failure", 1, true))
assert(vim.deep_equal(vim.fn.readfile(file), { b, a }))
mr.set_recording("mru", false)
assert(vim.deep_equal(vim.fn.readfile(file), { b }))
