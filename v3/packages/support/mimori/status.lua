-- The sidebar owns only a status subscription. Mimori owns the editing UI.
local api = vim.api
local komado = require("komado")
local status = require("mimori.status")
local Line = require("komado.dsl").Line
local event = "DotfilesMimoriRows"
local heading = "Agent Status"
local detail_ns = api.nvim_create_namespace("DotfilesMimoriDetails")
local group = api.nvim_create_augroup("DotfilesMimoriStatus", { clear = true })
local unsubscribe, latest, scheduled, closing

local function visible()
  local s = komado.get_state("left")
  return s and s.winid and api.nvim_win_is_valid(s.winid)
    and api.nvim_win_get_tabpage(s.winid) == api.nvim_get_current_tabpage()
    and api.nvim_win_get_buf(s.winid) == s.bufnr
end

local function redraw()
  if visible() then api.nvim_exec_autocmds("User", { pattern = event, modeline = false }) end
end

-- Dismiss the displayed revision, never the session. A new turn, decision
-- request or queue change makes it eligible for the sidebar again.
local hidden, undo = {}, {}
local function activity(t)
  return { t.updated, t.run, t.result, t.status, t.queued, t.approvals, t.questions }
end

local preview
local function close_preview()
  if preview and api.nvim_win_is_valid(preview.win) then api.nvim_win_close(preview.win, true) end
  preview = nil
end

local function detail(t)
  local key = t and status.key(t.ref) or heading
  local toggle = preview and preview.key == key and api.nvim_win_is_valid(preview.win)
  close_preview()
  if toggle then return end
  local lines, colors
  if t then
    local label, hl = status.label(t)
    local model = t.actual_model and t.actual_model ~= "" and t.actual_model or t.model
    if not model or model == "" then model = "Default" end
    if t.effort and t.effort ~= "" then model = model .. " · " .. t.effort end
    lines = { t.title, label .. "  ·  " .. t.ref.profile, "Model     " .. model }
    colors = { "Title", hl }
    if (t.updated or 0) > 0 then
      table.insert(lines, "Updated   " .. os.date("%Y-%m-%d %H:%M", math.floor(t.updated / 1000)))
    end
    for _, count in ipairs({ { "Approvals", t.approvals }, { "Questions", t.questions }, { "Queued", t.queued } }) do
      if (count[2] or 0) > 0 then table.insert(lines, ("%-10s%d"):format(count[1], count[2])) end
    end
  else
    lines = { "Running", "Approval / Question / Stopping", "Done", "Stopped", "Failed / Disconnected / Offline" }
    colors = { "MimoriRunning", "MimoriWaiting", "MimoriDone", "MimoriMuted", "MimoriError" }
  end
  local width = math.max(1, math.min(72, vim.o.columns - 4))
  local buf, win = vim.lsp.util.open_floating_preview(lines, "text", {
    border = "rounded", focusable = false, max_width = width, wrap_at = width, max_height = 12,
  })
  preview = { win = win, key = key }
  for i, hl in ipairs(colors) do
    api.nvim_buf_set_extmark(buf, detail_ns, i - 1, 0, { end_row = i, hl_group = hl })
  end
end

local function dismiss(panel, first, last)
  local batch = {}
  for row = first, math.min(last, api.nvim_buf_line_count(panel.bufnr)) do
    local meta = panel:get_context(row)
    local item = meta and meta.ctx and meta.ctx.item
    if item and item.mimori_thread then
      local key = status.key(item.ref)
      batch[key] = activity(item.mimori_thread)
      hidden[key] = batch[key]
    end
  end
  if next(batch) then
    close_preview()
    table.insert(undo, batch)
    redraw()
  end
end

local function restore()
  while #undo > 0 do
    local changed = false
    for key, version in pairs(table.remove(undo)) do
      if hidden[key] == version then
        hidden[key] = nil
        changed = true
      end
    end
    if changed then return redraw() end
  end
end

-- Capture the displayed rows before leaving Visual mode or scheduling a redraw.
api.nvim_create_autocmd("User", {
  group = group, pattern = "KomadoWindowAfterOpen",
  callback = function(ev)
    if ev.data.position ~= "left" then return end
    local panel = komado.get_state("left")
    local opts = { buffer = panel.bufnr, silent = true }
    vim.keymap.set("n", "dd", function()
      local row = vim.fn.line(".")
      dismiss(panel, row, row + vim.v.count1 - 1)
    end, opts)
    vim.keymap.set("x", "d", function()
      local a, b = vim.fn.line("v"), vim.fn.line(".")
      api.nvim_feedkeys(vim.keycode("<Esc>"), "in", false)
      dismiss(panel, math.min(a, b), math.max(a, b))
    end, opts)
    vim.keymap.set("n", "u", restore, opts)
  end,
})

local function release()
  if unsubscribe then unsubscribe(); unsubscribe = nil end
  latest = nil
end

local function update(snapshot)
  -- Mimori already makes a private copy for each subscriber.
  latest = snapshot
  redraw()
end

-- A tab switch detaches and reattaches each panel without open/close
-- events. Check after that transition, including a native :close or buffer wipe.
local function sync()
  if scheduled then return end
  scheduled = true
  vim.schedule(function()
    scheduled = false
    if closing then return end
    if not visible() then release(); return end
    if not unsubscribe then unsubscribe = status.subscribe(update) else redraw() end
  end)
end
api.nvim_create_autocmd("User", {
  group = group, pattern = { "KomadoWindowAfterOpen", "KomadoWindowAfterClose" }, callback = sync,
})
api.nvim_create_autocmd({ "TabEnter", "WinClosed", "BufWinEnter", "BufWinLeave", "WinResized", "VimResized" }, {
  group = group, callback = sync,
})
api.nvim_create_autocmd("VimLeavePre", {
  group = group,
  callback = function()
    closing = true
    release()
  end,
})

-- Older Mimori versions split the launching window. Start those in the
-- editor to keep the status panel intact.
local function launch(action, ...)
  local mimori = require("mimori")
  if not mimori.toggle then
    local win = require("komado.state").provider_win()
    if not win then return end
    api.nvim_set_current_win(win)
  end
  mimori[action](...)
end

local function status_limit()
  local limit = (vim.g.mimori or {}).status_limit
  if type(limit) == "number" and limit > 0 and limit % 1 == 0 then return limit end
  return 10
end

local function filter_hidden(snapshot)
  if not next(hidden) then return snapshot end
  local threads, dismissed = {}, false
  for _, t in ipairs(snapshot.threads) do
    local key = status.key(t.ref)
    if hidden[key] and not vim.deep_equal(hidden[key], activity(t)) then hidden[key] = nil end
    if hidden[key] then
      dismissed = true
    elseif not t.archived then
      table.insert(threads, t)
    end
  end
  return { threads = threads, errors = snapshot.errors, warnings = snapshot.warnings }, dismissed
end

local rows = require("komado.utils").mapped_list(function()
  local panel = komado.get_state("left")
  local limit = status_limit()
  -- The initial render may run before the panel has subscribed.
  local view, dismissed = filter_hidden(latest or status.snapshot())
  if dismissed and #view.threads == 0 and not next(view.errors or {}) and not next(view.warnings or {}) then
    return { { text = "No visible sessions", hl = "MimoriMuted" } }
  end
  local shown, count = {}, 0
  for _, t in ipairs(view.threads) do
    if not t.archived then
      shown[status.key(t.ref)] = t
      count = count + 1
      if count == limit then break end
    end
  end
  local items = status.rows(view, { width = panel._content_width, limit = limit, show_status = false })
  for _, item in ipairs(items) do
    if item.ref then
      item.mimori_thread = shown[status.key(item.ref)]
      -- Older releases predate show_status and always prefix the label.
      if not status.title then item.text = item.text:gsub("^%S+  ", "") end
    end
  end
  return items
end, function(item)
  return Line({
    mappings = {
      ["<CR>"] = function(_, ctx) launch("open", ctx.ctx.item.ref) end,
      K = function(_, ctx)
        local thread = ctx.ctx.item.mimori_thread
        if thread then detail(thread) end
      end,
    },
    { provider = item.text, hl = item.hl },
  })
end)

local section = {
  Line({
    mappings = {
      ["<CR>"] = function() launch("open") end,
      K = function() detail() end,
    },
    { provider = heading, hl = "Title" },
  }),
  { update = { "User", pattern = event }, rows },
}

if require("mimori").context then
  local context = require("mimori.context")
  local function focus()
    local right = komado.get_state("right")
    local win = right and right.winid
    if win and api.nvim_win_is_valid(win) and api.nvim_win_get_tabpage(win) == api.nvim_get_current_tabpage()
      and api.nvim_win_get_buf(win) == right.bufnr and vim.bo[right.bufnr].filetype:match("^mimori") then
      -- Open from the visible draft or thread to keep its reply destination.
      api.nvim_set_current_win(win)
      if vim.bo[right.bufnr].filetype == "mimori-context" then return end
    else
      local editor = require("komado.state").provider_win()
      if editor then api.nvim_set_current_win(editor) end
    end
    launch("context")
  end
  table.insert(section, Line({
    mappings = { ["<CR>"] = focus },
    { provider = "Work Context", hl = "Title" },
  }))
  table.insert(section, {
    update = { "User", pattern = "MimoriContextChanged" },
    require("komado.utils").mapped_list(function()
      local item = context.summary()
      if not item then return {} end
      local out = { { text = item.label, hl = item.stale and "WarningMsg" or "Normal" } }
      if item.stale then
        table.insert(out, { text = "Refresh failed", hl = "WarningMsg" })
      else
        if item.state then
          local state = item.state .. (item.watching and " · Watching" or "")
          table.insert(out, { text = state, hl = item.watching and "MimoriRunning" or "Comment" })
        end
        if item.review then table.insert(out, { text = item.review, hl = "Comment" }) end
        if item.checks then table.insert(out, { text = item.checks, hl = item.hl }) end
      end
      return out
    end, function(item)
      return Line({
        mappings = { ["<CR>"] = focus },
        { provider = item.text, hl = item.hl },
      })
    end),
  })
end

return {
  heading = heading,
  new = function() launch("new", "") end,
  refresh = function()
    -- A settings change needs a redraw even when the session data is unchanged.
    redraw()
    status.refresh()
  end,
  section = section,
}
