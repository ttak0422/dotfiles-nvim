-- Goda installs a buffer-local Enter map and replays a literal newline with
-- remapping disabled. Preserve the prompt's action, not that literal newline.
local enter = "<CR>"
local prompt_enter = "<Plug>(dotfiles-skk-prompt-enter)"
local pending
local installed = {}
local group = vim.api.nvim_create_augroup("GodaSkkPromptEnter", { clear = true })

vim.api.nvim_create_autocmd("BufWipeout", {
  group = group,
  callback = function(ev)
    installed[ev.buf] = nil
  end,
})

vim.api.nvim_create_autocmd("User", {
  group = group,
  pattern = "goda-skk-enable-pre",
  callback = function()
    pending = nil
    if vim.bo.buftype == "prompt" and vim.api.nvim_get_mode().mode:sub(1, 1) == "i" then
      local buf = vim.api.nvim_get_current_buf()
      local map = vim.fn.maparg(enter, "i", false, true)
      local previous = installed[buf]
      -- Goda can rerun these hooks after nested input or while a stale
      -- buffer-local handler is still installed. Never wrap our own handler.
      if previous and map.callback == previous.callback then
        map = previous.original
      end
      pending = { buf = buf, map = map }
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
      local alias = vim.tbl_extend("force", saved.map, {
        lhs = prompt_enter,
        lhsraw = vim.keycode(prompt_enter),
        buffer = 1,
      })
      alias.lhsrawalt = nil
      vim.fn.mapset("i", false, alias)
      keys, flags = alias.lhsraw, "mi"
    end

    local function submit()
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
    end
    installed[saved.buf] = { original = saved.map, callback = submit }
    vim.keymap.set("i", enter, submit, { buffer = saved.buf, nowait = true, desc = "Confirm SKK or submit prompt" })
  end,
})
