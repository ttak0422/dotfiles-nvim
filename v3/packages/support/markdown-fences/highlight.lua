local api = vim.api
local ts = vim.treesitter
local watching, pending = {}, {}

-- Neovim checks conceal directives before evaluating predicates. Leaving
-- even a never-matching directive in the host query forces synchronous
-- parsing when a caller asks for a window's visible rows. Keep the stock
-- query in other filetypes and all captures inside Markdown code blocks.
local highlights = ...
local queries = { markdown = highlights:gsub('%(#set!%s+conceal[_%a]*%s+""%)', "") }

local function stop(buf)
	vim.cmd(("noautocmd lua vim.treesitter.stop(%d)"):format(buf))
end

local function start_fences(buf)
	local parser = assert(ts.get_parser(buf, "markdown"))
	-- The native ftplugin has already attached its default highlighter.
	-- Replace it before handing the same parser a buffer-local query.
	stop(buf)
	ts.highlighter.new(parser, { queries = queries })
end

-- Every CommonMark fence has one of these runs, even inside lists and quotes.
-- A false positive just starts the real parser, which decides all boundaries.
local marker = vim.regex([[\V```\|~~~]])
local function has_marker(buf, first, last)
	for row = first, last - 1 do
		if marker:match_line(buf, row) then
			return true
		end
	end
	return false
end

local function changed(_, buf, _, first, _, last)
	if vim.bo[buf].filetype == "markdown" then
		if not has_marker(buf, first or 0, last or api.nvim_buf_line_count(buf)) then
			return
		end
		-- Buffer callbacks run under textlock. The user can change filetype
		-- or close the buffer before the scheduled activation.
		vim.schedule(function()
			if api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "markdown" then
				start_fences(buf)
			end
		end)
	end
	watching[buf] = nil
	return true
end

-- The native ftplugin starts Tree-sitter. Wait until syntaxset has run,
-- then stop before the first redraw can parse a long paragraph. Do not
-- restore Vim's regex syntax while tearing down the highlighter.
local function stop_prose(buf)
	if not pending[buf] then
		return
	end
	pending[buf] = nil
	if watching[buf] and api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "markdown" then
		stop(buf)
		if vim.bo[buf].syntax ~= "" then
			vim.bo[buf].syntax = ""
		end
	end
end

api.nvim_create_autocmd("BufWinEnter", {
	group = "v3_markdown_fences",
	callback = function(event)
		stop_prose(event.buf)
	end,
})

return function(buf)
	-- Nagi swaps in its own preview parser after FileType. Leave the
	-- highlighter installed by Neovim's ftplugin for Nagi to manage.
	if vim.g.nagi then
		return
	end
	if has_marker(buf, 0, api.nvim_buf_line_count(buf)) then
		pending[buf] = nil
		start_fences(buf)
		return
	end
	if not watching[buf] then
		watching[buf] = api.nvim_buf_attach(buf, false, {
			on_lines = changed,
			on_reload = changed,
			on_detach = function()
				watching[buf] = nil
			end,
		})
	end
	-- A filetype change on an existing or hidden buffer has no BufWinEnter.
	if not pending[buf] then
		pending[buf] = true
		vim.schedule(function()
			stop_prose(buf)
		end)
	end
end
