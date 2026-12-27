{
  pkgs,
  lib,
  sources,
  definitions,
  luaConfig,
  luaCheck,
}:
with sources;
let
  # Track v1 retired project timelines. Its note timeline has a different API.
  hasAgentTimeline = builtins.pathExists "${sources.track.src}/lua/track/agent_timeline.lua";
in
{
  plugin = sources.komado-nvim;
  lazy = true;
  onCommands = [
    "KomadoToggle"
    "KomadoMimori"
    "PomodoroStart"
    "PomodoroStop"
    "PomodoroPause"
    "PomodoroSkip"
    "PomodoroReset"
  ] ++ lib.optional hasAgentTimeline "KomadoTimeline";
  onModules = [ "komado" ];
  doc = ''
    # komado.nvim

    ## 概要
    Lua のコンポーネントツリーで内容と操作を定義する Neovim のサイドバー。

    ## 主な機能
    - テキスト・ハイライト・行アクションの宣言的な組み立て。
    - タブをまたいで表示する左右独立のパネル。
    - `window.sticky = true` で左右の高さを保ち、quickfix を編集領域の下に表示する。

    ## 使い方
    - `Ctrl-o` / `:KomadoToggle` で左の作業パネルを開閉する。
    - `:KomadoMimori` で左の `Agent Status` に移動する。Enter で選択した会話を右に開く。見出しの Enter で一覧、`n` で新規入力を開く。
    - `vim.g.mimori = { status_limit = 5 }` のように左の表示件数を指定できる。既定は10件。設定を変更したら左で `r` を押す。
    - `Agent Status` で `dd` は1件、`3dd` は3件、Visual モードの `d` は選択した会話を左だけで非表示にする。`u` で直前の操作を取り消す。実行や承認待ちなどの変化があれば再表示する。
    - 会話名の色で状態を示す。行で `K` を押すと詳細、見出しで押すと色の凡例を表示する。もう一度 `K` を押すと閉じる。
    - 左の `r` で更新し、`q` で左パネルだけを閉じる。

    ${lib.optionalString hasAgentTimeline ''
    `:KomadoTimeline [project-id]` selects a Track project from the configured vault (`~/track/`). In the sidebar, `t` selects a project for the current tab, `K` previews the current Timeline row, and `r` refreshes. Unassigned tabs hide the Timeline section; `:KomadoTimeline!` clears the current tab's selection. Tasks and recent updates use local timestamps. Only the currently visible Timeline polls, every five seconds. In the project picker, Ctrl-o uses an exact project ID from the prompt, while Enter uses the selected result. No project is created or changed automatically.
    ''}
    ## 要件
    README の上流回帰テスト対象は Neovim 0.11.4・0.12.5・0.12.6 で、それより古い版の互換性は未確認。

    ## 出典
    - [上流 README（固定リビジョン）](https://github.com/ttak0422/komado.nvim/blob/942e89eac090d0a341c5d792d0b650e6912c7c17/README.md)
  '';
  dependPlugins = [
    definitions.worktab-nvim
    definitions.mimori
  ] ++ lib.optional hasAgentTimeline definitions.track;
  preConfig = luaConfig (lib.optionalString hasAgentTimeline ''
    package.preload["dotfiles.komado_timeline_picker"] = function()
      return dofile("${../support/telescope/komado-timeline.lua}")(
        dofile("${../support/telescope/open-from-prompt.lua}")
      )
    end
  '');
  config = luaConfig (
    # lua
    ''
      local komado = require("komado")
      local utils = require("komado.utils")
      local Line = require("komado.dsl").Line

      local Spacer = Line({ provider = "" })
      local Separator = utils.separator("─", "Comment")

      local function sidebar_width(self)
        local sb = self._sidebar
        local st = sb and sb._state
        return st and st._content_width or 0
      end

      local function emitter(pattern)
        return function()
          pcall(vim.api.nvim_exec_autocmds, "User", {
            pattern = pattern,
            modeline = false,
          })
        end
      end

      -- 分境界に揃えて 60 秒ごとに KomadoTick を発火する。Clock / LoadAvg が共有する。
      local function periodic_tick()
        local timer = vim.uv.new_timer()
        if timer then
          timer:start((60 - tonumber(os.date("%S"))) * 1000, 60000, vim.schedule_wrap(emitter("KomadoTick")))
        end
      end

      local Clock
      do
        periodic_tick()
        -- 半ブロックで 5×7 の数字を描き、最終行の下半分を日付との余白にする。
        local digits = {
          ["0"] = { "█▀▀▀█", "█   █", "█   █", "▀▀▀▀▀" },
          ["1"] = { " ▀█  ", "  █  ", "  █  ", " ▀▀▀ " },
          ["2"] = { "▀▀▀▀█", "▄▄▄▄█", "█    ", "▀▀▀▀▀" },
          ["3"] = { "▀▀▀▀█", " ▄▄▄█", "    █", "▀▀▀▀▀" },
          ["4"] = { "█   █", "█▄▄▄█", "    █", "    ▀" },
          ["5"] = { "█▀▀▀▀", "█▄▄▄▄", "    █", "▀▀▀▀▀" },
          ["6"] = { "█▀▀▀▀", "█▄▄▄▄", "█   █", "▀▀▀▀▀" },
          ["7"] = { "▀▀▀▀█", "    █", "    █", "    ▀" },
          ["8"] = { "█▀▀▀█", "█▄▄▄█", "█   █", "▀▀▀▀▀" },
          ["9"] = { "█▀▀▀█", "█▄▄▄█", "    █", "▀▀▀▀▀" },
        }

        local function pair(first, row)
          return function(self)
            local time = self.clock_time
            local left = digits[time:sub(first, first)]
            local right = digits[time:sub(first + 1, first + 1)]
            return left[row] .. " " .. right[row]
          end
        end

        -- 7 段のうち 3・5 段目に点を置く。偶数幅では左右の半セルを合わせて中央に描く。
        local odd_colon = { "     ", "  ▀  ", "  ▀  ", "     " }
        local even_colon = { "      ", "  ▝▘  ", "  ▝▘  ", "      " }
        local face = {}
        for row = 1, 4 do
          face[row] = utils.center(
            { provider = pair(1, row) },
            { provider = function(self) return self.clock_colon[row] end },
            { provider = pair(4, row) }
          )
        end
        local weekdays = { "SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT" }
        face[5] = utils.center(
          { provider = function(self)
            local date = os.date("*t", self.clock_now)
            return string.format("%s  %02d/%02d", weekdays[date.wday], date.month, date.day)
          end }
        )

        -- LoadAvg の KomadoTick で毎分再描画される。リサイズ時にも幅を再評価する。
        Clock = {
          init = function(self)
            self.clock_now = os.time()
            self.clock_time = os.date("%H:%M", self.clock_now)
            self.clock_colon = sidebar_width(self) % 2 == 0 and even_colon or odd_colon
          end,
          fallthrough = false,
          utils.center(Line({
            -- 時・分は各 11 セル、区切りは奇数幅で 5 セル、偶数幅で 6 セル。
            condition = function(self) return sidebar_width(self) < 27 or vim.o.ambiwidth == "double" end,
            provider = function(self) return self.clock_time end,
          })),
          face,
        }
      end

      local Footer
      do
        local v = vim.version()
        local Version = { provider = string.format(" %d.%d.%d", v.major, v.minor, v.patch) }

        local LoadAvg = {
          update = { "User", pattern = "KomadoTick" },
          {
            provider = function()
              local one, five, fifteen = vim.uv.loadavg()
              return string.format("%.2f %.2f %.2f", one, five, fifteen)
            end,
          },
        }

        Footer = { Version, utils.horizontal_align(), LoadAvg }
      end

      local CurrentTab
      do
        local worktab = require("worktab")
        local emit = emitter("KomadoTabChanged")
        vim.api.nvim_create_autocmd({ "TabEnter", "TabNewEntered", "TabClosed" }, { callback = emit })
        local function rename()
          vim.ui.input({ prompt = "tab name: ", default = worktab.get_name() or "" }, function(input)
            if input == nil then
              return
            end
            worktab.set_name(input)
            emit()
          end)
        end
        CurrentTab = {
          update = { "User", pattern = "KomadoTabChanged" },
          Line({
            mappings = { i = rename },
            {
              provider = function()
                return string.format(" [%d] ", vim.fn.tabpagenr())
              end,
            },
            {
              provider = function()
                return worktab.get_name() or "----"
              end,
              hl = { bold = true },
            },
          }),
        }
      end

      local GitStatus
      do
        local function git_start_dir()
          local name = vim.api.nvim_buf_get_name(0)
          if name ~= "" then
            local stat = vim.uv.fs_stat(name)
            if stat and stat.type == "directory" then
              return name
            end
            return vim.fs.dirname(name)
          end
          return vim.fn.getcwd()
        end

        local function git_lines(root, args)
          local cmd = { "git", "-C", root }
          vim.list_extend(cmd, args)
          local lines = vim.fn.systemlist(cmd)
          if vim.v.shell_error ~= 0 then
            return nil
          end
          return lines
        end

        local function git_root()
          local lines = git_lines(git_start_dir(), { "rev-parse", "--show-toplevel" })
          return lines and lines[1] ~= "" and lines[1] or nil
        end

        local function git_status()
          local root = git_root()
          if not root then
            return nil
          end

          local lines = git_lines(root, { "status", "--short", "--branch", "--untracked-files=normal" }) or {}
          local status = {
            root = root,
            branch = "unknown",
            staged = {},
            unstaged = {},
            untracked = {},
          }

          for _, line in ipairs(lines) do
            if line:sub(1, 2) == "##" then
              status.branch = line:sub(4)
            elseif line ~= "" then
              local xy = line:sub(1, 2)
              local x = xy:sub(1, 1)
              local y = xy:sub(2, 2)
              local path = line:sub(4)
              if xy == "??" then
                status.untracked[#status.untracked + 1] = { code = "?", path = path }
              else
                if x ~= " " then
                  status.staged[#status.staged + 1] = { code = x, path = path }
                end
                if y ~= " " then
                  status.unstaged[#status.unstaged + 1] = { code = y, path = path }
                end
              end
            end
          end

          return status
        end

        local function git_file_target(path)
          return path:match(".+ %-> (.+)$") or path
        end

        local function git_rows(status)
          local rows = {
            {
              kind = "root",
              branch = status and status.branch or "not a git repository",
              clean = status and #status.staged == 0 and #status.unstaged == 0 and #status.untracked == 0,
            },
          }

          if not status then
            return rows
          end

          local sections = {
            { label = "Staged",    items = status.staged },
            { label = "Unstaged",  items = status.unstaged },
            { label = "Untracked", items = status.untracked },
          }

          for _, section in ipairs(sections) do
            if #section.items > 0 then
              rows[#rows + 1] = {
                kind = "section",
                label = section.label,
                count = #section.items,
              }
              for _, item in ipairs(section.items) do
                rows[#rows + 1] = {
                  kind = "file",
                  root = status.root,
                  code = item.code,
                  path = item.path,
                }
              end
            end
          end

          if #rows == 1 and rows[1].clean then
            rows[#rows + 1] = { kind = "message", text = "  clean" }
          end
          return rows
        end

        local git_status_hl = {
          ["?"] = "Comment",
          A = "String",
          C = "Identifier",
          D = "ErrorMsg",
          M = "WarningMsg",
          R = "Identifier",
          U = "ErrorMsg",
        }

        GitStatus = {
          update = { "BufEnter", "BufWritePost", "DirChanged", "FocusGained", "ShellCmdPost" },
          init = function(self)
            self.status = git_status()
            self.rows = git_rows(self.status)
          end,
          utils.mapped_list(function(self)
            return self.rows
          end, function(item)
            if item.kind == "root" then
              return Line({
                { provider = "  ", hl = "Statement" },
                { provider = item.branch, hl = item.clean and "String" or "Comment" },
              })
            end

            if item.kind == "section" then
              return Line({
                { provider = "  ",                 hl = "Comment" },
                { provider = item.label,           hl = "Identifier" },
                { provider = " " },
                { provider = tostring(item.count), hl = "Number" },
              })
            end

            if item.kind == "file" then
              local function open(_, ctx)
                local selected = ctx.ctx.item
                local editor = require("komado.state").provider_win()
                if not editor then return end
                vim.api.nvim_set_current_win(editor)
                vim.cmd("edit " .. vim.fn.fnameescape(selected.root .. "/" .. git_file_target(selected.path)))
              end
              return Line({
                mappings = {
                  ["<CR>"] = open,
                  ["<LeftMouse>"] = open,
                },
                { provider = "    " },
                { provider = item.code, hl = git_status_hl[item.code] or "Comment" },
                { provider = "  " },
                { provider = item.path },
              })
            end

            return Line({ provider = item.text, hl = "Comment" })
          end),
        }
      end

      local Pomodoro
      local pomodoro
      do
        local config = {
          work_ms = 25 * 60 * 1000,
          short_break_ms = 5 * 60 * 1000,
          long_break_ms = 15 * 60 * 1000,
          long_break_every = 4,
          tick_ms = 1000,
          auto_start_next = true,
        }

        local phases = {
          idle = { icon = "󰔛", label = "READY", hl = "Special" },
          work = { icon = "󰈸", label = "FOCUS", hl = "FloatTitle" },
          short_break = { icon = "", label = "SHORT BREAK", compact = "BREAK", hl = "String" },
          long_break = { icon = "󰒲", label = "LONG BREAK", compact = "REST", hl = "DiagnosticInfo" },
        }

        local state = {
          phase = "idle",
          remaining_ms = 0,
          running = false,
          completed_work = 0,
        }

        local timer = vim.uv.new_timer()

        local emit_tick = emitter("PomodoroTick")

        -- 待機・一時停止中にも、幅と配色が変わったらキャッシュを更新する。
        vim.api.nvim_create_autocmd({ "VimResized", "WinResized", "ColorScheme" }, {
          group = vim.api.nvim_create_augroup("KomadoPomodoroRefresh", { clear = true }),
          callback = emit_tick,
        })

        local function duration_for(phase)
          if phase == "work" then
            return config.work_ms
          elseif phase == "short_break" then
            return config.short_break_ms
          elseif phase == "long_break" then
            return config.long_break_ms
          end
          return 0
        end

        local function compute_next_phase()
          if state.phase == "work" then
            if state.completed_work % config.long_break_every == 0 then
              return "long_break"
            end
            return "short_break"
          end
          return "work"
        end

        local function notify_transition(to)
          local minutes = math.floor(duration_for(to) / 60000)
          local msg, level
          if to == "work" then
            msg = string.format("Pomodoro: back to work (%dm)", minutes)
            level = vim.log.levels.INFO
          elseif to == "short_break" then
            msg = string.format("Pomodoro: work finished — short break (%dm)", minutes)
            level = vim.log.levels.WARN
          elseif to == "long_break" then
            msg = string.format("Pomodoro: work finished — long break (%dm)", minutes)
            level = vim.log.levels.WARN
          end
          if msg then
            vim.notify(msg, level)
          end
        end

        local function advance_phase()
          if state.phase == "work" then
            state.completed_work = state.completed_work + 1
          end
          local nxt = compute_next_phase()
          notify_transition(nxt)
          state.phase = nxt
          state.remaining_ms = duration_for(nxt)
        end

        local function stop_timer()
          if timer and timer:is_active() then
            timer:stop()
          end
        end

        local function start_timer()
          if not timer then
            return
          end
          if timer:is_active() then
            timer:stop()
          end
          timer:start(
            config.tick_ms,
            config.tick_ms,
            vim.schedule_wrap(function()
              if not state.running then
                return
              end
              state.remaining_ms = state.remaining_ms - config.tick_ms
              if state.remaining_ms <= 0 then
                advance_phase()
                if not config.auto_start_next then
                  state.running = false
                  stop_timer()
                end
              end
              emit_tick()
            end)
          )
        end

        local function start()
          if state.phase == "idle" then
            state.phase = "work"
            state.remaining_ms = config.work_ms
            state.completed_work = 0
          end
          state.running = true
          start_timer()
          emit_tick()
        end

        local function stop()
          state.running = false
          state.phase = "idle"
          state.remaining_ms = 0
          state.completed_work = 0
          stop_timer()
          emit_tick()
        end

        local function pause()
          if not state.running then
            return
          end
          state.running = false
          stop_timer()
          emit_tick()
        end

        local function skip()
          if state.phase == "idle" then
            return
          end
          advance_phase()
          if state.running then
            start_timer()
          end
          emit_tick()
        end

        pomodoro = {
          state = state,
          config = config,
          start = start,
          stop = stop,
          pause = pause,
          skip = skip,
          reset = stop,
        }

        local function session_marks()
          local total = config.long_break_every
          local done = state.phase == "long_break" and total or state.completed_work % total
          local marks = {}
          for i = 1, total do
            if i <= done then
              marks[i] = ""
            elseif state.phase == "work" and i == done + 1 then
              marks[i] = ""
            else
              marks[i] = ""
            end
          end
          return table.concat(marks, "  ")
        end

        local function accent(self)
          return self.accent_hl
        end

        Pomodoro = {
          update = { "User", pattern = "PomodoroTick" },
          init = function(self)
            local phase = phases[state.phase]
            local paused = state.phase ~= "idle" and not state.running
            self.accent_hl = paused and "DiagnosticWarn" or phase.hl
            local width = sidebar_width(self)
            local icon = paused and "" or phase.icon
            self.title = icon .. "  " .. phase.label
            self.marks = session_marks()

            -- 休憩名を短縮しても収まらないときは、マーカーより状態を優先する。
            local available = width - vim.fn.strdisplaywidth("  " .. self.marks)
            if phase.compact and vim.fn.strdisplaywidth(self.title) > available then
              self.title = icon .. "  " .. phase.compact
            end
            if vim.fn.strdisplaywidth(self.title) > available then
              self.marks = ""
            end
            if vim.fn.strdisplaywidth(self.title) > width then
              self.title = width >= 8 and icon or ""
            end

            local duration = duration_for(state.phase)
            local fraction = duration > 0 and state.remaining_ms / duration or 0
            local cells = math.floor(width / vim.fn.strdisplaywidth("─"))
            self.filled = math.ceil(cells * fraction)
            self.empty = cells - self.filled
          end,
          Spacer,
          Line({
            { provider = function(self) return self.title end, hl = accent },
            utils.horizontal_align(),
            { provider = function(self) return self.marks end, hl = accent },
          }),
          Line({
            { provider = function(self) return string.rep("━", self.filled) end, hl = accent },
            { provider = function(self) return string.rep("─", self.empty) end, hl = "SpecialKey" },
          }),
        }
      end

    '' + lib.optionalString hasAgentTimeline ''
      local timeline_model = require("track.agent_timeline")
      local timeline_render = dofile("${../support/track-timeline.lua}")
      local timelines, timeline_requests = {}, {}
      local active_timeline
      local timeline_options = { vault_dir = require("track.config").options.vault_dir }

      local function current_timeline()
        return timelines[vim.api.nvim_get_current_tabpage()]
      end

      local function sync_timeline()
        local state = komado.get_state("left")
        local tab = vim.api.nvim_get_current_tabpage()
        local win = state and state.winid
        local view = win and vim.api.nvim_win_is_valid(win)
          and vim.api.nvim_win_get_tabpage(win) == tab
          and vim.api.nvim_win_get_buf(win) == state.bufnr
          and timelines[tab] or nil
        if active_timeline == view then return end
        if active_timeline then active_timeline.dispose() end
        active_timeline = view
        if view then
          view.refresh()
          view.watch(5000)
        end
      end

      local function refresh_timeline()
        if active_timeline and active_timeline == current_timeline() then active_timeline.refresh() end
      end

      local timeline_heading = "Timeline  [t:select K:detail]"
      local function focus_timeline()
        local state = komado.open("left", { focus = true })
        if not state.winid or not vim.api.nvim_win_is_valid(state.winid) then return end
        vim.api.nvim_set_current_win(state.winid)
        for index, line in ipairs(vim.api.nvim_buf_get_lines(state.bufnr, 0, -1, false)) do
          if vim.startswith(vim.trim(line), "Timeline  [") then
            vim.api.nvim_win_set_cursor(state.winid, { index, 0 })
            break
          end
        end
      end

      local function set_timeline(tab, id, focus)
        if not vim.api.nvim_tabpage_is_valid(tab) then return end
        if not timelines[tab] or timelines[tab].project_id ~= id then
          local ok, view = pcall(timeline_model.new, id, timeline_options)
          if not ok then vim.notify(tostring(view), vim.log.levels.ERROR); return end
          timelines[tab] = view
        end
        if tab ~= vim.api.nvim_get_current_tabpage() then return end
        if focus then focus_timeline() else komado.open("left") end
        sync_timeline()
      end

      local function select_timeline(id, focus)
        local tab = vim.api.nvim_get_current_tabpage()
        timeline_requests[tab] = nil
        if id and id ~= "" then
          set_timeline(tab, id, focus)
          return
        end
        local request = {}
        timeline_requests[tab] = request
        timeline_model.list(timeline_options, function(err, data)
          if timeline_requests[tab] ~= request or not vim.api.nvim_tabpage_is_valid(tab) then return end
          if tab ~= vim.api.nvim_get_current_tabpage() then timeline_requests[tab] = nil; return end
          if err or #data.projects == 0 then
            timeline_requests[tab] = nil
            vim.notify(err or "No timeline projects. Create one with :Track timeline.",
              err and vim.log.levels.ERROR or vim.log.levels.INFO)
            return
          end
          require("telescope")
          require("dotfiles.komado_timeline_picker")(data.projects, function(project)
            if timeline_requests[tab] ~= request then return end
            timeline_requests[tab] = nil
            if project then set_timeline(tab, project.project_id, focus) end
          end)
        end)
      end

      local Timeline = {
        condition = function() return current_timeline() ~= nil end,
        -- Don't freeze this subtree: Komado also redraws it on resize.
        Line({ provider = function(self)
          return timeline_render.fit(timeline_heading, sidebar_width(self))
        end, hl = "Title" }),
        utils.mapped_list(function(self)
          local timeline = current_timeline()
          return timeline and timeline_render.rows(timeline, sidebar_width(self)) or {}
        end, function(row)
          return Line({
            mappings = row.detail and { K = function() timeline_render.preview(row.detail) end } or nil,
            { provider = row.prefix or "" },
            { provider = row.icon or "", hl = row.hl },
            { provider = row.text },
          })
        end),
        Separator,
      }

      local timeline_group = vim.api.nvim_create_augroup("DotfilesKomadoTimeline", { clear = true })
      vim.api.nvim_create_autocmd("User", {
        group = timeline_group, pattern = "TrackTimelineChanged",
        callback = function()
          if active_timeline then vim.schedule(function() komado.redraw("left") end) end
        end,
      })
      vim.api.nvim_create_autocmd("User", {
        group = timeline_group, pattern = { "KomadoWindowAfterOpen", "KomadoWindowAfterClose" },
        callback = sync_timeline,
      })
      -- Native closes bypass Komado events. On tab switches, wait for the
      -- singleton sidebar window to finish reattaching before applying ownership.
      local visibility_pending = false
      vim.api.nvim_create_autocmd({ "WinClosed", "BufWinEnter", "TabEnter", "TabClosed" }, {
        group = timeline_group,
        callback = function(event)
          if event.event == "TabClosed" then
            for tab in pairs(timelines) do
              if not vim.api.nvim_tabpage_is_valid(tab) then timelines[tab] = nil end
            end
            for tab in pairs(timeline_requests) do
              if not vim.api.nvim_tabpage_is_valid(tab) then timeline_requests[tab] = nil end
            end
          end
          if visibility_pending then return end
          visibility_pending = true
          vim.schedule(function()
            visibility_pending = false
            sync_timeline()
          end)
        end,
      })
      vim.api.nvim_create_autocmd("VimLeavePre", {
        group = timeline_group,
        callback = function() if active_timeline then active_timeline.dispose() end end,
      })
      vim.api.nvim_create_user_command("KomadoTimeline", function(opts)
        if opts.bang then
          if opts.args ~= "" then
            vim.notify("KomadoTimeline! does not take a project ID", vim.log.levels.ERROR)
            return
          end
          local tab = vim.api.nvim_get_current_tabpage()
          timelines[tab], timeline_requests[tab] = nil, nil
          sync_timeline()
          komado.redraw("left")
          return
        end
        select_timeline(opts.args)
      end, { nargs = "?", bang = true, desc = "Select a Track project for this tab (bang clears it)" })

    '' + ''
      -- Komado detaches panels on TabLeave and recreates them on TabEnter.
      -- Neovim can give their space back to a different split on each trip.
      local layout_group = vim.api.nvim_create_augroup("DotfilesKomadoLayout", { clear = true })
      local function panel_layout()
        local panels = {}
        for _, edge in ipairs({ "left", "right" }) do
          local panel = komado.get_state(edge)
          if panel and panel.winid then panels[panel.winid] = edge end
        end
        if not next(panels) then return end
        local function identify(node)
          if node[1] == "leaf" then
            local edge = panels[node[2]]
            if edge then node[1], node[2] = "panel", edge end
          else
            for _, child in ipairs(node[2]) do identify(child) end
          end
          return node
        end
        return { vim.o.columns, vim.o.lines, identify(vim.fn.winlayout()) }
      end
      vim.api.nvim_create_autocmd("TabLeave", {
        group = layout_group,
        callback = function()
          local layout = panel_layout()
          vim.t.komado_layout = layout and { layout, vim.fn.winrestcmd() }
        end,
      })

      local sessions = dofile("${../support/mimori/status.lua}")
      komado.setup({
        panels = {
          left = {
            window = { sticky = true, size = { ratio = 0.2, min = 32, max = 40 }, padding = 1 },
            mappings = {
              q = function() komado.close("left") end,
              n = sessions.new,
              ${lib.optionalString hasAgentTimeline "t = function() select_timeline(nil, true) end,"}
              r = function()
                ${lib.optionalString hasAgentTimeline "refresh_timeline()"}
                sessions.refresh()
                komado.redraw("left")
              end,
            },
            root = {
              CurrentTab,
              Separator,
              ${lib.optionalString hasAgentTimeline "Timeline,"}
              sessions.section,
              utils.vertical_align(),
              GitStatus,
              Pomodoro,
              Spacer,
              Clock,
              Spacer,
              Footer,
            },
          },
          right = {
            window = { sticky = true, size = { ratio = 0.36, min = 30, max = 96 } },
          },
        },
      })

      vim.api.nvim_create_autocmd("TabEnter", {
        group = layout_group,
        callback = function()
          local saved = vim.t.komado_layout
          vim.t.komado_layout = nil
          if saved and vim.deep_equal(saved[1], panel_layout()) and saved[2] ~= vim.fn.winrestcmd() then
            vim.cmd(saved[2])
          end
        end,
      })

      vim.api.nvim_create_user_command("KomadoToggle", function()
        komado.toggle("left")
      end, { desc = "Toggle the left workspace panel" })
      vim.api.nvim_create_user_command("KomadoMimori", function()
        local left = komado.open("left", { focus = true })
        for i, line in ipairs(vim.api.nvim_buf_get_lines(left.bufnr, 0, -1, false)) do
          if vim.trim(line) == sessions.heading then
            vim.api.nvim_win_set_cursor(left.winid, { i, 0 })
            return
          end
        end
      end, { desc = "Focus agent status on the left" })
      vim.api.nvim_create_user_command("PomodoroStart", pomodoro.start, {})
      vim.api.nvim_create_user_command("PomodoroStop", pomodoro.stop, {})
      vim.api.nvim_create_user_command("PomodoroPause", pomodoro.pause, {})
      vim.api.nvim_create_user_command("PomodoroSkip", pomodoro.skip, {})
      vim.api.nvim_create_user_command("PomodoroReset", pomodoro.reset, {})
    ''
  );
  tests.komado-mimori = luaCheck {
    name = "komado-mimori";
    ui = true;
    script = builtins.readFile ../checks/komado-mimori.lua;
  };
  tests.komado-sticky-quickfix = luaCheck {
    name = "komado-sticky-quickfix";
    ui = true;
    script = ''
      local api = vim.api
      vim.cmd("KomadoToggle")
      local komado = require("komado")
      local sidebar = komado.get_state("left").winid
      local sessions = komado.open("right").winid
      api.nvim_win_set_width(sidebar, 37)
      -- Komado remembers panel widths after its scheduled layout pass.
      local settled = false
      vim.schedule(function() settled = true end)
      assert(vim.wait(1000, function() return settled end))
      local sessions_width = api.nvim_win_get_width(sessions)
      local left = api.nvim_get_current_win()
      local editor_col = api.nvim_win_get_position(left)[2]
      local editor_width = api.nvim_win_get_width(left)
      local height = api.nvim_win_get_height(sidebar)
      vim.cmd("rightbelow 53vnew")
      local right = api.nvim_get_current_win()
      local left_width = api.nvim_win_get_width(left)
      vim.fn.setqflist({ { bufnr = api.nvim_get_current_buf(), lnum = 1, text = "fixture" } })

      local function toggle()
        api.nvim_feedkeys(vim.keycode("<Leader>tq"), "mx", false)
      end
      local function quickfix()
        return vim.fn.getqflist({ winid = 0 }).winid
      end
      local function check_widths()
        assert(api.nvim_win_get_width(sidebar) == 37 and api.nvim_win_get_width(right) == 53
          and api.nvim_win_get_width(left) == left_width and api.nvim_win_get_width(sessions) == sessions_width,
          "Keep the manually sized columns and both panel widths")
      end
      for _, direct in ipairs({ false, true }) do
        if direct then vim.cmd.copen() else toggle() end
        assert(vim.wait(1000, function()
          return quickfix() ~= 0 and api.nvim_win_get_height(sidebar) == height
            and api.nvim_win_get_height(sessions) == height
        end), "Both panels must stay full height with quickfix open")
        local qf = quickfix()
        assert(api.nvim_win_get_position(qf)[2] == editor_col and api.nvim_win_get_width(qf) == editor_width,
          "Quickfix must span both editors between the panels")
        assert(api.nvim_get_current_win() == (direct and qf or right), "Keep the opener's focus behavior")
        check_widths()
        if direct then vim.cmd.cclose() else toggle() end
        assert(quickfix() == 0 and api.nvim_get_current_win() == right, vim.inspect({
          message = "Close quickfix in the original editor",
          direct = direct, quickfix = quickfix(), expected = right, current = api.nvim_get_current_win(),
        }))
        check_widths()
      end
    '';
  };
  tests.komado-clock = luaCheck {
    name = "komado-clock";
    script = ''
      vim.cmd("KomadoToggle")
      local sidebar = require("komado").get_state("left")
      local function check(width, dot)
        vim.api.nvim_win_set_width(sidebar.winid, width)
        vim.api.nvim_exec_autocmds("WinResized", {})
        local cells = vim.fn.strdisplaywidth(dot)
        local start = (width - cells) / 2
        assert(vim.wait(1000, function()
          local lines = vim.api.nvim_buf_get_lines(sidebar.bufnr, 0, -1, false)
          for i, line in ipairs(lines) do
            if line:match("%u%u%u  %d%d/%d%d$") then
              assert(vim.trim(line):match("^%u%u%u  %d%d/%d%d$"), "Unexpected icon on the clock date line")
              return vim.fn.strcharpart(lines[i - 3], start, cells) == dot
                and vim.fn.strcharpart(lines[i - 2], start, cells) == dot
            end
          end
        end), "Clock separator must be centered at width " .. width)
      end
      check(40, "▝▘")
      check(39, "▀")
      check(32, "▝▘")
    '';
  };
  tests.komado-pomodoro = luaCheck {
    name = "komado-pomodoro";
    script = ''
      assert(vim.fn.exists(":KomadoTimeline") == ${if hasAgentTimeline then "2" else "0"})
      vim.cmd("KomadoToggle")
      assert(vim.fn.exists(":KomadoTimeline") == ${if hasAgentTimeline then "2" else "0"})
      local sidebar = require("komado").get_state("left")
      local function check(label, marks, bar)
        assert(vim.wait(1000, function()
          local lines = vim.api.nvim_buf_get_lines(sidebar.bufnr, 0, -1, false)
          for i, line in ipairs(lines) do
            if line:find(label, 1, true) then
              assert(not line:match("%d+:%d%d"), "Unexpected numeric Pomodoro countdown: " .. line)
              if vim.trim(line):sub(-#marks) ~= marks then return false end
              local width = vim.api.nvim_win_get_width(sidebar.winid) - 2
              return vim.fn.strdisplaywidth(line) == width + 1 and vim.trim(lines[i + 1]) == bar:rep(width)
            end
          end
        end), "Unexpected Pomodoro display for " .. label)
      end
      check("READY", "      ", "─")
      vim.api.nvim_win_set_width(sidebar.winid, 32)
      vim.api.nvim_exec_autocmds("WinResized", {})
      check("READY", "      ", "─")
      vim.api.nvim_win_set_width(sidebar.winid, 40)
      vim.api.nvim_exec_autocmds("WinResized", {})
      vim.cmd("PomodoroStart")
      check("FOCUS", "      ", "━")
      vim.cmd("PomodoroPause")
      check("", "      ", "━")
      vim.cmd("PomodoroStart")
      vim.cmd("PomodoroSkip")
      check("SHORT BREAK", "      ", "━")
      for _ = 1, 6 do vim.cmd("PomodoroSkip") end
      check("LONG BREAK", "      ", "━")
      vim.cmd("PomodoroSkip")
      check("FOCUS", "      ", "━")
      vim.cmd("PomodoroReset")
      check("READY", "      ", "─")
    '';
  };
  tests.${if hasAgentTimeline then "komado-timeline-picker" else null} = luaCheck {
    name = "komado-timeline-picker";
    script = builtins.readFile ../checks/komado-timeline-picker.lua;
  };
  tests.${if hasAgentTimeline then "komado-timeline-lifecycle" else null} = luaCheck {
    name = "komado-timeline-lifecycle";
    preInit = ''
      _G.timeline_test = { views = {}, lists = 0 }
      package.preload["track.agent_timeline"] = function()
        return {
          list = function(_, callback)
            timeline_test.lists = timeline_test.lists + 1
            callback(nil, { projects = { { project_id = "fixture", title = "Fixture" } } })
          end,
          new = function(id, options)
            assert(vim.fs.normalize(options.vault_dir) == vim.fs.normalize(os.getenv("HOME") .. "/track"))
            local view = { project_id = id, reads = 0, watches = 0, disposals = 0 }
            view.refresh = function()
              view.reads = view.reads + 1
              vim.schedule(function()
                view.snapshot = {
                  title = "Project " .. id, revision = 7, progress = { fraction = 0.5, remaining_minutes = 12 },
                  tasks = {
                    { id = "task-a", title = "Task fixture", status = "active", owner = "codex",
                      priority = 1, weight = 2, mode = "serial", done_minutes = 3,
                      remaining_minutes = 12, detail = "詳細" .. string.rep("検", 55) },
                    { id = "task-b", title = "長いタイトル" .. string.rep("続", 26), status = "pending" },
                  },
                  task_progress = { ["task-a"] = { fraction = 0.25 } },
                  reports = { { id = "report-a", author = "codex", summary = "Report fixture",
                    event_sequences = { 1, 2 }, period_start = "2026-11-23T14:00:00Z", period_end = "2026-11-23T14:15:00Z",
                    uncertainty = "Review fixture", user_action = "Reply fixture" } },
                  discussions = { { author = "user", target_type = "task", target_id = "task-a", text = "Discussion fixture" } },
                  controls = { { id = "ctrl-a", action = "pause", owner = "codex",
                    status = "acknowledged", result = "Receipt fixture" } },
                  events = {
                    { sequence = 2, at = "2026-11-23T14:00:00Z", kind = "task.upsert", source = "nvim",
                      event_id = "event-a", payload = { id = "task-a", title = "Task fixture", status = "pending" } },
                    { sequence = 3, at = "2026-11-23T14:01:00Z", kind = "task.upsert", source = "nvim",
                      event_id = "event-b", payload = { id = "task-a", title = "Task fixture", status = "active" } },
                    { sequence = 4, at = "2026-11-23T14:15:00Z", kind = "report.add", source = "codex",
                      event_id = "event-c", payload = { summary = "Report fixture" } },
                  },
                }
                vim.api.nvim_exec_autocmds("User", { pattern = "TrackTimelineChanged", modeline = false })
              end)
            end
            view.watch = function(interval)
              assert(interval == 5000)
              view.watches = view.watches + 1
            end
            view.dispose = function() view.disposals = view.disposals + 1 end
            table.insert(timeline_test.views, view)
            return view
          end,
        }
      end
    '';
    script = ''
      vim.cmd("KomadoToggle")
      local lines = vim.api.nvim_buf_get_lines(require("komado").get_state("left").bufnr, 0, -1, false)
      local positions = {}
      for index, line in ipairs(lines) do
        for _, label in ipairs({ "Claude", "Codex", "Timeline", "" }) do
          if not positions[label] and line:find(label, 1, true) then positions[label] = index end
        end
      end
      assert(positions.Claude and positions.Codex and not positions.Timeline and positions[""],
        "Unassigned tabs must render agent and Git sections without a Timeline")
      assert(positions.Claude < positions.Codex and positions.Codex < positions[""],
        "Unassigned tabs must keep Claude, Codex, Git order")
      assert(positions[""] > positions.Codex + 2, "Git belongs below the vertical spacer")
      assert(#timeline_test.views == 0, "opening must not choose or create a project")
      local picker = package.loaded["dotfiles.komado_timeline_picker"]
      package.loaded["dotfiles.komado_timeline_picker"] = function(items, callback) callback(items[1]) end
      local sidebar = require("komado").get_state("left")
      local sidebar_win, sidebar_buf = sidebar.winid, sidebar.bufnr
      local function split_windows()
        local splits = vim.tbl_filter(function(win)
          local config = vim.api.nvim_win_get_config(win)
          return config.relative == "" and not config.external
        end, vim.api.nvim_list_wins())
        table.sort(splits)
        return splits
      end
      local windows = split_windows()
      vim.api.nvim_set_current_win(sidebar_win)
      local function open_inline()
        vim.api.nvim_win_set_cursor(sidebar_win, { 1, 0 })
        vim.api.nvim_feedkeys("t", "mx", false)
        assert(vim.deep_equal(split_windows(), windows), "Timeline must not open another split")
        assert(vim.api.nvim_get_current_win() == sidebar_win
          and vim.api.nvim_get_current_buf() == sidebar_buf, "Timeline must stay inside Komado")
        assert(vim.trim(vim.api.nvim_get_current_line()) == "Timeline  [t:select K:detail]",
          "Open must focus the Timeline section")
      end
      open_inline()
      package.loaded["dotfiles.komado_timeline_picker"] = picker
      local first = timeline_test.views[1]
      assert(timeline_test.lists == 1 and first.project_id == "fixture")
      assert(first.reads > 0 and first.watches > 0)
      local function rendered()
        return table.concat(vim.api.nvim_buf_get_lines(sidebar_buf, 0, -1, false), "\n")
      end
      local report_time = os.date("%H:%M", 1795443300) -- 2026-11-23 14:15 UTC
      local start_time = os.date("%H:%M", 1795442460)
      assert(vim.wait(1000, function() return rendered():find(report_time .. "  Report fixture", 1, true) end),
        "Timeline overview must render in the Komado buffer")
      local detail = rendered()
      for _, wanted in ipairs({ "50%", "██", "░░", "● Task fixture", "最近の更新", start_time .. "  開始: Task fixture" }) do
        assert(detail:find(wanted, 1, true), "Missing Timeline overview: " .. wanted)
      end
      assert(detail:find(report_time .. "  Report", 1, true) < detail:find(start_time .. "  開始", 1, true),
        "Show newest update first")
      assert(vim.fn.maparg("T", "n", false, true).buffer ~= 1, "No sidebar detail toggle")
      for _, hidden in ipairs({ "Revision 7", "ID: task-a", "event-a", "Recorded events", "Payload:",
        "Discussion fixture", "Receipt fixture", "詳細", "Review fixture" }) do
        assert(not detail:find(hidden, 1, true), "Leaked Timeline detail: " .. hidden)
      end
      local function find_line(needle)
        for index, line in ipairs(vim.api.nvim_buf_get_lines(sidebar_buf, 0, -1, false)) do
          if line:find(needle, 1, true) then return index, line end
        end
      end
      assert(find_line("Timeline  [") < find_line("Claude") and find_line("Claude") < find_line("Codex")
        and find_line("Codex") < find_line("")
        and find_line("") < find_line("READY"), "Expected Timeline, Claude, Codex, Git, Pomodoro")
      local task_row, task_line = find_line("○ 長いタイトル")
      assert(task_row and task_line:find("…", 1, true))
      assert(vim.wo[sidebar_win].wrap == false)
      assert(find_line("最近の更新") == task_row + 2, "Each task occupies one buffer row")
      local function has_icon_hl(row, icon)
        local icon_start = assert(vim.api.nvim_buf_get_lines(sidebar_buf, row - 1, row, false)[1]:find(icon, 1, true))
        for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(sidebar_buf, -1, { row - 1, 0 }, { row - 1, -1 },
          { details = true })) do
          if mark[3] == icon_start - 1 and mark[4].end_col == icon_start - 1 + #icon then return true end
        end
      end
      assert(has_icon_hl(task_row, "○") and has_icon_hl(find_line("● Task fixture"), "●"),
        "Status highlight must cover the icon only")

      local function preview(needle, wanted, width)
        vim.api.nvim_win_set_cursor(sidebar_win, { find_line(needle), 0 })
        vim.api.nvim_feedkeys("K", "mx", false)
        local float = vim.b[sidebar_buf].lsp_floating_preview
        assert(float and vim.api.nvim_win_is_valid(float), "K did not open row detail")
        local cfg = vim.api.nvim_win_get_config(float)
        local left = vim.fn.win_screenpos(sidebar_win)[2] + vim.fn.wincol() - 2 + cfg.col
        assert(left >= 0 and left + cfg.width + 2 <= vim.o.columns,
          "Rounded preview must fit within the editor, including both borders")
        assert(cfg.relative ~= "" and cfg.relative ~= "editor" and cfg.win == sidebar_win,
          "Detail must be positioned relative to the sidebar cursor")
        if width then
          assert(cfg.width == width, ("Expected preview width %d, got %d"):format(width, cfg.width))
          assert(vim.wo[float].wrap and cfg.height >= 2, "Long detail must wrap in the preview")
        end
        local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(float), 0, -1, false)
        assert(table.concat(lines, "\n"):find(wanted, 1, true))
        assert(vim.api.nvim_get_current_win() == sidebar_win and vim.deep_equal(split_windows(), windows))
        vim.api.nvim_win_close(float, true)
      end
      preview("○ 長いタイトル", "長いタイトル" .. string.rep("続", 26))
      preview("● Task fixture", "詳細" .. string.rep("検", 55), math.min(80, vim.o.columns - 2))
      preview("Report fixture", report_time .. "  Report fixture")

      local _, before_bar = find_line("██")
      vim.api.nvim_win_set_width(sidebar_win, vim.api.nvim_win_get_width(sidebar_win) + 8)
      -- The check runs in one Lua RPC call, before the UI loop emits WinResized.
      vim.api.nvim_exec_autocmds("WinResized", {})
      assert(vim.wait(1000, function()
        local _, bar = find_line("██")
        return vim.fn.strdisplaywidth(bar) > vim.fn.strdisplaywidth(before_bar)
      end), "Progress bar must follow Komado resize")
      local _, wider_task = find_line("○ 長いタイトル")
      assert(#wider_task > #task_line, "Text truncation must also follow Komado resize")
      local _, wider_bar = find_line("██")
      assert(vim.fn.strdisplaywidth(wider_bar) == vim.api.nvim_win_get_width(sidebar_win) - 1,
        "Progress bar must use the padded content width")
      vim.cmd("wincmd L")
      assert(vim.fn.win_screenpos(sidebar_win)[2] > 1, "Test an offset sidebar")
      preview("● Task fixture", "詳細" .. string.rep("検", 55), math.min(80, vim.o.columns - 2))
      vim.cmd("wincmd H")
      local komado = require("komado")
      local reads = first.reads
      komado.redraw("left")
      komado.redraw("left")
      assert(first.reads == reads, "render providers must only read cached rows")
      komado.close("left")
      assert(first.disposals > 0, "closing must stop polling and cancel reads")
      local watches = first.watches
      komado.open("left")
      assert(first.watches > watches and first.reads > reads, "reopening must resume updates")
      local first_tab = vim.api.nvim_get_current_tabpage()
      local disposals = first.disposals
      vim.cmd("tabnew")
      local second_tab = vim.api.nvim_get_current_tabpage()
      assert(vim.wait(1000, function() return first.disposals > disposals end),
        "Switching to an unassigned tab must stop the first watcher")
      sidebar_buf = require("komado").get_state("left").bufnr
      assert(not rendered():find("Timeline", 1, true), "New tab inherited the Timeline")
      vim.cmd("KomadoTimeline other")
      local other = timeline_test.views[2]
      assert(other.project_id == "other")
      assert(vim.wait(1000, function() return rendered():find("Project other", 1, true) end))
      assert(not rendered():find("Project fixture", 1, true))
      watches = first.watches
      vim.api.nvim_set_current_tabpage(first_tab)
      assert(vim.wait(1000, function() return first.watches > watches and other.disposals > 0 end),
        "Returning to a tab must resume its own watcher")
      assert(rendered():find("Project fixture", 1, true) and not rendered():find("Project other", 1, true))
      watches = other.watches
      vim.api.nvim_set_current_tabpage(second_tab)
      assert(vim.wait(1000, function() return other.watches > watches end))
      disposals = other.disposals
      vim.cmd("KomadoTimeline!")
      assert(vim.wait(1000, function() return not rendered():find("Timeline", 1, true) end))
      assert(other.disposals > disposals and #timeline_test.views == 2)
      vim.cmd("tabclose")
      assert(vim.api.nvim_get_current_tabpage() == first_tab)
      assert(rendered():find("Project fixture", 1, true))

      -- The picker callback may arrive after the user has switched tabs.
      local choose
      package.loaded["dotfiles.komado_timeline_picker"] = function(items, callback)
        choose = function() callback(items[1]) end
      end
      vim.cmd("tabnew")
      vim.cmd("KomadoTimeline")
      assert(choose)
      local pending_tab = vim.api.nvim_get_current_tabpage()
      vim.api.nvim_set_current_tabpage(first_tab)
      choose()
      assert(vim.api.nvim_get_current_tabpage() == first_tab and timeline_test.views[3].reads == 0)
      vim.api.nvim_set_current_tabpage(pending_tab)
      assert(vim.wait(1000, function() return timeline_test.views[3].watches == 1 end))
      vim.cmd("tabclose")
      assert(vim.wait(1000, function() return timeline_test.views[3].disposals == 1 end))
      package.loaded["dotfiles.komado_timeline_picker"] = picker
      komado.close("left")

      for _, close in ipairs({
        function() vim.cmd("close") end,
        function() vim.cmd("wincmd c") end,
        function()
          vim.cmd("wincmd p")
          vim.cmd("only")
        end,
      }) do
        vim.cmd("KomadoTimeline native-close")
        local view = timeline_test.views[#timeline_test.views]
        vim.api.nvim_set_current_win(require("komado").get_state("left").winid)
        local before_close = view.disposals
        close()
        assert(vim.wait(1000, function() return view.disposals > before_close end),
          "native window closing must dispose polling and in-flight reads")
        local reads = view.reads
        komado.redraw("left")
        assert(view.reads == reads, "hidden redraw must not resume reads")
        komado.open("left")
        assert(view.reads > reads, "opening after native close must resume reads")
        local disposals, watches = view.disposals, view.watches
        vim.cmd("tabnew")
        assert(vim.wait(1000, function() return view.disposals > disposals end))
        vim.cmd("tabclose")
        assert(vim.wait(1000, function() return view.watches > watches end))
        komado.close("left")
      end
    '';
  };
}
