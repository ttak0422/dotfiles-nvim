-- The first note must not reset a registered default to ~/track.
local root = vim.fn.tempname()
local selected = root .. "/my notes"
vim.fn.mkdir(selected, "p")
vim.env.TRACK_VAULT = nil
vim.env.TRACK_CONFIG = root .. "/config.yml"
vim.fn.writefile({ "default_vault: selected", "vaults:", "  selected: " .. selected }, vim.env.TRACK_CONFIG)
local note = selected .. "/example.md"
vim.fn.writefile({ "# Example" }, note)
vim.cmd.edit(vim.fn.fnameescape(note))

assert(vim.env.TRACK_VAULT == selected, "Markdown setup changed the active vault to " .. tostring(vim.env.TRACK_VAULT))
local options = require("track.config").options
assert(options.vault_dir == selected)
assert(options.reveal_code_fences == false)
local current, err = require("track.vault").current()
assert(current and current.path == selected, err)
assert(vim.v.errmsg == "", vim.v.errmsg)
