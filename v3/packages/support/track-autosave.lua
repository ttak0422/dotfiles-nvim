-- A Track note can also be edited by the CLI. Keep Neovim's normal :write
-- (including Track's alias checks, backups and BufWritePost processing).
local api = vim.api
local group = api.nvim_create_augroup("TrackAutoSave", { clear = true })
local notes = {}

local function lines(buf)
  return api.nvim_buf_get_lines(buf, 0, -1, true)
end

local function read(buf)
  local path = api.nvim_buf_get_name(buf)
  local canonical = vim.b[buf].track_canonical_path
  if vim.b[buf].track_editor_conflict then return end
  if canonical and vim.uv.fs_realpath(path) ~= vim.uv.fs_realpath(canonical) then return end
  if vim.fn.filereadable(path) ~= 1 then return end
  local ok, disk = pcall(vim.fn.readfile, path)
  if ok then return #disk == 0 and { "" } or disk end
end

local function text(content)
  return table.concat(content, "\n") .. "\n"
end

-- Express both sets of changes in coordinates of the last read/write.
-- Empty ranges are insertions *between* lines, including after the last one.
local function merge(base, ours, theirs)
  if vim.deep_equal(base, theirs) then return ours end
  local original = text(base)
  local edits = {}
  for _, side in ipairs({ ours, theirs }) do
    for _, h in ipairs(vim.text.diff(original, text(side), { result_type = "indices" })) do
      local start = h[1] - (h[2] > 0 and 1 or 0)
      local replacement = {}
      for i = h[3], h[3] + h[4] - 1 do replacement[#replacement + 1] = side[i] end
      edits[#edits + 1] = { start = start, stop = start + h[2], lines = replacement }
    end
  end
  table.sort(edits, function(a, b)
    if a.start == b.start then return a.stop < b.stop end
    return a.start < b.start
  end)

  local result, pos, previous = {}, 0, nil
  for _, edit in ipairs(edits) do
    if not vim.deep_equal(previous, edit) then
      -- Different insertions at exactly the same boundary also conflict.
      if edit.start < pos or (previous and previous.start == edit.start and edit.start == edit.stop) then
        return nil
      end
      for i = pos + 1, edit.start do result[#result + 1] = base[i] end
      vim.list_extend(result, edit.lines)
      pos, previous = edit.stop, edit
    end
  end
  for i = pos + 1, #base do result[#result + 1] = base[i] end
  return #result == 0 and { "" } or result
end

local function hold(note, message)
  if note.warning ~= message then
    note.warning = message
    local name = vim.fs.basename(api.nvim_buf_get_name(note.buf))
    require("fidget").notify(name .. " — " .. message, vim.log.levels.WARN)
  end
  return false
end

local function prepare(buf, note)
  if note.new then
    local _, _, reason = vim.uv.fs_lstat(api.nvim_buf_get_name(buf))
    if reason == "ENOENT" then return true end
    return hold(note, "同名のファイルが作成されたため保存を保留しました")
  end
  -- The autosave timer can fire before the filesystem watcher. Checking a
  -- specific buffer also works from the nested manual BufWritePre hook.
  vim.cmd.checktime(buf)
  local disk = read(buf)
  if not disk then
    return hold(note, "ファイルを読み込めないため保存を保留しました")
  end
  if not note.stale and vim.deep_equal(disk, note.base) then return true end

  local ours = lines(buf)
  local merged = merge(note.base, ours, disk)
  if not merged then
    return hold(note, "編集箇所が重なったため保存を保留しました。:TrackDiff で確認できます")
  end

  -- :checktime alone does not update the timestamp checked by :write.
  -- Refresh it only after a clean merge, and verify what was actually read
  -- before reapplying our changes. Never force a write over an external edit.
  local view = vim.fn.winsaveview()
  local loaded = pcall(vim.cmd, "silent noautocmd keepalt keepjumps edit!")
  local current = lines(buf)
  local same = loaded and vim.deep_equal(current, disk) and vim.deep_equal(read(buf), disk)
  local restore = same and merged or ours
  if not vim.deep_equal(current, restore) then
    api.nvim_buf_set_lines(buf, 0, -1, false, restore)
  end
  -- Follow the edited line when the other writer inserted or removed text above it.
  local row = view.lnum
  for _, h in ipairs(vim.text.diff(text(ours), text(restore), { result_type = "indices" })) do
    if h[1] + math.max(h[2] - 1, 0) < row then
      view.lnum = view.lnum + h[4] - h[2]
    end
  end
  vim.fn.winrestview(view)
  if not same then
    note.stale = true
    vim.bo[buf].modified = true
    return hold(note, "再読込中にファイルが変わったため保存を保留しました")
  end
  note.base, note.stale, note.warning = disk, false, nil
  return true
end

local function attach(ev)
  local buf = ev.buf
  if notes[buf] or vim.bo[buf].buftype ~= "" or not require("track.util").vault_of(buf) then return end
  local path = api.nvim_buf_get_name(buf)
  local note = { buf = buf, base = lines(buf), new = not vim.uv.fs_stat(path) }
  notes[buf] = note

  local function on(event, callback)
    api.nvim_create_autocmd(event, {
      group = group, buffer = buf, callback = callback, nested = event == "BufWritePre",
    })
  end
  on({ "BufReadPost", "BufWritePost" }, function()
    note.base, note.new, note.stale, note.warning = lines(buf), false, false, nil
  end)
  on("FileChangedShell", function()
    -- Never replace text underneath an active edit. Clean buffers are
    -- already reloaded by 'autoread' without triggering this event.
    vim.v.fcs_choice = ""
    note.stale = true
    if vim.v.fcs_reason == "deleted" then hold(note, "ファイルが削除されたため保存を保留しました") end
  end)
  on("BufWritePre", function()
    vim.b[buf].track_write_blocked = true
    if vim.v.cmdbang == 1 or prepare(buf, note) then vim.b[buf].track_write_blocked = false end
  end)
  -- interrupt() must run in Vimscript. Through vim.fn it becomes a Lua error.
  api.nvim_create_autocmd("BufWritePre", {
    group = group, buffer = buf,
    command = "if get(b:, 'track_write_blocked', 0) | call interrupt() | endif",
  })
  on("BufWipeout", function() notes[buf] = nil end)

  api.nvim_buf_create_user_command(buf, "TrackDiff", function()
    local disk = read(buf)
    if not disk then return hold(note, "ファイルを読み込めません") end
    vim.cmd("vertical new")
    vim.bo.buftype, vim.bo.bufhidden, vim.bo.swapfile = "nofile", "wipe", false
    api.nvim_buf_set_lines(0, 0, -1, true, disk)
    vim.bo.modifiable = false
    vim.cmd.diffthis()
    vim.cmd("wincmd p")
    vim.cmd.diffthis()
  end, { desc = "Compare this Track note with its saved version" })
end

api.nvim_create_autocmd("FileType", { group = group, pattern = { "markdown", "md" }, callback = attach })

local function write() vim.cmd("silent write") end

return function(buf)
  local note = notes[buf]
  if not note then return api.nvim_buf_call(buf, write) end
  if vim.bo[buf].readonly or vim.b[buf].track_editor_conflict then return false end
  -- An InsertLeave timer may fire after the user has started typing again.
  if api.nvim_get_current_buf() == buf and api.nvim_get_mode().mode:match("^[iR]") then return false end
  -- A declined write interrupts the Ex command. Keep that interruption
  -- inside the timer callback so it cannot turn into a hit-enter prompt.
  vim.b[buf].track_write_blocked = false
  local ok, err = pcall(api.nvim_buf_call, buf, write)
  if not ok and not (vim.b[buf].track_write_blocked and tostring(err):find("Keyboard interrupt", 1, true)) then
    return hold(note, tostring(err))
  end
  return ok
end
