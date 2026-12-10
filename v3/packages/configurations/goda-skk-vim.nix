{
  pkgs,
  sources,
  definitions,
}:
let
  binary = sources.goda-skk;
in
{
  plugin = sources.goda-skk-vim;
  dependPlugins = [ definitions.goda-vim ];
  extraPackages = [ binary ];
  config = # lua
    ''
      vim.g["goda_skk#binary"] = "${binary}/bin/goda-skk"
      vim.env.GODA_SKK_STATE_DIR = vim.fn.stdpath("state") .. "/goda-skk"
      vim.keymap.set({ "i", "c", "t" }, "<C-j>", "<Plug>(goda-skk-enable)", {
        silent = true, desc = "Enable Goda SKK",
      })
      ${builtins.readFile ../support/skk-prompt-enter.lua}
      ${builtins.readFile ../support/skk-terminal-enter.lua}
      local group = vim.api.nvim_create_augroup("GodaSkkFocus", { clear = true })
      vim.api.nvim_create_autocmd("FocusGained", {
        group = group,
        desc = "Return Goda SKK to ASCII when Neovim regains focus",
        callback = function()
          if vim.g["goda_skk#enabled"] then
            vim.fn["goda_skk#disable"]()
          end
        end,
      })
    '';
  doc = ''
    # goda-skk.vim

    ## 概要
    Goで実装・設定するVim/Neovim向けSKK日本語入力。goda.vimを基盤とし、
    skkeletonと同じ入力方式を引き継ぐ初期段階のプロジェクトです。

    ## 主な機能
    - 送り仮名付き変換、単語登録、ユーザー辞書、変換取消に対応します。
    - 挿入モード、コマンドライン、端末で入力でき、変換前表示と状態popupを内蔵します。
    - Goda起動時、TCP 1178で待受中のyaskkservを検出するとサーバーを使い、未検出なら同梱辞書を使います。
    - 確定した候補はGodaのUTF-8学習辞書（`stdpath("state")/goda-skk/SKK-JISYO.user.utf8`）に保存されます。
      以前の`SKK-JISYO.user`は読み込まず、変更・削除もしません。
    - SKKサーバーへはUTF-8で問い合わせ、UTF-8で候補を受信します。同梱辞書のEUC-JPとは独立しています。
    - サーバー選択後に接続できなくなった場合は同梱辞書へ退避し、再接続できればサーバーへ戻ります。
    - goda-cmp補完とGoogle日本語入力の辞書は上流の任意連携です。

    ## 使い方
    Goの設定プログラムへ辞書を登録し、`<Plug>(goda-skk-enable)`へキーを割り当てます。
    READMEの例では挿入モードで`<C-j>`、`Kanji<Space>`と入力して変換し、
    `<C-j>`で確定します。診断は`:echo goda#log()`、詳細は`:help goda_skk`で確認できます。
    READMEは設定変更後の再ビルドと、`go test ./...`によるテストを案内しています。

    サーバーは`127.0.0.1:1178`、EUC-JPを使用します。正常なサーバーの候補と同梱辞書は混ぜません。
    応答待ちは上流の既定値1秒、接続失敗後の再試行間隔は5秒です。最初の選択で未検出だった
    サーバーを後から起動した場合はNeovimを再起動してください。`GODA_SKK_SERVER=off`で
    検出せず同梱辞書に固定できます。サーバーの起動・管理はこの設定では行いません。

    一括変換は上流の任意辞書連携（karukan / Google）です。この構成では有効化していません。
    karukanには別途karukan-serverが必要で、既存のyaskkservとは別プロトコルです。
    更新だけで外部APIへの送信やモデル取得、サーバー起動が追加されることはありません。

    かな入力中に「jk」を押すとSKKだけを解除してASCII入力に戻ります。
    挿入モード・検索欄・端末モードはそのままです。

    ## 要件
    goda.vim、SKK辞書、ビルド用Go 1.26以上が必要です。エディタはNeovim 0.11以上、
    または`+job +channel +popupwin`付きVim 9.1以上です。

    ## 出典
    [goda-skk.vim README（v0.12.0の固定revision）](https://github.com/Shougo/goda-skk.vim/blob/110511bfd50e4718cb3b4f7f7a2a8e2bc89f6f7a/README.md)
  '';
  tests.skk-input =
    {
      pkgs,
      bundle,
      neovim,
    }:
    let
      python = pkgs.python3.withPackages (ps: [ ps.pynvim ]);
      script = pkgs.writeText "skk-input.py" ''
        """Exercise real Neovim input and the packaged Go backend, with isolated XDG dirs."""
        import os
        import pathlib
        import sys
        import time

        import pynvim


        def wait(nvim, predicate, label):
            end = time.monotonic() + 10
            while time.monotonic() < end:
                if predicate():
                    return
                time.sleep(0.02)
            raise AssertionError(f"{label}: mode={nvim.eval('mode()')}, lines={nvim.current.buffer[:]}, log={nvim.call('goda#log')}")


        def send(nvim, keys):
            nvim.input(keys)
            # Round trip, rather than fixed sleep, followed by explicit state assertions.
            nvim.eval("1")


        def start():
            nvim = pynvim.attach("child", argv=[sys.argv[1], "--embed", "--headless", "-n", "-i", "NONE"])
            assert nvim.exec_lua("return package.loaded.divine ~= nil")
            assert nvim.exec_lua("return vim.tbl_contains(vim.v.argv, vim.env.SKK_TEST_BUNDLE .. '/init.lua')")
            assert nvim.eval("v:errmsg") == ""
            assert nvim.eval("executable(g:['goda_skk#binary'])") == 1
            assert nvim.eval("exists('g:loaded_goda_skk')") == 1
            for mode in ["i", "c", "t"]:
                assert "goda-skk-enable" in nvim.call("maparg", "<C-j>", mode)
            return nvim


        def stop(nvim):
            try:
                nvim.command("qa!")
            except EOFError:
                pass
            finally:
                nvim.close()


        # Each mode is the first SKK use in a new editor, not masked by InsertEnter.
        nvim = start()
        try:
            state = pathlib.Path(nvim.call("stdpath", "state")) / "goda-skk"
            assert state.is_relative_to(os.environ["XDG_STATE_HOME"])
            state.mkdir(parents=True, exist_ok=True)
            old_dict = state / "SKK-JISYO.user"
            user_dict = state / "SKK-JISYO.user.utf8"
            learned = ";; okuri-ari entries.\n;; okuri-nasi entries.\nかんじ /�����/\n"
            old_dict.write_text(learned, encoding="utf-8")
            send(nvim, "i<C-j>aiueo")
            wait(nvim, lambda: nvim.current.line == "あいうえお", "hiragana input")
            send(nvim, "<Esc>")
            wait(nvim, lambda: nvim.eval("mode()") == "n", "leave insert mode")
            assert not nvim.call("goda_skk#is_enabled")
            nvim.current.buffer[:] = [""]
            send(nvim, "i<C-j>Kanji<Space>")
            wait(nvim, lambda: nvim.current.line.startswith("▼") and len(nvim.current.line) > 1, "EUC-JP dictionary conversion")
            first = nvim.current.line
            assert "�" not in first, "learning must not read the stale candidate"
            send(nvim, "<Space>")
            wait(nvim, lambda: nvim.current.line != first, "next candidate")
            selected = nvim.current.line.removeprefix("▼")
            assert any("\u4e00" <= char <= "\u9fff" for char in selected), selected
            send(nvim, "<C-j><Esc>")
            wait(nvim, lambda: nvim.current.line == selected and nvim.eval("mode()") == "n", "confirm conversion")
            wait(nvim, lambda: user_dict.exists() and selected in user_dict.read_text(encoding="utf-8"),
                 "persist learned candidate")
            assert old_dict.read_text(encoding="utf-8") == learned, "leave the old user dictionary untouched"
            nvim.current.buffer[:] = [""]
            send(nvim, "i<C-j>aiujk")
            wait(nvim, lambda: nvim.current.line == "あいう" and nvim.eval("mode()") == "i"
                 and not nvim.call("goda_skk#is_enabled"), "jk disables SKK without leaving insert mode")
            send(nvim, "abc")
            wait(nvim, lambda: nvim.current.line == "あいうabc", "ASCII input after insert-mode jk")
            send(nvim, "jk")
            wait(nvim, lambda: nvim.eval("mode()") == "n", "ordinary insert jk still escapes")
            nvim.current.buffer[:] = [""]
            send(nvim, "i<C-j>Kanji<Space>")
            wait(nvim, lambda: nvim.current.line.startswith("▼"), "preedit before regaining focus")
            chosen = nvim.current.line.removeprefix("▼")
            nvim.exec_lua("vim.api.nvim_exec_autocmds('FocusLost', {})")
            assert nvim.call("goda_skk#is_enabled")
            nvim.exec_lua("vim.api.nvim_exec_autocmds('FocusGained', {})")
            send(nvim, "abc")
            wait(nvim, lambda: nvim.current.line == chosen + "abc" and nvim.eval("mode()") == "i"
                 and not nvim.call("goda_skk#is_enabled"), "focus return commits preedit and switches to ASCII")
        finally:
            stop(nvim)

        nvim = start()
        try:
            send(nvim, "/<C-j>aiueo")
            wait(nvim, lambda: nvim.call("getcmdline") == "あいうえお", "command-line first use")
            send(nvim, "jk")
            wait(nvim, lambda: nvim.eval("mode()") == "c" and nvim.call("getcmdtype") == "/"
                 and not nvim.call("goda_skk#is_enabled"), "jk disables SKK without leaving search")
            send(nvim, "abc")
            wait(nvim, lambda: nvim.call("getcmdline") == "あいうえおabc", "ASCII input after search jk")
            send(nvim, "<C-j>ai")
            wait(nvim, lambda: nvim.call("getcmdline") == "あいうえおabcあい", "kana before search focus return")
            nvim.exec_lua("vim.api.nvim_exec_autocmds('FocusGained', {})")
            send(nvim, "z")
            wait(nvim, lambda: nvim.call("getcmdline") == "あいうえおabcあいz" and nvim.eval("mode()") == "c"
                 and not nvim.call("goda_skk#is_enabled"), "search focus return stays in command-line mode")
            send(nvim, "<Esc>")
            wait(nvim, lambda: nvim.eval("mode()") == "n", "leave command line")
            send(nvim, "i<C-j>Kanji<Space>")
            wait(nvim, lambda: nvim.current.line == "▼" + selected, "restart promotes the learned candidate")
            send(nvim, "<C-g><Esc>")
        finally:
            stop(nvim)

        nvim = start()
        try:
            nvim.command("terminal " + os.environ["SKK_TEST_CAT"])
            send(nvim, "i<C-j>aiueo")
            wait(nvim, lambda: "あいうえお" in "\n".join(nvim.current.buffer[:]), "terminal first use")
            send(nvim, "jk")
            wait(nvim, lambda: nvim.eval("mode()") == "t" and not nvim.call("goda_skk#is_enabled"),
                 "jk disables SKK without leaving terminal mode")
            send(nvim, "abc")
            # A canonical cat PTY can echo j plus Goda's pre-edit erase as
            # j^H (as with the old escape rule). Neither case sends a literal k.
            wait(nvim, lambda: any(line in ("あいうえおabc", "あいうえおj^Habc")
                                  for line in nvim.current.buffer[:]), "ASCII input after terminal jk")
            send(nvim, "<C-j>ai")
            wait(nvim, lambda: any(line.endswith("あい") for line in nvim.current.buffer[:]), "terminal kana before focus return")
            nvim.exec_lua("vim.api.nvim_exec_autocmds('FocusGained', {})")
            send(nvim, "z")
            wait(nvim, lambda: any(line.endswith("あいz") for line in nvim.current.buffer[:])
                 and nvim.eval("mode()") == "t" and not nvim.call("goda_skk#is_enabled"),
                 "terminal focus return stays in terminal mode")
            send(nvim, "<C-\\><C-n>")
            wait(nvim, lambda: nvim.eval("mode()") == "n", "leave terminal")
            assert not nvim.call("goda_skk#is_enabled")
        finally:
            stop(nvim)

        # Seed an exact candidate independently of the system SKK dictionary.
        user_dict.write_text(
            ";; okuri-ari entries.\n;; okuri-nasi entries.\nてすと /テスト/\n",
            encoding="utf-8",
        )
        # Exercise terminal bytes after Goda's real mappings have been installed.
        capture = pathlib.Path(os.environ["XDG_STATE_HOME"]) / "terminal-keys"
        nvim = start()
        try:
            fixture = (
                "import os, sys, tty\n"
                "tty.setraw(0)\n"
                "with open(sys.argv[1], 'wb', buffering=0) as capture:\n"
                "    while data := os.read(0, 4096):\n"
                "        capture.write(data)\n"
            )
            nvim.exec_lua("""
              local python, fixture, path = ...
              vim.fn.jobstart({ python, "-u", "-c", fixture, path }, { term = true })
              local target = vim.api.nvim_get_current_buf()
              package.loaded.pterm = {
                buffer_context = function(buf)
                  if buf == target then
                    return { foreground = vim.g.skk_test_foreground }
                  end
                end,
              }
              vim.g.skk_test_foreground = "claude"
            """, sys.executable, fixture, str(capture))
            wait(nvim, capture.exists, "raw terminal is ready")
            send(nvim, "i<C-j>ai<CR>")
            wait(nvim, lambda: capture.read_bytes() == "あい\r".encode(),
                 "Claude receives CR from kana mode")
            nvim.vars["skk_test_foreground"] = ".codex-wrapped"
            send(nvim, "<S-CR>")
            wait(nvim, lambda: capture.read_bytes() == "あい\r\n".encode(),
                 "Codex receives LF")
            send(nvim, "Tesuto<Space>")
            wait(nvim, lambda: capture.read_bytes().endswith("▼テスト".encode()),
                 "terminal shows the test conversion candidate")
            before = capture.read_bytes()
            send(nvim, "<CR><S-CR>")
            assert nvim.vars["goda_skk#state"]["phase"] == "henkan"
            assert capture.read_bytes() == before, "Enter must not confirm/send an active conversion"
            send(nvim, "<C-y>")
            wait(nvim, lambda: nvim.vars["goda_skk#state"]["phase"] == "input"
                 and capture.read_bytes()[len(before):].endswith("テスト".encode()),
                 "Ctrl-Y confirms the candidate without submitting")
            send(nvim, "<CR>")
            wait(nvim, lambda: capture.read_bytes().endswith("テスト\r".encode()),
                 "Enter submits after confirmation")
            nvim.vars["skk_test_foreground"] = "claude-helper"
            send(nvim, "<CR>")
            wait(nvim, lambda: capture.read_bytes().endswith("テスト\r\n".encode()),
                 "unrelated foreground retains Goda's Enter")
            nvim.vars["skk_test_foreground"] = None
            send(nvim, "<CR>")
            wait(nvim, lambda: capture.read_bytes().endswith("テスト\r\n\n".encode()),
                 "missing foreground retains Goda's Enter")
            send(nvim, "l")
            wait(nvim, lambda: not nvim.call("goda_skk#is_enabled"), "return to terminal ASCII")
            assert nvim.eval('get(maparg("<CR>", "t", 0, 1), "desc", "")') != "Submit Claude or Codex prompt"
        finally:
            stop(nvim)

        nvim = start()
        try:
            nvim.exec_lua("""
              require("telescope")
              _G.skk_test_picker = function(custom_enter)
                vim.g.skk_test_submitted = nil
                require("telescope.pickers").new({}, {
                  prompt_title = "SKK test",
                  finder = require("telescope.finders").new_table({ results = { "あい", "漢字", "テスト" } }),
                  sorter = require("telescope.config").values.generic_sorter({}),
                  attach_mappings = function(buf, map)
                    local actions = require("telescope.actions")
                    local function finish()
                      vim.g.skk_test_submitted = require("telescope.actions.state").get_current_line()
                      actions.close(buf)
                    end
                    if custom_enter then
                      map("i", "<CR>", finish)
                    else
                      actions.select_default:replace(finish)
                    end
                    return true
                  end,
                }):find()
              end
            """)

            def open_picker(custom_enter):
                nvim.exec_lua("_G.skk_test_picker(...)", custom_enter)
                wait(nvim, lambda: nvim.eval("&filetype") == "TelescopePrompt"
                     and nvim.eval("mode()") == "i", "open Telescope prompt")

            def query():
                return nvim.exec_lua('return require("telescope.actions.state").get_current_line()')

            open_picker(False)
            send(nvim, "<C-j>ai")
            wait(nvim, lambda: query() == "あい", "type kana in Telescope")
            send(nvim, "<CR>")
            wait(nvim, lambda: nvim.vars.get("skk_test_submitted", "") == "あい",
                 "Enter passes the intact query to Telescope's default action")

            open_picker(False)
            send(nvim, "<C-j>qtesuto")
            wait(nvim, lambda: query() == "テスト", "type katakana in Telescope")
            # Reproduce the reset seen during the async preview: the input
            # phase is empty but the prompt's local Enter map is still active.
            nvim.exec_lua('vim.g["goda_skk#state"] = { phase = "", henkanFeed = "" }')
            assert nvim.eval('maparg("<CR>", "i", 0, 1).desc') == "Confirm SKK or submit prompt"
            send(nvim, "<CR>")
            wait(nvim, lambda: nvim.vars.get("skk_test_submitted", "") == "テスト",
                 "Enter still selects the result after the SKK input state resets")

            open_picker(True)
            send(nvim, "<C-j>Kanji<Space>")
            wait(nvim, lambda: query().startswith("▼"), "start candidate conversion in Telescope")
            candidate = query().removeprefix("▼")
            send(nvim, "<CR>")
            wait(nvim, lambda: query() == candidate, "first Enter confirms conversion")
            assert nvim.vars.get("skk_test_submitted", "") == ""
            send(nvim, "<CR>")
            wait(nvim, lambda: nvim.vars.get("skk_test_submitted", "") == candidate,
                 "second Enter runs the picker's custom mapping")

            open_picker(False)
            send(nvim, "<C-j>Tesuto<Space>")
            wait(nvim, lambda: query() == "▼テスト", "convert the reading to the test candidate")
            # Goda replays these hooks when nested dictionary registration returns.
            nvim.exec_lua("""
              for _, pattern in ipairs({ "goda-skk-enable-pre", "goda-skk-enable-post" }) do
                vim.api.nvim_exec_autocmds("User", { pattern = pattern })
              end
              assert(vim.fn.maparg("<Plug>(dotfiles-skk-prompt-enter)", "i", false, true).desc
                == "telescope|select_default", "do not replace the original mapping with our wrapper")
            """)
            send(nvim, "<CR>")
            wait(nvim, lambda: query() == "テスト", "Enter confirms the converted candidate")
            assert nvim.vars.get("skk_test_submitted", "") == ""
            for _ in range(2):
                send(nvim, "l")
                wait(nvim, lambda: not nvim.call("goda_skk#is_enabled"), "return to ASCII")
                send(nvim, "<C-j>")
                wait(nvim, lambda: nvim.call("goda_skk#is_enabled"), "re-enter kana mode")
                assert query() == "テスト"
            send(nvim, "<CR>")
            wait(nvim, lambda: nvim.vars.get("skk_test_submitted", "") == "テスト",
                 "Enter selects the converted text after switching modes")

            nvim.exec_lua("""
              vim.cmd.enew()
              vim.bo.buftype = "prompt"
              vim.fn.prompt_setprompt(0, "> ")
              vim.fn.prompt_setcallback(0, function(line) vim.g.skk_test_submitted = line end)
              vim.cmd.startinsert()
            """)
            wait(nvim, lambda: nvim.eval("mode()") == "i", "open native prompt")
            send(nvim, "<C-j>ai<CR>")
            wait(nvim, lambda: nvim.vars.get("skk_test_submitted", "") == "あい",
                 "Enter runs a native prompt with no mapping")
        finally:
            stop(nvim)

        print("Goda SKK: insert, conversion, cycling, learning/restart, jk, command-line, terminal, focus and prompts passed")
      '';
    in
    pkgs.runCommand "skk-input" { } ''
      export HOME="$TMPDIR/home"
      export XDG_CONFIG_HOME="$TMPDIR/config" XDG_DATA_HOME="$TMPDIR/data"
      export XDG_STATE_HOME="$TMPDIR/state" XDG_CACHE_HOME="$TMPDIR/cache"
      export XDG_RUNTIME_DIR="$TMPDIR/runtime"
      export GODA_SKK_SERVER=off
      export SKK_TEST_CAT=${pkgs.coreutils}/bin/cat
      export SKK_TEST_BUNDLE=${bundle}
      mkdir -p "$HOME"
      mkdir -m 0700 "$XDG_RUNTIME_DIR"
      ${python}/bin/python ${script} ${neovim}/bin/nvim
      touch "$out"
    '';
}
