-- Real GTR list calls have a 15 s deadline. Wait for that result plus
-- Telescope's first render, and report CLI errors as soon as they arrive.
local function open_gtr_picker(opts, notices, selected)
  local start = #notices
  require("config.telescope_worktrees").pick(opts)
  local failure
  local ready = vim.wait(16000, function()
    for i = start + 1, #notices do
      if vim.startswith(notices[i], "gtr worktrees:") then
        failure = notices[i]
        return true
      end
    end
    return vim.bo.filetype == "TelescopePrompt" and (not selected or selected() ~= nil)
  end, 10)
  assert(ready and not failure, failure or "GTR picker did not open: " .. vim.inspect(notices))
end
