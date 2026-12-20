-- The sidebar owns only a status subscription. Mimori owns the editing UI.
local api = vim.api
local komado = require("komado")
local status = require("mimori.status")
local Line = require("komado.dsl").Line
local event = "DotfilesMimoriRows"
local group = api.nvim_create_augroup("DotfilesMimoriStatus", { clear = true })
local unsubscribe, scheduled

local function visible()
  local s = komado.get_state()
  return s and s.winid and api.nvim_win_is_valid(s.winid)
    and api.nvim_win_get_tabpage(s.winid) == api.nvim_get_current_tabpage()
    and api.nvim_win_get_buf(s.winid) == s.bufnr
end

local function redraw()
  if visible() then api.nvim_exec_autocmds("User", { pattern = event, modeline = false }) end
end

local function release()
  if unsubscribe then unsubscribe(); unsubscribe = nil end
end

-- A tab switch detaches and reattaches the singleton sidebar without open/close
-- events. Check after that transition, including a native :close or buffer wipe.
local function sync()
  if scheduled then return end
  scheduled = true
  vim.schedule(function()
    scheduled = false
    if not visible() then release(); return end
    if not unsubscribe then unsubscribe = status.subscribe(redraw) else redraw() end
  end)
end
api.nvim_create_autocmd("User", {
  group = group, pattern = { "KomadoWindowAfterOpen", "KomadoWindowAfterClose" }, callback = sync,
})
api.nvim_create_autocmd({ "TabEnter", "WinClosed", "BufWinEnter", "BufWinLeave", "WinResized", "VimResized" }, {
  group = group, callback = sync,
})
api.nvim_create_autocmd("VimLeavePre", { group = group, callback = release })

local function open(_, ctx)
  local ref = ctx.ctx.item.ref
  local sidebar = komado.get_state().winid
  local tab = api.nvim_get_current_tabpage()
  local function editor(win)
    if not win or win == sidebar or not api.nvim_win_is_valid(win) then return false end
    return api.nvim_win_get_tabpage(win) == tab and api.nvim_win_get_config(win).relative == ""
      and not vim.wo[win].previewwindow and vim.fn.win_gettype(win) == ""
  end
  local win = require("komado.state").get_prior_win(tab)
  if not editor(win) then
    win = vim.iter(api.nvim_tabpage_list_wins(tab)):find(editor)
  end
  if not win then
    vim.notify("Open an editing window for Mimori first", vim.log.levels.WARN)
    return
  end
  api.nvim_set_current_win(win)
  require("mimori").open(ref)
end

return {
  update = { "User", pattern = event },
  require("komado.utils").mapped_list(function()
    local s = komado.get_state()
    local rows = status.rows(status.snapshot(), { width = s and s._content_width or 36, limit = 10 })
    return vim.list_extend({ { text = "Mimori", hl = "Title" } }, rows)
  end, function(item)
    return Line({
      mappings = { ["<CR>"] = open },
      { provider = item.text, hl = item.hl },
    })
  end),
}
