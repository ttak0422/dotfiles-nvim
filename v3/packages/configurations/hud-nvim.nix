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
    - 背景付きの winbar で左にファイル名、リポジトリ名、ブランチ、右に行番号・列番号と表示範囲を示す12文字のバーを表示する。
    - 全行が収まる場合や幅が足りない場合はバーを省略する。
    - 左端の4文字は通常時は塗りつぶし、未保存なら `**`、読み取り専用なら `RO`、端末なら `>_` を表示する。端末では行番号・列番号とバーを省略する。
    - 狭いときはブランチ、リポジトリ名の順に省略する。診断と Git 差分は浮動 HUD に残す。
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
      local function indicator(buf, focused)
        local options = vim.bo[buf]
        if options.buftype == 'terminal' then return '%#HudTerminal# >_ ' end
        if options.modified then return '%#HudModified# ** ' end
        if options.readonly or not options.modifiable then return '%#HudReadOnly# RO ' end
        return focused and '%#HudClean#    ' or '%#HudCleanNC#    '
      end
      local function literal(text)
        return (text:gsub('%%', '%%%%'))
      end
      local track = 12
      local function scrollbar(win, buf, available)
        local total = api.nvim_buf_line_count(buf)
        if available < track + 2 + #tostring(total) + 4 then return ''' end
        local height = api.nvim_win_get_height(win)
        local offset = vim.fn.line('w0') - 1
        -- Only measure screen rows for short buffers. Never scan a long file on redraw.
        if total <= height then
          total = api.nvim_win_text_height(win, {}).all
          if total <= height then return ''' end
          local view = vim.fn.winsaveview()
          offset = api.nvim_win_text_height(win, { end_row = offset, end_vcol = 0 }).all - view.topfill
        end
        local size = math.min(track - 1, math.max(1, math.floor(track * height / total + 0.5)))
        local travel = track - size
        local progress = math.max(0, math.min(1, offset / (total - height)))
        local left = math.floor(travel * progress + 0.5)
        return '  ' .. ('━'):rep(left) .. ('█'):rep(size) .. ('━'):rep(travel - left)
      end
      function _G.DotfilesHudWinbar()
        -- %{%...%} evaluates in the source window and interprets the returned format.
        local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
        local width = api.nvim_win_get_width(win)
        local name, root = api.nvim_buf_get_name(buf), git_root(buf)
        local filename = vim.fn.fnamemodify(name, ':t')
        filename = vim.fn.strtrans(filename ~= ''' and filename or '[No Name]')
        -- Four status cells, a gap on each side of the filename and one right margin.
        local available = width - displaywidth(filename) - 7
        local ruler, scroll = "", ""
        if vim.bo[buf].buftype ~= 'terminal' then
          local cursor = api.nvim_win_get_cursor(win)
          ruler = ('%d,%d'):format(cursor[1], cursor[2] + 1)
          scroll = scrollbar(win, buf, available)
        end
        local status = vim.b[buf].gitsigns_status_dict
        local branch = status and status.head
        local repo = root and vim.fn.strtrans(vim.fs.basename(root)) or '''
        if scroll ~= ''' then available = available - track - 2 end
        local selected = fit_winbar({
          { text = repo ~= ''' and '  ' .. repo or ''' },
          { text = branch and branch ~= ''' and '  ' .. vim.fn.strtrans(branch) or ''' },
          { text = ruler, priority = 110 },
        }, function(values)
          return displaywidth(values[1] .. values[2]) + #values[3] <= available
        end)
        local focused = win == tonumber(vim.g.actual_curwin)
        local title = focused and '%#HudFilename#' or '%#HudMuted#'
        return indicator(buf, focused) .. title .. ' '
          .. '%<' .. literal(filename) .. '%#HudMuted#' .. literal(selected[1] .. selected[2])
          .. '%=' .. selected[3] .. scroll .. ' '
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
        local function color(name)
          return api.nvim_get_hl(0, { name = name, link = false, create = false })
        end
        local normal = color('Normal')
        local bg = color('NormalFloat').bg
        if not bg or bg == normal.bg then bg = color('CursorLine').bg end
        if not bg or bg == normal.bg then bg = vim.o.background == 'light' and 0xeceff1 or 0x303846 end
        api.nvim_set_hl(0, 'HudFilename', { fg = normal.fg, bg = bg, bold = true })
        local muted = color('Comment').fg or normal.fg
        local ink = normal.bg or bg
        api.nvim_set_hl(0, 'HudMuted', { fg = muted, bg = bg })
        api.nvim_set_hl(0, 'HudClean', { bg = color('Function').fg or normal.fg })
        api.nvim_set_hl(0, 'HudCleanNC', { bg = muted })
        api.nvim_set_hl(0, 'HudModified', { fg = ink, bg = color('DiagnosticWarn').fg or muted, bold = true })
        api.nvim_set_hl(0, 'HudTerminal', { fg = ink, bg = color('DiagnosticOk').fg or vim.g.terminal_color_2 or muted, bold = true })
        api.nvim_set_hl(0, 'HudReadOnly', { fg = ink, bg = color('DiagnosticInfo').fg or muted, bold = true })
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
      local function header(repository_name, filename, win)
        win = win or api.nvim_get_current_win()
        local marker = vim.bo[api.nvim_win_get_buf(win)].modified and ' ** ' or '    '
        local expected = marker .. ' ' .. filename .. (repository_name and '  ' .. repository_name or ''')
        local bar
        assert(vim.wait(2000, function()
          if vim.wo[win].winbar == ''' then return false end
          bar = bar_for(win)
          local cursor = api.nvim_win_get_cursor(win)
          local right = ('%d,%d '):format(cursor[1], cursor[2] + 1)
          local track = bar.str:match('  (%S+) $')
          if track and track:find('█', 1, true) then
            assert(vim.fn.strdisplaywidth(track) == 12)
            right = right .. ' ' .. track .. ' '
          end
          local gap = api.nvim_win_get_width(win) - vim.fn.strdisplaywidth(expected .. right)
          return bar.str == expected .. (' '):rep(gap) .. right
        end, 10), 'winbar: ' .. vim.inspect(bar) .. ', expected: ' .. expected)
        assert(bar.highlights[#bar.highlights].group == 'HudMuted', 'ruler must use muted text')
        local expected_group = win == api.nvim_get_current_win() and 'HudFilename' or 'HudMuted'
        local filename_start = 1 + #marker
        local actual_group
        for _, hl in ipairs(bar.highlights) do
          if hl.start <= filename_start then actual_group = hl.group end
        end
        assert(actual_group == expected_group, 'filename focus highlight: ' .. vim.inspect(bar.highlights))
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
        header('repository', 'Example.txt')
        for _, background in ipairs({ 'light', 'dark' }) do
          vim.o.background = background
          vim.cmd.colorscheme('sorairo')
          local bg = api.nvim_get_hl(0, { name = 'HudFilename', link = false }).bg
          assert(bg and bg ~= api.nvim_get_hl(0, { name = 'Normal', link = false }).bg)
          assert(api.nvim_get_hl(0, { name = 'HudMuted', link = false }).bg == bg)
          local inactive_bg = api.nvim_get_hl(0, { name = 'HudCleanNC' }).bg
          assert(inactive_bg == api.nvim_get_hl(0, { name = 'HudMuted' }).fg)
          assert(inactive_bg ~= api.nvim_get_hl(0, { name = 'HudClean' }).bg)
          for _, name in ipairs({ 'HudClean', 'HudCleanNC', 'HudModified', 'HudReadOnly', 'HudTerminal' }) do
            local badge = api.nvim_get_hl(0, { name = name, link = false })
            assert(badge.bg and badge.bg ~= bg and badge.fg ~= badge.bg, name)
          end
          header('repository', 'Example.txt')
        end
        api.nvim_buf_set_lines(0, 0, 1, false, { 'changed' })
        api.nvim_exec_autocmds('OptionSet', { pattern = 'modified' })
        header('repository', 'Example.txt')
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
        header('repository  hud-test', 'Example.txt', source)
        header('repository  hud-test', 'Example.txt')
        local split = api.nvim_get_current_win()
        assert(bar_for(source).highlights[1].group == 'HudCleanNC')
        api.nvim_set_current_win(source)
        assert(bar_for(source).highlights[1].group == 'HudClean')
        assert(bar_for(split).highlights[1].group == 'HudCleanNC')
        api.nvim_set_current_win(split)
        local clean = bar_for(0).str
        local function check_indicator(text, group)
          local bar = bar_for(0)
          assert(bar.str == text .. clean:sub(5), 'Indicator shifted the winbar')
          assert(bar.highlights[1].group == group, vim.inspect(bar.highlights))
        end
        check_indicator('    ', 'HudClean')
        vim.bo.readonly = true
        check_indicator(' RO ', 'HudReadOnly')
        vim.bo.modified = true
        check_indicator(' ** ', 'HudModified')
        vim.bo.modified, vim.bo.readonly = false, false
        vim.bo.modifiable = false
        check_indicator(' RO ', 'HudReadOnly')
        vim.bo.modifiable = true
        check_indicator('    ', 'HudClean')
        resized(34)
        header('repository', 'Example.txt')
        resized(22)
        header(nil, 'Example.txt')
        vim.cmd.only()
        api.nvim_exec_autocmds('WinResized', {})
        diagnostics(false)
        status({})
        api.nvim_buf_set_name(0, repository .. '/Renamed.txt')
        api.nvim_exec_autocmds('BufFilePost', {})
        header('repository', 'Renamed.txt')
        edit(repository .. '/日本語/例.txt')
        header('repository', '例.txt')
        edit(repository .. '/src/main/java/org/example/Example.java')
        vim.bo.filetype = 'java'
        header('repository', 'Example.java')

        vim.fn.mkdir(plain, 'p')
        vim.cmd.cd(vim.fn.fnameescape(plain))
        edit(plain .. '/notes/Notes.txt')
        vim.cmd.cd(vim.fn.fnameescape(plain .. '/notes'))
        header(nil, 'Notes.txt')
        vim.cmd.cd(vim.fn.fnameescape(repository))
        header(nil, 'Notes.txt')
        vim.cmd.cd(vim.fn.fnameescape(plain))
        local directory = 'directory-that-does-not-fit'
        edit(plain .. '/' .. directory .. '/Clipped.txt')
        header(nil, 'Clipped.txt')
        vim.cmd.vsplit()
        resized(22)
        header(nil, 'Clipped.txt')
        vim.cmd.only()
        api.nvim_exec_autocmds('WinResized', {})

        -- The ruler stays immediately to the left of the fixed track.
        edit(plain .. '/x')
        header(nil, 'x')
        vim.cmd.split()
        api.nvim_win_set_height(0, 10)
        vim.wo.scrolloff = 0
        local function scroll_to(line, command)
          api.nvim_win_set_cursor(0, { line, 0 })
          vim.cmd('normal! ' .. command)
          vim.cmd('redraw!')
          header(nil, 'x')
          return bar_for(0).str
        end
        assert(vim.endswith(scroll_to(1, 'zt'), '1,1  ██━━━━━━━━━━ '))
        assert(vim.endswith(scroll_to(50, 'zb'), '50,1  ━━━━━━━━━━██ '))
        scroll_to(20, 'zz')
        local scans = root_calls
        for _, column in ipairs({ 9, 10, 99, 100, 10, 1 }) do
          api.nvim_win_set_cursor(0, { 20, column - 1 })
          header(nil, 'x')
          local text = bar_for(0).str
          assert(vim.endswith(text, '20,' .. column .. '  ━━━━██━━━━━━ '), text)
        end
        assert(root_calls == scans, 'cursor movement must not repeat Git root discovery')
        api.nvim_buf_set_lines(0, 6, -1, false, {})
        vim.cmd('normal! Gzt')
        vim.cmd('redraw!')
        assert(vim.fn.line('w0') > 1 and not bar_for(0).str:find('█', 1, true))
        local extra = {}
        for i = 1, 8 do extra[i] = { { 'extra' } } end
        api.nvim_buf_set_extmark(0, ns, 1, 0, { virt_lines = extra })
        vim.cmd('normal! ggzt')
        vim.cmd('redraw!')
        assert(bar_for(0).str:find('█', 1, true), 'virtual lines must count toward overflow')
        vim.bo.modified = false
        vim.cmd.only()
        vim.cmd.enew()
        vim.cmd('redraw!')
        assert(not bar_for(0).str:find('█', 1, true))
        api.nvim_buf_set_lines(0, 0, -1, false, content)
        vim.bo.modified = false
        api.nvim_win_set_cursor(0, { 20, 0 })
        api.nvim_exec_autocmds('CursorMoved', {})
        header(nil, '[No Name]')
        vim.bo.buftype = 'nofile'
        hud.refresh()
        assert(vim.wait(2000, function() return rows() == nil and vim.wo.winbar == ''' end, 10), 'special buffer must stay hidden')
        vim.cmd.enew()
        local channel = api.nvim_open_term(0, {})
        api.nvim_chan_send(channel, ('output\r\n'):rep(api.nvim_win_get_height(0) + 20))
        assert(vim.wait(2000, function() return api.nvim_buf_line_count(0) > api.nvim_win_get_height(0) end))
        hud.refresh()
        assert(vim.wait(2000, function()
          local bar = bar_for(0)
          return bar.str:sub(1, 5) == ' >_  ' and bar.highlights[1].group == 'HudTerminal'
        end, 10), 'terminal must have its own four-cell indicator')
        assert(not bar_for(0).str:find('█', 1, true), 'terminal must hide the scrollbar')
        assert(not bar_for(0).str:find('%d+,%d+'), 'terminal must hide the ruler')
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
