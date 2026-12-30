-- One history per kind, shared by all editor profiles through ~/.cache/mr.
local M = {}
local uv = vim.uv
local histories = {}

-- Neovim reports the physical cwd after :cd. Remember the requested name
-- in its own scope, and stop using a link if it has been moved or retargeted.
local scopes = { global = { mr_cwd = vim.env.PWD }, tabpage = vim.t, window = vim.w, buffer = vim.b }
local function scope()
  if vim.fn.haslocaldir(-1, -1, 0) == 1 then return vim.b end
  if vim.fn.haslocaldir() == 1 then return vim.w end
  if vim.fn.haslocaldir(-1) == 1 then return vim.t end
  return scopes.global
end

function M.cwd()
  local cwd, name = vim.fn.getcwd(), scope().mr_cwd
  if name and name ~= cwd and name:sub(1, 1) == "/" then
    local dir, link = uv.fs_stat(cwd), uv.fs_stat(name)
    if dir and link and dir.dev == link.dev and dir.ino == link.ino then return name end
  end
  return cwd
end

-- :p and the buffer name can already have expanded a symlink in a parent
-- directory. Keep the spelling from <afile>, including Track's title links.
function M.absolute(path)
  if path:sub(1, 1) ~= "/" then
    path = vim.fs.abspath(path, { cwd = M.cwd() })
  end
  local name = vim.fn.simplify(path)
  return name == "/" and name or name:gsub("/$", "")
end

-- Merge just this session's pending changes with the latest on-disk history.
-- The last operation on a path wins, even before the write timer fires.
function M.list(kind)
  local history = histories[kind]
  local items, seen = {}, {}
  local limit = vim.g["mr#threshold"]
  local function add(path, deleted)
    if seen[path] or (limit > 0 and #items >= limit) then return end
    seen[path] = true
    if not deleted and uv.fs_stat(path) then
      items[#items + 1] = path
    end
  end
  for i = #history.pending, 1, -1 do
    local change = history.pending[i]
    add(change.path, change.deleted)
  end
  local stat, err, code = uv.fs_lstat(history.file)
  if stat then
    for _, path in ipairs(vim.fn.readfile(history.file)) do
      add(path)
    end
  elseif code ~= "ENOENT" then
    error(err)
  end
  return items
end

local function replace(kind)
  local history = histories[kind]
  local items = M.list(kind)
  local data = #items == 0 and "" or table.concat(items, "\n") .. "\n"
  -- Readers in other Neovim sessions should always see a complete file.
  local fd, tmp = assert(uv.fs_mkstemp(history.file .. ".XXXXXX"))
  local written, err = uv.fs_write(fd, data, 0)
  local closed, close_err = uv.fs_close(fd)
  if written == #data and closed then
    local renamed
    renamed, err = uv.fs_rename(tmp, history.file)
    if renamed then
      history.pending = {}
      return
    end
  end
  uv.fs_unlink(tmp)
  error(err or close_err or "incomplete history write")
end

-- Lock a stable inode: replacing the history file changes its inode.
-- Closing the descriptor releases the lock. Never unlink the lock file.
local try_lock
local c = uv.constants
if c.O_EXLOCK and c.O_EXLOCK ~= 0 then
  local flags = bit.bor(c.O_CREAT, c.O_RDWR, c.O_EXLOCK, c.O_NONBLOCK)
  function try_lock(path)
    return uv.fs_open(path, flags, 384) -- 0600
  end
else
  -- Linux requires a separate flock(2) after open(2).
  local ffi = require("ffi")
  ffi.cdef[[int flock(int fd, int operation);]]
  local LOCK_EX, LOCK_NB = 2, 4
  function try_lock(path)
    local fd, err, code = uv.fs_open(path, bit.bor(c.O_CREAT, c.O_RDWR), 384)
    if not fd then return nil, err, code end
    if ffi.C.flock(fd, bit.bor(LOCK_EX, LOCK_NB)) == 0 then return fd end
    err, code = uv.translate_sys_error(ffi.errno())
    assert(uv.fs_close(fd))
    return nil, err, code
  end
end

local function save(kind, deadline)
  local file = histories[kind].file
  vim.fn.mkdir(vim.fs.dirname(file), "p", 448) -- 0700
  while true do
    local fd, err, code = try_lock(file .. ".lock")
    if fd then
      local ok, failure = pcall(replace, kind)
      assert(uv.fs_close(fd))
      if not ok then error(failure, 0) end
      return true
    end
    if code ~= "EAGAIN" then error(err) end
    if not deadline then return false end
    if uv.hrtime() >= deadline then error("timed out waiting to save " .. file) end
    uv.sleep(10)
  end
end

local function flush(kind, deadline)
  local history = histories[kind]
  if history.timer then
    vim.fn.timer_stop(history.timer)
    history.timer = nil
  end
  if #history.pending == 0 then return end
  local ok, saved = pcall(save, kind, deadline)
  if not ok then
    vim.notify(kind .. ": " .. saved, vim.log.levels.WARN)
  elseif not saved then
    history.timer = vim.fn.timer_start(50, function() flush(kind) end)
  end
end

local function queue(kind, path, deleted)
  local history = histories[kind]
  table.insert(history.pending, { path = path, deleted = deleted })
  if history.timer then
    vim.fn.timer_stop(history.timer)
  end
  history.timer = vim.fn.timer_start(vim.g["mr#delay"], function()
    flush(kind)
  end)
end

function M.delete(kind, path)
  queue(kind, M.absolute(path), true)
end

function M.set_recording(kind, enabled)
  histories[kind].enabled = enabled
  if not enabled then
    flush(kind)
  end
end

local function record(kind, path)
  if histories[kind].enabled and path and not path:find("[\r\n]") and vim.fn["mr#accept"](kind, path) == 1 then
    queue(kind, path)
  end
end

local function repository(dir)
  if histories.mrr.enabled then
    record("mrr", vim.fs.root(dir, ".git"))
  end
end

local function directory(dir)
  record("mrd", dir)
  repository(dir)
end

function M.setup()
  if vim.g.loaded_mr then return end
  vim.g["mr#delay"] = vim.g["mr#delay"] or 200
  vim.g["mr#threshold"] = vim.g["mr#threshold"] or 1000
  for _, kind in ipairs({ "mru", "mrw", "mrr", "mrd" }) do
    local prefix = "mr#" .. kind .. "#"
    local filename = vim.g[prefix .. "filename"] or "~/.cache/mr/" .. kind
    vim.g[prefix .. "filename"] = filename
    if vim.g[prefix .. "predicates"] == nil then
      vim.g[prefix .. "predicates"] = {}
    end
    local disabled = vim.g["mr_" .. kind .. "_disabled"]
    histories[kind] = {
      enabled = not disabled or disabled == 0,
      file = M.absolute(vim.fn.expand(filename)),
      pending = {},
    }
  end

  local group = vim.api.nvim_create_augroup("DotfilesMR", { clear = true })
  local function on(events, callback)
    vim.api.nvim_create_autocmd(events, { group = group, callback = callback })
  end
  on({ "BufReadPost", "BufWritePost" }, function(event)
    if event.file == "" or vim.bo[event.buf].buftype ~= "" then return end
    local path = M.absolute(event.file)
    local stat = uv.fs_stat(path)
    if not stat or stat.type ~= "file" then return end
    if event.event == "BufReadPost" then
      record("mru", path)
      repository(vim.fs.dirname(path))
    else
      record("mrw", path)
    end
  end)
  on("VimEnter", function()
    directory(M.cwd())
  end)
  -- Only commit a requested directory after the change succeeds.
  local requested
  on("DirChangedPre", function(event)
    requested = M.absolute(event.file)
  end)
  on("DirChanged", function(event)
    local target = scopes[event.match]
    if target and not vim.v.event.changed_window then
      target.mr_cwd = requested ~= event.file and requested or nil
    end
    requested = nil
    directory(M.cwd())
  end)
  on("VimLeavePre", function()
    -- Timers cannot retry after exit. Bound the wait across all histories.
    local deadline = uv.hrtime() + 500 * 1e6
    for kind in pairs(histories) do
      flush(kind, deadline)
    end
  end)
  vim.g.loaded_mr = 1
end

return M
