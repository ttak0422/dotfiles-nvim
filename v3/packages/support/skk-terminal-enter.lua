-- Goda's terminal Enter normally emits LF. For the two prompt-driven TUIs,
-- send CR for submit and LF for a newline instead, without changing other jobs.
local foregrounds = {
  claude = true,
  codex = true,
  [".claude-wrapped"] = true,
  [".codex-wrapped"] = true,
}

local function is_agent_terminal(buf)
  local pterm = package.loaded.pterm
  local context = type(pterm) == "table"
    and type(pterm.buffer_context) == "function"
    and pterm.buffer_context(buf)
  return type(context) == "table" and foregrounds[context.foreground] == true
end

local group = vim.api.nvim_create_augroup("GodaSkkTerminalEnter", { clear = true })
vim.api.nvim_create_autocmd("User", {
  group = group,
  pattern = "goda-skk-enable-post",
  callback = function()
    if vim.bo.buftype ~= "terminal" or vim.api.nvim_get_mode().mode ~= "t" then
      return
    end

    local buf = vim.api.nvim_get_current_buf()
    -- Goda snapshots terminal mappings before enabling and restores them on
    -- disable. Keep its mappings as fallbacks for shells/other tools, including
    -- when the foreground changes while SKK stays enabled.
    for i, spec in ipairs({
      { lhs = "<CR>", send = "<CR>", desc = "Submit Claude or Codex prompt" },
      { lhs = "<S-CR>", send = "<NL>", desc = "Insert Claude or Codex newline" },
      { lhs = "<C-y>", desc = "Confirm Claude or Codex SKK conversion" },
    }) do
      local map = vim.fn.maparg(spec.lhs, "t", false, true)
      if map.desc ~= spec.desc then
        local keys, flags = vim.keycode(spec.lhs), "ni"
        if next(map) then
          local name = "<Plug>(dotfiles-skk-terminal-key-" .. i .. ")"
          local alias = vim.tbl_extend("force", map, {
            lhs = name,
            lhsraw = vim.keycode(name),
            buffer = 1,
          })
          alias.lhsrawalt = nil
          vim.fn.mapset("t", false, alias)
          keys, flags = alias.lhsraw, "mi"
        end

        vim.keymap.set("t", spec.lhs, function()
          local state = vim.g["goda_skk#state"] or {}
          if not vim.g["goda_skk#enabled"] or not is_agent_terminal(buf) then
            vim.api.nvim_feedkeys(keys, flags, false)
            return
          end
          local converting = state.phase == "henkan"
            or state.phase == "input:okurinasi"
            or state.phase == "input:okuriari"
          local handle = vim.fn["goda_skk#handle"]
          if not spec.send then
            if converting then
              handle("kakutei")
            else
              vim.api.nvim_feedkeys(keys, flags, false)
            end
            return
          end
          -- Don't submit a string that still contains Goda's preedit markers.
          if converting then
            vim.notify("Confirm SKK conversion with Ctrl-Y first", vim.log.levels.INFO)
            return
          end
          -- Goda prepends the committed romaji, if any, to this queued key.
          vim.api.nvim_feedkeys(vim.keycode(spec.send), "ni", false)
          handle("kakutei")
        end, { buffer = buf, nowait = true, desc = spec.desc })
      end
    end
  end,
})
