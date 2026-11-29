local cache = require("null-ls.helpers.cache")
local rpc = require("null-ls.rpc")

for _, kind in ipairs({ "by_bufnr_async", "by_bufroot_async" }) do
  local params = { bufnr = vim.api.nvim_get_current_buf(), root = "/fixture" }
  local pending = {}
  local function record_result(key, value)
    pending[key] = value
  end
  local resolve = cache[kind](function(_, done) table.insert(pending, done) end)
  local function fetch(key)
    resolve(params, function(value) record_result(key, value) end)
  end

  fetch("old")
  assert(#pending == 1, kind)
  rpc.start({}).terminate()
  fetch("new")
  assert(#pending == 2, kind)

  pending[2]({ generation = "new" })
  pending[1]({ generation = "old" })
  assert(pending.old.generation == "old", kind)
  assert(pending.new.generation == "new", kind)
  pending.new.generation = "mutated"
  fetch("cached")
  assert(#pending == 2 and pending.cached.generation == "new", kind .. ": stale reply polluted the cache")

  rpc.start({}).terminate()
  fetch("miss")
  assert(#pending == 3, kind)
  pending[3](nil)
  fetch("cached_miss")
  assert(#pending == 3 and pending.cached_miss == false, kind .. ": negative result was not cached")
end
