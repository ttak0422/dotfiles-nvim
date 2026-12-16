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
  doc = ''
    # hud.nvim

    ## 概要
    複数行の情報表示を部品から組み立てる HUD。

    ## 主な機能
    - 文字列・関数・入れ子の部品で行を構成する。
    - ファイル名と相対ディレクトリ、ruler、リポジトリとブランチを winbar に表示する。診断と Git 差分は浮動 HUD に残す。
    - ruler は以前の `%4d,%-3d` 形式を使い、カラムの桁数が変わっても 3 桁までは表示幅を保つ。
    - イベント単位の更新キャッシュ、幅不足時の優先度、カーソルとの重なり回避を扱う。

    ## 使い方
    `require("hud").setup({ lines = ... })` で設定する。`hide()` / `show()` は一時表示、`disable()` / `enable()` は更新の停止・再開、`refresh()` は再評価を行う。

    ## 要件
    Neovim 0.10 以上。

    ## 出典
    [固定バージョンの README](https://github.com/ttak0422/hud.nvim/blob/a1149f48fd37f6d5eadc8244b60929b253e05b8a/README.md)
  '';

  plugin = sources.hud-nvim;
  config = luaConfig (
    # lua
    ''
      local hud = require('hud')
      local fit_winbar = require('hud.winbar').fit
      local api = vim.api
      local ignored_buftypes = { nofile = true, prompt = true, help = true, quickfix = true }
      local maven_prefixes = {
        java = { 'src/main/java/', 'src/test/java/' },
        kotlin = { 'src/main/kotlin/', 'src/test/kotlin/' },
        scala = { 'src/main/scala/', 'src/test/scala/' },
      }
      local git_roots = {}
      -- Share the cached root across the HUD and native winbar.
      local function git_root(buf)
        local name = api.nvim_buf_get_name(buf)
        local cached = git_roots[buf]
        if not cached or cached.name ~= name then
          cached = {
            name = name,
            root = name ~= ''' and vim.bo[buf].buftype == '''
              and not name:match('^%w+://') and vim.fs.root(name, { '.git' }) or false,
          }
          git_roots[buf] = cached
        end
        return cached.root
      end
      local displaywidth = vim.fn.strdisplaywidth
      local function literal(text)
        return (text:gsub('%%', '%%%%'))
      end
      local function relative_path(buf, name, root)
        local relative = root and name:sub(#root + 2) or vim.fn.fnamemodify(name, ':.')
        local path = vim.fn.fnamemodify(relative, ':h')
        for _, prefix in ipairs(maven_prefixes[vim.bo[buf].filetype] or {}) do
          if vim.startswith(path, prefix) then path = path:sub(#prefix + 1) end
        end
        return path ~= ''' and path or '.'
      end
      function _G.DotfilesHudWinbar()
        -- %{%...%} evaluates in the source window and interprets the returned format.
        local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
        local width = api.nvim_win_get_width(win)
        local name, root = api.nvim_buf_get_name(buf), git_root(buf)
        local filename = vim.fn.fnamemodify(name, ':t')
        filename = vim.fn.strtrans(filename ~= ''' and filename or '[No Name]')
        local marker = vim.bo[buf].modified and ' ' or '''
        local cursor = api.nvim_win_get_cursor(win)
        local ruler = ('%4d,%-3d'):format(cursor[1], cursor[2] + 1)
        local path = relative_path(buf, name, root)
        local repo = root and vim.fn.strtrans(vim.fn.fnamemodify(root, ':t')) or '''
        local status = vim.b[buf].gitsigns_status_dict
        local branch = status and status.head
        local right = branch and branch ~= ''' and
          (repo .. (repo == ''' and ' ' or '  ') .. vim.fn.strtrans(branch)) or repo
        local function positions(values)
          local left_width = 1 + displaywidth(values[1] .. values[2])
          local right_width = 1 + displaywidth(values[4])
          local mid_width = displaywidth(values[3])
          local start = math.floor((width - mid_width) / 2)
          return left_width, start, start + mid_width, right_width
        end
        local selected = fit_winbar({
          { text = marker .. filename },
          { text = ' ' .. vim.fn.strtrans(path), short = ' ' .. vim.fn.strtrans(vim.fn.pathshorten(path)),
            priority = 90 },
          { text = ruler },
          { text = right },
        }, function(values)
          local left_width, start, after, right_width = positions(values)
          if values[3] == ''' then return left_width + right_width <= width end
          return left_width < start and after + right_width < width
        end)
        local _, shown_path, middle, git = unpack(selected)
        local focused = win == tonumber(vim.g.actual_curwin)
        local filename_hl = '%#' .. (focused and 'Title' or 'WinBarNC') .. '#'
        local left = ' ' .. (marker ~= ''' and '%#DiagnosticWarn#' .. marker or ''')
          .. filename_hl .. literal(filename)
        if shown_path ~= ''' then left = left .. '%#HudPath#' .. literal(shown_path) end
        local base = focused and 'WinBar' or 'WinBarNC'
        local normal = '%#' .. base .. '#'
        local left_width, start, after, right_width = positions(selected)
        if middle == ''' then
          if left_width + right_width > width then
            return filename_hl .. ' %<' .. literal(filename) .. normal .. '%= '
          end
          return left .. normal .. '%=' .. literal(git) .. ' '
        end
        return left .. normal .. (' '):rep(start - left_width)
          .. middle .. (' '):rep(width - after - right_width) .. literal(git) .. ' '
      end
      local diagnostics = {
        update = { 'DiagnosticChanged' },
        provider = function(ctx)
          local counts = vim.diagnostic.count(ctx.buf)
          local result = { ' ' }
          for _, item in ipairs({ { 1, '  ', 'DiagnosticError' }, { 2, '  ', 'DiagnosticWarn' } }) do
            local count = counts[item[1]] or 0
            if count > 0 then
              result[#result + 1] = { provider = item[2] .. count, hl = item[3] }
            end
          end
          return #result > 1 and result or nil
        end,
      }
      local git_diff = {
        update = { 'User', 'BufEnter' },
        provider = function(ctx)
          local status = vim.b[ctx.buf].gitsigns_status_dict or {}
          local result = { ' ' }
          for _, item in ipairs({
            { 'added', '  ', 'HudGitAdded' },
            { 'changed', '  ', 'HudGitChanged' },
            { 'removed', '  ', 'HudGitRemoved' },
          }) do
            local count = status[item[1]] or 0
            if count > 0 then
              result[#result + 1] = { provider = item[2] .. count, hl = item[3] }
            end
          end
          return #result > 1 and result or nil
        end,
      }
      local active = { { diagnostics, git_diff } }
      local inactive = {}
      local group = api.nvim_create_augroup('hud-config', { clear = true })
      local function highlights()
        local path = api.nvim_get_hl(0, { name = 'TelescopeResultsComment', link = false, create = false })
        api.nvim_set_hl(0, 'HudPath', { link = path.fg and 'TelescopeResultsComment' or 'Comment' })
        for _, item in ipairs({ { 'Added', 10 }, { 'Changed', 12 }, { 'Removed', 9 } }) do
          api.nvim_set_hl(0, 'HudGit' .. item[1], { fg = vim.g['terminal_color_' .. item[2]], bold = true })
        end
      end
      highlights()
      api.nvim_create_autocmd('ColorScheme', { group = group, callback = highlights })
      api.nvim_create_autocmd('User', { group = group, pattern = 'GitSignsUpdate', callback = function()
        vim.cmd.redrawstatus()
      end })
      -- These events are outside hud.nvim's supported component dependencies.
      api.nvim_create_autocmd({ 'BufFilePost', 'DirChanged', 'BufWipeout' }, {
        group = group,
        callback = function(event)
          if event.event == 'DirChanged' then
            git_roots = {}
          else
            git_roots[event.buf] = nil
          end
          hud.refresh()
        end,
      })
      hud.setup({
        position = { col = 1 },
        winbar = [[%{%v:lua.DotfilesHudWinbar()%}]],
        hl = 'WinBar',
        inactive_hl = 'WinBarNC',
        filter = function(ctx)
          local ft = vim.bo[ctx.buf].filetype
          return not vim.w[ctx.win].dotfiles_startup_banner
            and not ignored_buftypes[vim.bo[ctx.buf].buftype]
            and not vim.wo[ctx.win].previewwindow
            and not vim.startswith(ft, 'git')
            and ft ~= 'Trouble'
            and ft ~= 'skk-terminal-input'
        end,
        lines_update = { 'WinEnter', 'WinLeave' },
        lines = function(ctx)
          return ctx.focused and active or inactive
        end,
      })
    ''
  );
  tests.hud-path = luaCheck {
    name = "hud-path";
    ui = true;
    script = ''
      local api, hud = vim.api, require('hud')
      local base, cwd = vim.fn.tempname(), vim.fn.getcwd()
      local repository, plain = base .. '/repository', base .. '/plain'
      local find_root, root_calls = vim.fs.root, 0
      local ns = api.nvim_create_namespace('hud-layout-test')
      -- Keep unrelated ancestor markers outside the test fixture out of non-Git cases.
      vim.fs.root = function(...)
        root_calls = root_calls + 1
        local root = find_root(...)
        return root and vim.startswith(root, base .. '/') and root or nil
      end
      local content = {}
      for line = 1, 50 do content[line] = string.rep('x', 120) end
      local function rows(win)
        for _, candidate in ipairs(api.nvim_list_wins()) do
          local buf = api.nvim_win_get_buf(candidate)
          if vim.b[buf].hud_source_win == (win or api.nvim_get_current_win()) then
            return api.nvim_buf_get_lines(buf, 0, -1, false), candidate
          end
        end
      end
      local function expect(expected, win)
        assert(vim.wait(2000, function()
          local lines, float = rows(win)
          return lines and vim.deep_equal(vim.tbl_map(vim.trim, lines), expected)
            and api.nvim_win_get_config(float).height == #expected
        end, 10), 'HUD rows: ' .. vim.inspect((rows(win))) .. ', expected: ' .. vim.inspect(expected))
      end
      local function bar_for(win)
        return api.nvim_eval_statusline(vim.wo[win].winbar, { winid = win, use_winbar = true, highlights = true })
      end
      local function header(repository_name, directory, filename, win)
        win = win or api.nvim_get_current_win()
        local expected = ' ' .. filename .. (directory and ' ' .. directory or ''')
        local bar
        assert(vim.wait(2000, function()
          if vim.wo[win].winbar == ''' then return false end
          bar = bar_for(win)
          if bar.str:sub(1, #expected) ~= expected or bar.str:sub(-1) ~= ' ' then return false end
          return not repository_name or bar.str:sub(-#repository_name - 1) == repository_name .. ' '
        end, 10), 'winbar: ' .. vim.inspect(bar) .. ', expected: ' .. expected)
        local expected_group = win == api.nvim_get_current_win() and 'Title' or 'WinBarNC'
        local filename_start = vim.startswith(filename, ' ') and 1 + #' ' or 1
        local actual_group
        for _, hl in ipairs(bar.highlights) do
          if hl.start <= filename_start then actual_group = hl.group end
        end
        assert(actual_group == expected_group, 'filename focus highlight: ' .. vim.inspect(bar.highlights))
        if directory then
          assert(vim.iter(bar.highlights):any(function(hl)
            return hl.group == 'HudPath' and hl.start == 1 + #filename
          end), 'relative directory needs its own highlight')
        else
          assert(not vim.iter(bar.highlights):any(function(hl) return hl.group == 'HudPath' end),
            'relative path should be omitted')
        end
      end
      local function status(value)
        vim.b.gitsigns_status_dict = value
        api.nvim_exec_autocmds('User', { pattern = 'GitSignsUpdate' })
      end
      local function diagnostics(enabled)
        local items = enabled and {
          { lnum = 0, col = 0, severity = vim.diagnostic.severity.ERROR, message = 'error' },
          { lnum = 0, col = 0, severity = vim.diagnostic.severity.WARN, message = 'warning' },
        } or {}
        vim.diagnostic.set(ns, 0, items, { virtual_text = false, signs = false, underline = false })
      end
      local function edit(name)
        vim.fn.mkdir(vim.fn.fnamemodify(name, ':h'), 'p')
        vim.fn.writefile(content, name)
        vim.cmd.edit(vim.fn.fnameescape(name))
        vim.bo.filetype = 'text'
        api.nvim_win_set_cursor(0, { 20, 0 })
        api.nvim_exec_autocmds('CursorMoved', {})
      end
      local function resized(width)
        api.nvim_win_set_width(0, width)
        api.nvim_exec_autocmds('WinResized', {})
      end
      local ok, err = xpcall(function()
        assert(#api.nvim_get_autocmds({ group = 'hud-config' }) > 0, 'profile must configure HUD')
        vim.o.winminwidth, vim.o.winwidth = 1, 1
        vim.wo.number, vim.wo.relativenumber, vim.wo.wrap = false, false, false
        vim.wo.signcolumn, vim.wo.foldcolumn, vim.wo.winbar = 'no', '0', '''
        vim.fn.mkdir(repository, 'p')
        local result = vim.system({ '${pkgs.git}/bin/git', '-C', repository, 'init', '--quiet' }, { text = true }):wait()
        assert(result.code == 0, result.stderr)
        edit(repository .. '/src/example/Example.txt')
        header('repository', 'src/example', 'Example.txt')
        -- Follow the theme's muted-path role when present; Comment is visible without Telescope.
        api.nvim_set_hl(0, 'TelescopeResultsComment', {})
        api.nvim_exec_autocmds('ColorScheme', {})
        assert(api.nvim_get_hl(0, { name = 'HudPath' }).link == 'Comment')
        assert(api.nvim_get_hl(0, { name = 'HudPath', link = false }).fg)
        api.nvim_set_hl(0, 'TelescopeResultsComment', { fg = '#567890' })
        api.nvim_exec_autocmds('ColorScheme', {})
        assert(api.nvim_get_hl(0, { name = 'HudPath' }).link == 'TelescopeResultsComment')
        assert(api.nvim_get_hl(0, { name = 'HudPath', link = false }).fg == 0x567890)
        header('repository', 'src/example', 'Example.txt')
        for _, background in ipairs({ 'light', 'dark' }) do
          vim.o.background = background
          vim.cmd.colorscheme('sorairo')
          assert(api.nvim_get_hl(0, { name = 'HudPath', link = false }).fg)
          header('repository', 'src/example', 'Example.txt')
        end
        api.nvim_buf_set_lines(0, 0, 1, false, { 'changed' })
        api.nvim_exec_autocmds('OptionSet', { pattern = 'modified' })
        header('repository', 'src/example', ' Example.txt')
        vim.bo.modified = false
        api.nvim_exec_autocmds('OptionSet', { pattern = 'modified' })
        status({ head = 'hud-test', added = 2, changed = 3, removed = 4 })
        diagnostics(true)
        expect({ ' 1  1   2  3  4' })
        diagnostics(false)
        expect({ ' 2  3  4' })
        status({ head = 'hud-next' })
        diagnostics(true)
        expect({ ' 1  1' })
        diagnostics(false)
        assert(vim.wait(2000, function() return rows() == nil end, 10))
        -- Restore both providers and verify they share one row after repeated updates.
        diagnostics(true)
        status({ head = 'hud-test', changed = 1 })
        expect({ ' 1  1   1' })
        local source = api.nvim_get_current_win()
        vim.cmd.vsplit()
        resized(80)
        expect({ ' 1  1   1' })
        assert(vim.wait(2000, function() return rows(source) == nil end, 10))
        header('repository  hud-test', 'src/example', 'Example.txt', source)
        header('repository  hud-test', 'src/example', 'Example.txt')
        resized(54)
        header('repository  hud-test', 's/example', 'Example.txt')
        resized(18)
        header(nil, nil, 'Example.txt')
        vim.cmd.only()
        api.nvim_exec_autocmds('WinResized', {})
        diagnostics(false)
        status({})
        api.nvim_buf_set_name(0, repository .. '/Renamed.txt')
        api.nvim_exec_autocmds('BufFilePost', {})
        header('repository', '.', 'Renamed.txt')
        edit(repository .. '/日本語/例.txt')
        header('repository', '日本語', '例.txt')
        edit(repository .. '/src/main/java/org/example/Example.java')
        vim.bo.filetype = 'java'
        header('repository', 'org/example', 'Example.java')

        vim.fn.mkdir(plain, 'p')
        vim.cmd.cd(vim.fn.fnameescape(plain))
        edit(plain .. '/notes/Notes.txt')
        vim.cmd.cd(vim.fn.fnameescape(plain .. '/notes'))
        header(nil, '.', 'Notes.txt')
        vim.cmd.cd(vim.fn.fnameescape(repository))
        header(nil, plain .. '/notes', 'Notes.txt')
        vim.cmd.cd(vim.fn.fnameescape(plain))
        local directory = 'directory-that-does-not-fit'
        edit(plain .. '/' .. directory .. '/Clipped.txt')
        header(nil, directory, 'Clipped.txt')
        vim.cmd.vsplit()
        resized(18)
        header(nil, nil, 'Clipped.txt')
        vim.cmd.only()
        api.nvim_exec_autocmds('WinResized', {})

        -- Verify true centering even when the left and right text differ in length.
        edit(plain .. '/x')
        header(nil, '.', 'x')
        local scans = root_calls
        for _, column in ipairs({ 9, 10, 99, 100, 10, 1 }) do
          api.nvim_win_set_cursor(0, { 20, column - 1 })
          local formatted = ('%4d,%-3d'):format(20, column)
          local win = api.nvim_get_current_win()
          local start = math.floor((api.nvim_win_get_width(win) - #formatted) / 2) + 1
          assert(bar_for(win).str:sub(start, start + #formatted - 1) == formatted, 'ruler is not centered')
        end
        assert(root_calls == scans, 'cursor movement must not repeat Git root discovery')
        vim.cmd.enew()
        api.nvim_buf_set_lines(0, 0, -1, false, content)
        vim.bo.modified = false
        api.nvim_win_set_cursor(0, { 20, 0 })
        api.nvim_exec_autocmds('CursorMoved', {})
        header(nil, '.', '[No Name]')
        vim.bo.buftype = 'nofile'
        hud.refresh()
        assert(vim.wait(2000, function() return rows() == nil and vim.wo.winbar == ''' end, 10), 'special buffer must stay hidden')
      end, debug.traceback)
      hud.disable()
      vim.diagnostic.reset(ns)
      vim.fs.root = find_root
      vim.cmd.cd(vim.fn.fnameescape(cwd))
      vim.fn.delete(base, 'rf')
      assert(ok, err)
    '';
  };
}
