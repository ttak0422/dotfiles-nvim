{
  pkgs,
  lib,
  sources,
  definitions,
  luaConfig,
  luaCheck,
  inputs',
}:
with sources;
{
  extraPackages = with pkgs; [
    pkgs.gitu
  ];
  config = luaConfig (
    # lua
    ''
      local group = vim.api.nvim_create_augroup("ttak-gitu", { clear = true })
      local sessions = {}
      -- The child keeps its editor endpoint across detach/reattach. Do not
      -- automatically attach an old instance's session with a stale endpoint.
      local instance = table.concat({ vim.v.servername, vim.fn.getpid(), vim.uv.hrtime() }, ":")

      local function worktree()
        local result = vim.system(
          { "git", "rev-parse", "--show-toplevel" },
          { cwd = vim.fn.getcwd(), text = true, timeout = 2000 }
        ):wait()
        if result.code ~= 0 then
          return nil
        end
        local path = (result.stdout or ""):gsub("\n$", "")
        return vim.uv.fs_realpath(path)
      end

      local function split_if_single_window()
        local count = 0
        for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
          if vim.api.nvim_win_get_config(win).relative == "" then
            count = count + 1
          end
        end
        if count == 1 then
          vim.cmd(vim.o.columns / vim.o.lines > 2.5 and "vsplit" or "split")
          return true
        end
        return false
      end

      local function with_editor_origin(win, callback)
        local origin = {
          NVIM_EDITOR_ADDR = vim.v.servername,
          NVIM_EDITOR_WIN = tostring(win),
          NVIM_EDITOR_BUF = "",
          NVIM_EDITOR_USE_ORIGIN = "1",
        }
        local saved = {}
        for key, value in pairs(origin) do
          saved[key] = vim.env[key]
          vim.env[key] = value
        end
        local ok, err = pcall(callback)
        for key in pairs(origin) do
          vim.env[key] = saved[key]
        end
        return ok, err
      end

      local terminal_window_options = {
        "number", "relativenumber", "signcolumn", "foldcolumn", "statuscolumn", "wrap",
      }

      local function prepare_window()
        local split = split_if_single_window()
        local win = vim.api.nvim_get_current_win()
        local presentation = { win = win, split = split }
        if not split then
          presentation.buf = vim.api.nvim_win_get_buf(win)
          presentation.view = vim.fn.winsaveview()
          presentation.options = {}
          for _, name in ipairs(terminal_window_options) do
            presentation.options[name] = vim.api.nvim_get_option_value(name, { win = win, scope = "local" })
          end
        end
        return presentation
      end

      local function restore_window(presentation, terminal)
        local win = presentation.win
        if not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_buf(win) ~= terminal then
          return
        end
        if presentation.split then
          pcall(vim.api.nvim_win_close, win, true)
          return
        end
        local buf = presentation.buf
        local has_original = vim.api.nvim_buf_is_valid(buf)
        if not has_original then
          buf = vim.api.nvim_create_buf(true, false)
        end
        vim.api.nvim_win_set_buf(win, buf)
        if not vim.api.nvim_win_is_valid(win) or vim.api.nvim_win_get_buf(win) ~= buf then
          return
        end
        for name, value in pairs(presentation.options) do
          vim.api.nvim_set_option_value(name, value, { win = win, scope = "local" })
        end
        if has_original then
          vim.api.nvim_win_call(win, function()
            vim.fn.winrestview(presentation.view)
          end)
        end
      end

      local function gitu()
        local root = worktree()
        if not root then
          vim.notify("Gitu requires a Git working tree", vim.log.levels.WARN)
          return
        end
        local ok, pterm = pcall(require, "pterm")
        if not ok then
          vim.notify("Gitu could not load pterm: " .. tostring(pterm), vim.log.levels.ERROR)
          return
        end
        local name = "gitu-" .. vim.fn.sha256(instance .. "\001" .. root):sub(1, 24)
        local entry = sessions[name]
        if entry and entry.buf and vim.api.nvim_buf_is_valid(entry.buf) and pterm.is_connected(name) then
          local wins = vim.fn.win_findbuf(entry.buf)
          if #wins > 0 then
            vim.api.nvim_set_current_win(wins[1])
          else
            entry.presentation = prepare_window()
            vim.api.nvim_win_set_buf(entry.presentation.win, entry.buf)
          end
          vim.cmd.startinsert()
          return
        end

        if not entry and vim.tbl_contains(pterm.list(), name) then
          vim.notify("Gitu session name already in use; refusing to take ownership", vim.log.levels.ERROR)
          return
        end
        local presentation = prepare_window()
        local opened, err = with_editor_origin(presentation.win, function()
          -- Launch the TUI itself; quitting it ends the managed PTY.
          pterm.open(name, { name, "gitu" })
        end)
        local buf = vim.api.nvim_win_is_valid(presentation.win) and vim.api.nvim_win_get_buf(presentation.win)
        if not opened or not pterm.is_connected(name) or not buf or vim.api.nvim_buf_get_name(buf) ~= "pterm://" .. name then
          if buf then
            restore_window(presentation, buf)
          end
          vim.notify("Gitu could not start pterm" .. (err and ": " .. tostring(err) or ""), vim.log.levels.ERROR)
          return
        end

        -- This is a dedicated direct Gitu child, even before the first daemon
        -- foreground sample. Never infer this from a pterm buffer name alone.
        vim.b[buf].gitu_pterm_session = name
        entry = { buf = buf, presentation = presentation }
        sessions[name] = entry
        vim.api.nvim_create_autocmd("TermClose", {
          group = group,
          buffer = buf,
          once = true,
          callback = function()
            -- The bridge can end while the daemon is still alive. Keep
            -- instance ownership so GituClear can also stop detached sessions.
            entry.buf = nil
            -- Move the terminal out of the reused window before pterm deletes
            -- its buffer; Neovim otherwise closes that window with the buffer.
            restore_window(entry.presentation, buf)
          end,
        })
      end

      vim.api.nvim_create_user_command("Gitu", gitu, {})
      vim.api.nvim_create_user_command("GituClear", function()
        local pterm = package.loaded.pterm
        if type(pterm) ~= "table" then
          return
        end
        local live = pterm.list()
        local function has_children(name)
          return vim.iter(live):any(function(other)
            return vim.startswith(other, name .. "/")
          end)
        end
        for name, entry in pairs(sessions) do
          if not vim.tbl_contains(live, name) then
            if entry.buf and pterm.is_connected(name) then
              vim.notify("Gitu session not ready; retry GituClear or quit Gitu", vim.log.levels.WARN)
            else
              sessions[name] = nil
            end
          elseif has_children(name) then
            vim.notify("GituClear will not kill a session with descendants: " .. name, vim.log.levels.WARN)
          else
            -- The instance created this exact private leaf. Never kill a
            -- namespace, a discovered session, or a leaf with children.
            pterm.kill(name)
            if not vim.tbl_contains(pterm.list(), name) then
              sessions[name] = nil
            end
          end
        end
      end, { desc = "Stop only this Neovim's dedicated Gitu sessions" })
    ''
  );
  tests.gitu-window-lifecycle = luaCheck {
    name = "gitu-window-lifecycle";
    ui = true;
    script = builtins.readFile ../checks/gitu-window-lifecycle.lua;
  };
}
