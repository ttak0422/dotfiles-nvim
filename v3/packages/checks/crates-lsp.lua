assert(not package.loaded.crates, "crates.nvim needlessly loaded at startup")
assert(vim.fn.exists(":Crates") == 2, "the lazy command must remain available")

local root = vim.fn.tempname()
local function edit(name, lines)
  local file = root .. "/" .. name
  vim.fn.mkdir(vim.fs.dirname(file), "p")
  vim.fn.writefile(lines, file)
  vim.cmd.edit(vim.fn.fnameescape(file))
end

-- No registry access is necessary to attach to a dependency-free manifest.
local function manifest(name)
  edit(name .. "/Cargo.toml", { "[package]", 'name = "' .. name .. '"', 'version = "0.1.0"' })
  local clients
  assert(vim.wait(5000, function()
    clients = vim.lsp.get_clients({ name = "crates.nvim", bufnr = 0 })
    return #clients == 1 and clients[1].initialized
  end, 20), "expected one in-process crates.nvim client for " .. name)
  return clients[1]
end

local client = manifest("first")
assert(client:supports_method("textDocument/hover"))
assert(client:supports_method("textDocument/codeAction"))
assert(not client:supports_method("textDocument/completion"))
assert(not package.loaded["crates.null-ls"], "deprecated null-ls bridge loaded")
assert(not vim.fn.execute("messages"):find("null_ls.*deprecated"))
edit("config.toml", { "enabled = true" })
assert(not vim.lsp.buf_is_attached(0, client.id), "crates.nvim attached to unrelated TOML")
assert(manifest("second").id == client.id, "crates.nvim did not reuse its server")
assert(vim.v.errmsg == "", vim.v.errmsg)
