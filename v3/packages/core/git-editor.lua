local M = {}

local function decode(hex)
  return (hex:gsub("..", function(pair)
    return string.char(tonumber(pair, 16))
  end))
end

local function matches(buf, path)
  local actual = vim.uv.fs_realpath(vim.api.nvim_buf_get_name(buf))
  return actual ~= nil and actual == vim.uv.fs_realpath(path)
end

function M.open(hex)
  local path = decode(hex)
  local win = vim.api.nvim_get_current_win()
  local origin = vim.api.nvim_win_get_buf(win)
  assert(vim.env.NVIM_V3_GIT_EDITOR == "nvr", "host did not opt in to the nvr Git editor")
  assert(vim.api.nvim_win_get_config(win).relative == "", "Git editor requires a normal window")
  assert(vim.bo[origin].buftype == "terminal", "focus the originating terminal before launching the Git editor")

  local draft = vim.fn.bufadd(path)
  vim.bo[draft].swapfile = false
  vim.fn.bufload(draft)
  local old_hidden = vim.bo[origin].bufhidden
  vim.bo[origin].bufhidden = "hide"
  local ok, err = pcall(vim.api.nvim_win_set_buf, win, draft)
  vim.bo[origin].bufhidden = old_hidden
  if not ok then
    vim.api.nvim_buf_delete(draft, { force = true })
    error(err)
  end
  vim.b[draft].v3_git_editor_origin = { win = win, buf = origin }
end

function M.attach(hex)
  local path = decode(hex)
  local draft = vim.api.nvim_get_current_buf()
  assert(matches(draft, path), "nvr did not open the Git editor draft")
  local origin = assert(vim.b[draft].v3_git_editor_origin, "not a managed Git editor draft")
  local clients = vim.b[draft].nvr
  assert(type(clients) == "table" and #clients == 1, "expected exactly one waiting nvr client")
  local client = clients[1]
  local marker = vim.fs.dirname(path) .. "/.accepted"
  vim.bo[draft].bufhidden = "wipe"

  local function return_to_terminal()
    if vim.api.nvim_win_is_valid(origin.win)
      and vim.api.nvim_win_get_buf(origin.win) == draft
      and vim.api.nvim_buf_is_valid(origin.buf)
    then
      vim.api.nvim_win_set_buf(origin.win, origin.buf)
    end
    if vim.api.nvim_buf_is_valid(draft) then
      vim.api.nvim_buf_delete(draft, { force = true })
    end
  end

  vim.api.nvim_buf_create_user_command(draft, "GitEditorAccept", function()
    assert(matches(draft, path), "the Git editor draft was renamed")
    vim.api.nvim_buf_call(draft, function()
      vim.cmd.write()
    end)
    assert(vim.fn.writefile({}, marker) == 0, "could not record acceptance")
    local ok, err = pcall(return_to_terminal)
    if not ok then
      vim.uv.fs_unlink(marker)
      error(err)
    end
  end, {})

  vim.api.nvim_buf_create_user_command(draft, "GitEditorAbort", function()
    -- An explicit abort discards edits; otherwise Neovim may reject the
    -- window switch with E37 before the draft can be deleted.
    vim.bo[draft].modified = false
    -- Send the nonzero result before BufDelete can report normal completion.
    vim.rpcnotify(client, "Exit", 1)
    return_to_terminal()
  end, {})

  -- Keep the parent open for familiar commands in this buffer only.
  vim.keymap.set("c", "<CR>", function()
    if vim.fn.getcmdtype() == ":" then
      local line = vim.trim(vim.fn.getcmdline())
      if line == "wq" or line == "x" or line == "xit" then
        return "<C-u>GitEditorAccept<CR>"
      end
      local quit = line == "q" or line == "quit"
      if line == "cq" or line == "cq!" or line == "cquit" or line == "cquit!"
        or line == "q!" or line == "quit!" or (quit and not vim.bo[draft].modified)
      then
        return "<C-u>GitEditorAbort<CR>"
      end
      if quit then
        return "<C-u>echoerr 'Unsaved Git editor draft; use :wq or :cq'<CR>"
      end
    end
    return "<CR>"
  end, { buffer = draft, expr = true })
end

return M
