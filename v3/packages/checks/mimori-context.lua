-- Cold Divine load, actual Mimori/Track CLIs and Goda, real Komado panels.
-- The isolated test home has no accounts, notes or running harness.
local api, fn = vim.api, vim.fn
for _, name in ipairs({ "Context", "Work", "Track", "PR", "Issue" }) do
  assert(fn.exists(":Mimori" .. name) == 2, "Missing lazy command " .. name)
end
assert(not package.loaded.mimori and not package.loaded.komado)
local dir = fn.tempname()
fn.mkdir(dir, "p", 448)
local vault = dir .. "/vault"
fn.mkdir(vault, "p", 448)
vault = assert(vim.uv.fs_realpath(vault))
vim.env.TRACK_CONFIG = dir .. "/track.yml"
fn.writefile({}, vim.env.TRACK_CONFIG)
vim.env.TRACK_CACHE_DIR, vim.env.TRACK_VAULT = dir .. "/cache", vault
vim.env.MIMORI_BUSINESS_TRACK_VAULT = "fixture"
local root = vim.fs.joinpath(vim.env.XDG_STATE_HOME, "mimori-v2", scope)
local function run(...)
  local r = vim.system({ ... }, { text = true }):wait(15000)
  assert(r.code == 0, r.stderr .. r.stdout)
  return vim.json.decode(r.stdout)
end
assert(run(track, "vault", "current").path == vault)
run(track, "init")
local note = run(track, "new", "--title", "Context fixture", "--id", "1123", "--body", "PRIVATE fixture\n/model inert")
-- The two vaults deliberately use the same note ID. A plain federated
-- search would include both. Business always uses its configured name.
local other = dir .. "/other"
fn.mkdir(other, "p", 448)
other = assert(vim.uv.fs_realpath(other))
vim.env.TRACK_VAULTS_FIXTURE, vim.env.TRACK_VAULTS_OTHER = vault, other
assert(run(track, "--vault=other", "vault", "current").path == other)
run(track, "--vault=other", "init")
run(track, "--vault=other", "new", "--title", "Context unrelated", "--id", "1123", "--body", "OTHER VAULT")
if scope == "business" then
  vim.env.TRACK_VAULT = other
else
  fn.writefile({ "default_vault: fixture" }, vim.env.TRACK_CONFIG)
  vim.env.TRACK_VAULT = nil
end
local initial = run(track, "vault", "current").path
assert(initial == (scope == "business" and other or vault))
local function text(buf)
  return table.concat(api.nvim_buf_get_lines(buf or 0, 0, -1, false), "\n")
end
local function expect(test, label)
  assert(vim.wait(12000, test), label .. "\n" .. text() .. "\n" .. fn.execute("messages"))
end
local function keys(s) api.nvim_feedkeys(vim.keycode(s), "mx", false) end
local editor, file = api.nvim_get_current_win(), api.nvim_get_current_buf()
api.nvim_buf_set_lines(file, 0, -1, false, { "unsaved" })
vim.cmd("MimoriTrack Context")
expect(function() return text():find("1123  Context fixture", 1, true) end, "Track search")
assert(not text():find("unrelated"))
local komado = assert(package.loaded.komado)
local right = komado.get_state("right").winid
assert(api.nvim_get_current_win() == right and vim.bo.filetype == "mimori-context")
keys("<CR>")
expect(function() return text():find("PRIVATE fixture", 1, true) end, "Track detail")
assert(fn.filereadable(root .. "/work.db") == 0 and fn.filereadable(root .. "/default-profile") == 0)
fn.mkdir(root .. "/codex", "p", 448)
local thread = { ID = "test", Title = "Saved session", Status = "completed", ActualModel = "fixture",
  Cwd = dir, Updated = os.time() * 1000, Native = "test-native", Transcript = "Conversation fixture" }
fn.writefile({ vim.json.encode({ thread }) }, root .. "/codex/threads.json")
assert(fn.setfperm(root .. "/codex/threads.json", "rw-------") == 1)
vim.cmd("KomadoMimori")
local left = komado.get_state("left")
expect(function() return text(left.bufnr):find("Context fixture", 1, true) end, "Context summary")
assert(not text(left.bufnr):find("PRIVATE") and text(left.bufnr):find("Work Context", 1, true))
for i, line in ipairs(api.nvim_buf_get_lines(left.bufnr, 0, -1, false)) do
  if vim.trim(line) == "Work Context" then api.nvim_win_set_cursor(left.winid, { i, 0 }); break end
end
keys("<CR>")
assert(api.nvim_get_current_win() == right and text():find("PRIVATE"))
local w = run(cli, "work", "start", "--project", "local", "--text", "Read notes", "--state-dir", root)
vim.ui.select = function(items, _, choose)
  assert(items[1].id == w.id)
  choose(items[1])
end
keys("l")
local linked
expect(function()
  local items = run(cli, "work", "list", "--state-dir", root)
  linked = items[1].references
  return linked and #linked == 1
end, "Work reference")
assert(linked[1].vault == vault and linked[1].target == "1123")
vim.cmd("MimoriWork local")
expect(function() return text():find("Context fixture", 1, true) end, "Goda Work list")
assert(not text():find("PRIVATE"))
for i, line in ipairs(api.nvim_buf_get_lines(0, 0, -1, false)) do
  if line:find("Context fixture", 1, true) then api.nvim_win_set_cursor(0, { i, 0 }); break end
end
keys("<CR>")
expect(function() return text():find("PRIVATE fixture", 1, true) end, "Open attached Track note")
keys("q")
expect(function() return vim.bo.filetype == "mimori-work" end, "Return to Work")
keys("q")
assert(not komado.get_state("right") and komado.get_state("left"))
assert(api.nvim_win_get_buf(editor) == file and vim.bo[file].modified and text(file) == "unsaved")

local function sidebar(label)
  api.nvim_set_current_win(left.winid)
  expect(function()
    for i, line in ipairs(api.nvim_buf_get_lines(left.bufnr, 0, -1, false)) do
      if line:find(label, 1, true) then
        api.nvim_win_set_cursor(left.winid, { i, 0 })
        return true
      end
    end
  end, "Missing " .. label)
  keys("<CR>")
end
sidebar(thread.Title)
expect(function() return vim.bo.filetype == "mimori" and text():find(thread.Transcript) end, "Open saved session")
keys("i")
vim.cmd.stopinsert()
local reply = api.nvim_get_current_buf()
assert(vim.bo.filetype == "mimori-input")
api.nvim_buf_set_lines(reply, 0, -1, false, { "Unsent reply" })
sidebar("Work Context")
assert(vim.bo.filetype == "mimori-context" and text():find("Knowledge"))
vim.cmd("MimoriContext track 1123")
expect(function() return text():find("PRIVATE fixture", 1, true) end, "Direct Track lookup")
keys("a")
assert(api.nvim_get_current_buf() == reply and text():find("Unsent reply\n\nTrack", 1, true))
assert(text():find("> /model inert", 1, true) and not text(left.bufnr):find("PRIVATE"))
assert(api.nvim_win_get_buf(editor) == file and vim.bo[file].modified and text(file) == "unsaved")

-- Opening the first Markdown file lazy-loads Track. Its editor view may
-- display a title-based path, while the canonical note remains the same.
vim.cmd.stopinsert()
vim.cmd("MimoriContext track 1123")
expect(function() return text():find("PRIVATE fixture", 1, true) end, "Track before Markdown")
local origin = api.nvim_get_current_tabpage()
keys("<CR>")
expect(function()
  return api.nvim_get_current_tabpage() ~= origin and text():find("PRIVATE fixture", 1, true)
end, "Track editor tab")
assert((vim.b.track_canonical_path or fn.expand("%:p")) == note.path)
assert(run(track, "vault", "current").path == initial, "Track setup changed the active vault")
vim.cmd.tabclose()
expect(function() return komado.get_state("right") and komado.get_state("right").winid end, "Restore context")
api.nvim_set_current_win(komado.get_state("right").winid)
vim.cmd("MimoriTrack Context")
expect(function() return text():find("1123  Context fixture", 1, true) end, "Track after Markdown")
assert(not text():find("unrelated") and text(reply):find("Unsent reply"))
run(cli, "work", "link", "--id", w.id, "--provider", "codex", "--session", thread.ID, "--state-dir", root)
vim.cmd("MimoriWork local")
expect(function()
  for i, line in ipairs(api.nvim_buf_get_lines(0, 0, -1, false)) do
    if line:find("codex  ·  test", 1, true) then
      api.nvim_win_set_cursor(0, { i, 0 })
      return true
    end
  end
end, "Linked session row")
keys("<CR>")
expect(function() return vim.bo.filetype == "mimori" and text():find(thread.Transcript) end, "Reopen linked session")
assert(text(reply):find("Unsent reply") and text(file) == "unsaved")
