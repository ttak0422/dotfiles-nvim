-- Goda installs a buffer-local Enter map and replays a literal newline with
-- remapping disabled. Preserve the prompt's action, not that literal newline.
local enter = "<CR>"
local prompt_enter = "<Plug>(dotfiles-skk-prompt-enter)"
local pending
local group = vim.api.nvim_create_augroup("GodaSkkPromptEnter", { clear = true })

vim.api.nvim_create_autocmd("User", {
  group = group,
  pattern = "goda-skk-enable-pre",
  callback = function()
    pending = nil
    if vim.bo.buftype == "prompt" and vim.api.nvim_get_mode().mode:sub(1, 1) == "i" then
      pending = { buf = vim.api.nvim_get_current_buf(), map = vim.fn.maparg(enter, "i", false, true) }
    end
  end,
})

vim.api.nvim_create_autocmd("User", {
  group = group,
  pattern = "goda-skk-enable-post",
  callback = function()
    local saved = pending
    pending = nil
    if not saved or saved.buf ~= vim.api.nvim_get_current_buf() then
      return
    end

    local keys, flags = vim.keycode(enter), "ni"
    if next(saved.map) then
      -- mapset preserves callbacks and mapping flags, including expression
      -- and recursive mappings. Goda removes the alias when restoring maps.
      saved.map.lhs = prompt_enter
      saved.map.lhsraw = vim.keycode(prompt_enter)
      saved.map.lhsrawalt = nil
      saved.map.buffer = 1
      vim.fn.mapset("i", false, saved.map)
      keys, flags = saved.map.lhsraw, "mi"
    end

    vim.keymap.set("i", enter, function()
      local handle = vim.fn["goda_skk#handle"]
      local state = vim.g["goda_skk#state"] or {}
      -- The prompt mapping can survive an SKK reset during asynchronous preview.
      -- With no active composition, Enter still belongs to the picker.
      if not vim.g["goda_skk#enabled"] or state.phase == nil or state.phase == "" then
        vim.api.nvim_feedkeys(keys, flags, false)
        return
      end
      if state.phase ~= "input" then
        handle("handleKey", { "<cr>" })
        return
      end
      -- Queue the prompt action behind any pending romaji Goda commits.
      vim.api.nvim_feedkeys(keys, flags, false)
      handle("kakutei")
    end, { buffer = saved.buf, nowait = true, desc = "Confirm SKK or submit prompt" })
  end,
})
