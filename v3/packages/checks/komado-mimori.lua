-- Keep the installed plugin and the real Komado lifecycle, spy on the public
-- status API to test visibility, layout and stable thread routing deterministically.
local api = vim.api
local mimori = require("mimori")
local status = require("mimori.status")
local callback, selected, width
local function thread(title, profile)
  return { title = title, ref = { id = title, profile = profile }, status = "completed", questions = 0, updated = 1, run = "" }
end
local current = { threads = { thread("FixtureOne", "codex") } }
current.threads[1].actual_model = "fixture-small"
current.threads[1].effort = "high"
local reads = 0
status.snapshot = function()
  reads = reads + 1
  return vim.deepcopy(current)
end
status.subscribe = function(update)
  assert(not callback, "duplicate sidebar subscription")
  callback = function(snapshot) update(vim.deepcopy(snapshot)) end
  callback(current)
  return function() callback = nil end
end
local rows = status.rows
status.rows = function(snapshot, opts)
  width = opts.width
  return rows(snapshot, opts)
end
mimori.open = function(ref) selected = ref end

local function keys(lhs)
  api.nvim_feedkeys(vim.keycode(lhs), "mx", false)
end
local new_draft, refreshed
mimori.new = function() new_draft = true end
status.refresh = function() refreshed = true end

assert(not package.loaded.komado)
local editor = api.nvim_get_current_win()
keys("<C-o>")
local komado = assert(package.loaded.komado, "Ctrl-O must load Komado")
assert(vim.fn.maparg("<Space>tm", "n") == "")
local function sidebar() return komado.get_state("left") end
local function find(label)
  for n, line in ipairs(api.nvim_buf_get_lines(sidebar().bufnr, 0, -1, false)) do
    if line:find(label, 1, true) then return n end
  end
end
assert(vim.wait(1000, function() return callback and find("FixtureOne") end))
local initial_reads = reads
assert(not komado.get_state("right"))
vim.cmd("KomadoMimori")
assert(api.nvim_get_current_win() == sidebar().winid and vim.trim(api.nvim_get_current_line()) == "Agent Status")
assert(not find("n:new") and not find("r:refresh"))
-- K shows details without leaving the status section or invoking keyword lookup.
local lookup, keywordprg = false, vim.bo.keywordprg
api.nvim_buf_create_user_command(sidebar().bufnr, "FixtureKeyword", function() lookup = true end, { nargs = "*" })
vim.bo.keywordprg = ":FixtureKeyword"
for _, label in ipairs({ "Agent Status", "FixtureOne" }) do
  local row = assert(find(label))
  api.nvim_win_set_cursor(sidebar().winid, { row, 1 })
  keys("K")
  assert(not lookup and api.nvim_get_current_win() == sidebar().winid and not komado.get_state("right"))
  assert(api.nvim_win_get_cursor(0)[1] == row)
  local float = assert(vim.b.lsp_floating_preview)
  assert(api.nvim_win_is_valid(float) and api.nvim_win_get_config(float).relative ~= "")
  local lines = api.nvim_buf_get_lines(api.nvim_win_get_buf(float), 0, -1, false)
  if label == "Agent Status" then
    assert(vim.tbl_contains(lines, "Done") and vim.tbl_contains(lines, "Stopped"))
  else
    assert(vim.trim(api.nvim_get_current_line()) == label)
    assert(lines[1] == label and lines[2]:find("Done") and lines[3]:find("fixture-small · high", 1, true))
  end
  keys("K")
  assert(not api.nvim_win_is_valid(float))
end
vim.bo.keywordprg = keywordprg
api.nvim_buf_del_user_command(sidebar().bufnr, "FixtureKeyword")
keys("r")
assert(refreshed)
keys("n")
assert(new_draft)
api.nvim_win_set_width(sidebar().winid, 35)
api.nvim_exec_autocmds("WinResized", {})
assert(vim.wait(1000, function() return width == 33 end), "status width must track sidebar padding")
current = { threads = { thread("FixtureTwo", "bedrock") } }
callback(current)
assert(vim.wait(1000, function() return find("FixtureTwo") and not find("FixtureOne") end))
local function activate(label)
  api.nvim_set_current_win(sidebar().winid)
  api.nvim_win_set_cursor(sidebar().winid, { find(label), 0 })
  keys("<CR>")
  assert(api.nvim_win_get_buf(sidebar().winid) == sidebar().bufnr)
end
activate("FixtureTwo")
assert(vim.deep_equal(selected, current.threads[1].ref), "use the selected row's full reference")
activate("Agent Status")
assert(selected == nil, "header opens the thread list")

-- Exercise the real row formatter and refresh an open panel without changing the snapshot.
for i = 2, 12 do
  table.insert(current.threads, thread(("Job%02d"):format(i), "codex"))
end
current.threads[2].ref.id = current.threads[1].ref.id -- same ID in two different profiles
local archived = thread("Historical", "codex")
archived.archived = true
table.insert(current.threads, 1, archived)
callback(current)
local function check_limit(n)
  assert(vim.wait(1000, function()
    return find(("Job%02d"):format(n)) and not find(("Job%02d"):format(n + 1)) and find("+" .. (12 - n) .. " more")
  end), "expected " .. n .. " sessions and an overflow row")
end
check_limit(10)
assert(not find("Historical"))
table.remove(current.threads, 1)
local previous = vim.g.mimori
local function set_limit(limit)
  api.nvim_set_current_win(sidebar().winid)
  vim.g.mimori = { status_limit = limit }
  keys("r")
end
set_limit(3)
check_limit(3)
activate("Job03")
assert(vim.deep_equal(selected, current.threads[3].ref))
assert(reads == initial_reads, "refresh and resize should reuse the subscription's snapshot")
activate("+9 more")
assert(selected == nil, "overflow opens the full list")

-- Hiding is local to this panel. Fill every freed slot before counting overflow.
local function at(label, action)
  api.nvim_set_current_win(sidebar().winid)
  api.nvim_win_set_cursor(0, { assert(find(label)), 0 })
  keys(action)
end
local function check_rows(first, second, third, more)
  assert(vim.wait(1000, function()
    local heading = find("Agent Status")
    return heading and find(first) == heading + 1 and find(second) == heading + 2
      and find(third) == heading + 3 and find("+" .. more .. " more") == heading + 4
  end), "unexpected status rows after hiding or undoing")
end
at("Job02", "dd")
check_rows("FixtureTwo", "Job03", "Job04", 8)
keys("r")
keys("q")
assert(vim.wait(1000, function() return not callback and not sidebar() end))
vim.cmd("KomadoMimori")
assert(vim.wait(1000, function() return callback ~= nil end))
check_rows("FixtureTwo", "Job03", "Job04", 8)
current.threads[2].updated = 2
callback(current)
check_rows("FixtureTwo", "Job02", "Job03", 9)
for _, selection in ipairs({ { "Job02", "2dd" }, { "Job02", "Vjd" }, { "Job03", "Vkd" } }) do
  at(selection[1], selection[2])
  check_rows("FixtureTwo", "Job04", "Job05", 7)
  keys("u")
  check_rows("FixtureTwo", "Job02", "Job03", 9)
end
at("Agent Status", "Vjd")
check_rows("Job02", "Job03", "Job04", 8)
at("+8 more", "dd")
keys("u")
check_rows("FixtureTwo", "Job02", "Job03", 9)
assert(#current.threads == 12 and not current.threads[1].archived and not current.threads[2].archived)

for _, invalid in ipairs({ 0, 1.5, "3" }) do
  set_limit(3)
  check_limit(3)
  set_limit(invalid)
  check_limit(10)
end
vim.g.mimori = previous
current = { threads = { current.threads[1] } }
callback(current)
assert(vim.wait(1000, function() return not find("Job02") end))
at("FixtureTwo", "dd")
assert(vim.wait(1000, function() return find("No visible sessions") end))
current.threads[1].status = "waiting"
callback(current)
assert(vim.wait(1000, function() return find("FixtureTwo") end))
assert(not find("Approval"))
at("FixtureTwo", "K")
local preview = assert(vim.b.lsp_floating_preview)
assert(api.nvim_buf_get_lines(api.nvim_win_get_buf(preview), 1, 2, false)[1]:find("Approval"))
keys("K")

local guest = api.nvim_create_buf(false, true)
vim.api.nvim_buf_set_lines(guest, 0, -1, false, { "unsent" })
local function right() return komado.get_state("right") end
api.nvim_set_current_win(editor)
komado.open("right", { bufnr = guest })
komado.redraw()
local function check_edges()
  assert(api.nvim_win_get_position(sidebar().winid)[2] == 0)
  assert(api.nvim_win_get_position(right().winid)[2] + api.nvim_win_get_width(right().winid) == vim.o.columns)
  assert(api.nvim_win_get_buf(right().winid) == guest and vim.bo[guest].modifiable)
  assert(api.nvim_buf_get_lines(guest, 0, 1, false)[1] == "unsent")
end
check_edges()
vim.cmd("rightbelow 53vnew")
local extra = api.nvim_get_current_win()
local before = vim.fn.winrestcmd()
vim.cmd("tabnew")
assert(vim.wait(1000, function() return callback ~= nil and find("FixtureTwo") end))
check_edges()
vim.cmd("tabclose")
assert(api.nvim_get_current_win() == extra and api.nvim_win_is_valid(editor))
assert(vim.fn.winrestcmd() == before, "Restoring panels must not redistribute the editor splits")
vim.cmd("close")
api.nvim_set_current_win(sidebar().winid)
keys("q")
assert(vim.wait(1000, function() return callback == nil end))
assert(not sidebar() and right().bufnr == guest)
vim.cmd("KomadoMimori")
assert(vim.wait(1000, function() return callback ~= nil and find("FixtureTwo") end))
komado.close("right")
assert(not right() and api.nvim_buf_is_loaded(guest) and callback and find("FixtureTwo"))
api.nvim_win_close(sidebar().winid, true)
assert(vim.wait(1000, function() return callback == nil end), "native close must release the subscription")

-- A pending redraw must not subscribe again while Neovim shuts down.
vim.cmd("KomadoMimori")
assert(vim.wait(1000, function() return callback ~= nil end))
api.nvim_exec_autocmds("WinResized", { group = "DotfilesMimoriStatus" })
api.nvim_exec_autocmds("VimLeavePre", { group = "DotfilesMimoriStatus" })
local drained = false
vim.schedule(function() drained = true end)
assert(vim.wait(1000, function() return drained end) and callback == nil, "subscription reopened on exit")
