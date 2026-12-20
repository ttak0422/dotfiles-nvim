-- Exercise Divine, Goda and the actual picker with an isolated profile.
-- Only local executables and metadata are probed. No prompts are submitted.
local api = vim.api
assert(not package.loaded.komado and not package.loaded.mimori)
assert(vim.fn.exists(":Mimori") == 2 and vim.fn.exists(":MimoriNew") == 2)
local bin = vim.fn.tempname()
vim.fn.mkdir(bin, "p", 448)
for _, name in ipairs({ "codex", "claude" }) do
  local executable = vim.fs.joinpath(bin, name)
  vim.fn.writefile({ "#!/bin/sh", "exit 1" }, executable)
  vim.fn.setfperm(executable, "rwx------")
end
vim.env.PATH = bin .. ":" .. vim.env.PATH
-- A configured backend must not become an extra harness in the picker.
vim.env.AWS_REGION = "us-east-1"
vim.env.MIMORI_BEDROCK_MODEL = "fixture"
local root = vim.fs.joinpath(vim.env.XDG_STATE_HOME, "mimori-v2", scope)
local dir = vim.fs.joinpath(root, "codex")
vim.fn.mkdir(dir, "p", 448)
local row = { ID = "fixture", Title = "Inbox fixture", Status = "completed",
  Cwd = vim.env.HOME, Updated = os.time() * 1000, Native = "fixture-native", Transcript = "PRIVATE_SHOW_IN_CHAT" }
vim.fn.writefile({ vim.json.encode({ row }) }, dir .. "/threads.json")
for _, legacy in ipairs({ "claude", "bedrock" }) do
  local previous = vim.fs.joinpath(root, legacy)
  vim.fn.mkdir(previous, "p", 448)
  local saved = vim.tbl_extend("force", row, { Title = "Previous " .. legacy })
  vim.fn.writefile({ vim.json.encode({ saved }) }, previous .. "/threads.json")
end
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
  local text = contents(0)
  return vim.bo.filetype == "mimori-list" and text:find(row.Title, 1, true)
    and text:find("Previous claude", 1, true) and text:find("Previous bedrock", 1, true)
end, "Missing standalone or legacy threads")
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

local pick, prompts = nil, 0
vim.ui.select = function(items, _, choose)
  prompts = prompts + 1
  local options = {}
  for _, item in ipairs(items) do options[item.id] = item end
  assert(#items == 2 and options.codex and options["claude-code"], "offer only the local harnesses")
  assert(options.codex.label == "Codex" and options["claude-code"].label == "Claude Code")
  assert(not options.claude and not options.bedrock, "legacy targets are for existing sessions only")
  choose(options[pick])
end
local function draft(label)
  check(function()
    return vim.bo.filetype == "mimori-input" and (vim.b.mimori_header or ""):find(label, 1, true)
  end, "Expected draft for " .. label)
  vim.cmd.stopinsert()
end
local preference = root .. "/default-profile"
assert(vim.fn.filereadable(preference) == 0, "reading an existing thread must not choose a harness")
vim.cmd("MimoriNew unsent")
draft("Choose harness")
assert(prompts == 1 and vim.fn.filereadable(preference) == 0)
pick = "claude-code"
vim.cmd("MimoriProfile")
draft("Claude Code")
assert(prompts == 2 and contents(0) == "unsent")
vim.cmd("bwipeout!")
pick = nil
vim.cmd("MimoriNew")
draft("Claude Code")
assert(prompts == 2, "reuse the saved harness")
vim.cmd("MimoriProfile")
check(function() return prompts == 3 end, "Missing explicit picker")
vim.cmd("bwipeout!")
vim.cmd("MimoriNew")
draft("Claude Code")
assert(prompts == 3, "cancelling must preserve the saved choice")
pick = "codex"
vim.cmd("MimoriProfile")
draft("Codex")
assert(prompts == 4)
vim.cmd("bwipeout!")
vim.cmd("MimoriNew")
draft("Codex")
assert(prompts == 4, "reuse the explicit replacement")
