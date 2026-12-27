local api, fn = vim.api, vim.fn
for _, tool in ipairs({ "dotnet", "csharp-ls", "fsautocomplete", "fantomas" }) do
  assert(fn.executable(tool) == 1, "missing " .. tool)
end
assert(vim.uv.fs_realpath(fn.exepath("dotnet")):find(vim.uv.fs_realpath(vim.env.DOTNET_ROOT), 1, true))
assert(vim.lsp.is_enabled("csharp_ls") and vim.lsp.is_enabled("ionide"))
assert(not vim.lsp.is_enabled("roslyn_ls") and not vim.lsp.is_enabled("omnisharp"))
assert(not vim.lsp.is_enabled("fsautocomplete"), "Ionide already starts FsAutoComplete")
assert(#vim.lsp.get_clients({ name = "csharp_ls" }) == 0 and #vim.lsp.get_clients({ name = "ionide" }) == 0)

vim.env.DOTNET_CLI_TELEMETRY_OPTOUT = "1"
vim.env.DOTNET_GENERATE_ASPNET_CERTIFICATE = "false"
vim.env.DOTNET_NOLOGO = "1"
-- Roslyn asks macOS for the application data folder when finding references.
-- In a Nix builder that otherwise resolves to the read-only /var/empty/Library.
vim.env.CFFIXED_USER_HOME = vim.env.HOME
local root = fn.tempname() .. " 日本語/inner"
fn.mkdir(root, "p")
root = assert(vim.uv.fs_realpath(root))
local function dotnet(...)
  local r = vim.system({ "dotnet", ... }, { cwd = root, text = true }):wait(30000)
  assert(r.code == 0, r.stdout .. r.stderr)
  return r.stdout
end

local sdks = vim.split(dotnet("--list-sdks"), "\n", { trimempty = true })
assert(#sdks == 1 and vim.startswith(sdks[1], "11."), "expected the shared .NET 11 SDK: " .. vim.inspect(sdks))

-- Both templates restore from SDK packs, including the bundled FSharp.Core.
fn.writefile({ "<configuration><packageSources><clear /></packageSources></configuration>" }, root .. "/NuGet.Config")
-- A legacy solution above our .slnx must not capture C# or F#.
dotnet("new", "sln", "-n", "Outer", "--format", "sln", "-o", vim.fs.dirname(root))
dotnet("new", "sln", "-n", "Example")
dotnet("new", "console", "-lang", "C#", "-o", "CsApp", "--no-restore")
dotnet("new", "console", "-lang", "F#", "-o", "FsApp", "--no-restore")
dotnet("sln", "add", "CsApp", "FsApp")
fn.writefile({
  "class Program {",
  "    static int Twice(int x) => 2 * x;",
  "    static void Main() { Twice(2); }",
  "}",
}, root .. "/CsApp/Program.cs")
fn.writefile({ "module Program", "let twice x = x * 2", 'printfn "%d" (twice 2)' }, root .. "/FsApp/Program.fs")
fn.writefile({ 'printfn "fsi-%d" (6 * 7)' }, root .. "/test.fsx")
dotnet("build", "--disable-build-servers", "-p:NuGetAudit=false")
assert(dotnet("fsi", "--exec", "test.fsx"):find("fsi-42", 1, true))

local function check(file, ft, name, column, symbol)
  local path = root .. "/" .. file
  vim.cmd.edit(fn.fnameescape(path))
  local buf = api.nvim_get_current_buf()
  assert(vim.bo[buf].filetype == ft, vim.bo[buf].filetype)
  local client
  assert(vim.wait(15000, function()
    client = vim.lsp.get_clients({ name = name, bufnr = buf })[1]
    return client and client.initialized
  end, 50), name .. " failed to attach")
  assert(vim.b[buf].lsp_attached and client.config.capabilities.textDocument.completion.completionItem.snippetSupport)
  assert(#vim.lsp.get_clients({ name = name, bufnr = buf }) == 1)
  local params = { textDocument = { uri = vim.uri_from_bufnr(buf) }, position = { line = 2, character = column } }
  -- A cold project build can outlast LSP initialization when all profiles
  -- start MSBuild in parallel. Wait for the definition itself.
  local last_result
  local resolved = vim.wait(30000, function()
    local response, err = client:request_sync("textDocument/definition", params, 5000, buf)
    local locations = response and response.result
    local location = locations and (locations[1] or locations)
    last_result = err or (response and response.err) or location
    return location and location.uri and vim.uri_to_fname(location.uri) == path and location.range.start.line == 1
  end, 200)
  assert(resolved, name .. " did not resolve the local definition in " .. file .. ": " .. vim.inspect(last_result))
  local function request(method, context)
    local query = vim.tbl_extend("force", params, { context = context })
    local response, err = client:request_sync("textDocument/" .. method, query, 10000, buf)
    assert(response and response.result,
      name .. " failed " .. method .. ": " .. vim.inspect(err or (response and response.err)))
    return response.result
  end
  local result = request("completion", { triggerKind = 1 })
  assert(vim.iter(result.items or result):any(function(item)
    return item.label == symbol
  end), name .. " did not complete " .. symbol)
  local references = request("references", { includeDeclaration = true })
  local lines = {}
  for _, ref in ipairs(references) do
    if vim.uri_to_fname(ref.uri) == path then lines[ref.range.start.line] = true end
  end
  assert(lines[1] and lines[2], name .. " did not find the definition and use of " .. symbol)
  return client
end

local function format(source, expected, formatter)
  api.nvim_buf_set_lines(0, 1, 2, false, { source })
  local requests = {}
  local handler = api.nvim_create_autocmd("LspRequest", {
    buffer = 0,
    callback = function(event)
      local r = event.data.request
      if r.type == "pending" and r.method == "textDocument/formatting" then
        requests[#requests + 1] = vim.lsp.get_client_by_id(event.data.client_id).name
      end
    end,
  })
  fn.maparg("<C-CR>", "n", false, true).callback()
  api.nvim_del_autocmd(handler)
  assert(vim.deep_equal(requests, { formatter }), vim.inspect(requests))
  assert(vim.iter(api.nvim_buf_get_lines(0, 0, -1, false)):any(function(line)
    return vim.trim(line) == expected
  end), "unexpected formatting from " .. formatter)
  vim.cmd("silent write")
end

local cs = check("CsApp/Program.cs", "cs", "csharp_ls", 26, "Twice")
assert(cs.root_dir == root, "expected the .slnx root")
format("    static int Twice(int x)=>2*x;", "static int Twice(int x) => 2 * x;", "csharp_ls")
local cs_buf = api.nvim_get_current_buf()
local previous = fn.maparg("<M-CR>", "n")
local fs = check("FsApp/Program.fs", "fsharp", "ionide", 15, "twice")
local fs_buf = api.nvim_get_current_buf()
assert(fs.root_dir == root, "F# must use the shared solution root")
assert(fn.exists(":FsiEvalBuffer") == 2 and fn.exists(":FsiShow") == 2)
assert(fn.maparg("<M-CR>", "n", false, true).buffer == 1)
assert(vim.lsp.codelens.is_enabled({ bufnr = 0 }))
local function projects(directory, project)
  assert(vim.wait(10000, function()
    return vim.tbl_contains(fn["fsharp#getLoadedProjects"](), directory .. "/" .. project)
  end, 50), "project was not loaded: " .. project)
  for _, path in ipairs(fn["fsharp#getLoadedProjects"]()) do
    assert(vim.startswith(path, directory .. "/"), "project from another solution: " .. path)
  end
  assert(fn.execute("FSharpShowLoadedProjects"):find(project, 1, true))
end
projects(root, "FsApp/FsApp.fsproj")
assert(not fn.execute("messages"):find("[FSAC] Loading", 1, true))
-- Fantomas via none-ls is the only F# formatter.
format("let twice x=x*2", "let twice x = x * 2", "null-ls")
vim.cmd.edit(fn.fnameescape(root .. "/test.fsx"))
assert(vim.bo.filetype == "fsharp" and vim.wait(5000, function()
  return vim.lsp.buf_is_attached(0, fs.id)
end), "the script must reuse the project's server")
assert(#vim.lsp.get_clients({ name = "ionide" }) == 1)
assert(#vim.lsp.get_clients({ name = "csharp_ls" }) == 1)
assert(not vim.lsp.buf_is_attached(cs_buf, fs.id) and not vim.lsp.buf_is_attached(0, cs.id))
vim.cmd.FsiEvalBuffer()
assert(vim.wait(15000, function()
  for _, buf in ipairs(api.nvim_list_bufs()) do
    if vim.bo[buf].buftype == "terminal" and api.nvim_buf_get_name(buf):find("dotnet fsi", 1, true) then
      return vim.tbl_contains(api.nvim_buf_get_lines(buf, 0, -1, false), "fsi-42")
    end
  end
end, 50), "F# Interactive did not evaluate the script")
fn["fsharp#quitFsi"]()
-- Notifications from a second server must not change the first solution's
-- project list or cause :FSharpReloadWorkspace to load foreign files.
local other = fn.tempname() .. " second"
fn.mkdir(other, "p")
other = assert(vim.uv.fs_realpath(other))
fn.writefile(fn.readfile(root .. "/NuGet.Config"), other .. "/NuGet.Config")
fn.writefile(fn.readfile(root .. "/FsApp/FsApp.fsproj"), other .. "/Other.fsproj")
fn.writefile({ '<Solution><Project Path="Other.fsproj" /></Solution>' }, other .. "/Other.slnx")
fn.writefile({ 'printfn "second"' }, other .. "/Program.fs")
dotnet("restore", other .. "/Other.fsproj", "--disable-build-servers", "-p:NuGetAudit=false")
vim.cmd.edit(fn.fnameescape(other .. "/Program.fs"))
projects(other, "Other.fsproj")
local second = vim.lsp.get_clients({ name = "ionide", bufnr = 0 })
assert(#second == 1 and second[1].id ~= fs.id and second[1].root_dir == other)
api.nvim_set_current_buf(fs_buf)
projects(root, "FsApp/FsApp.fsproj")
local call, reloaded = require("ionide").call
require("ionide").call = function(method, params, ...)
  if method == "fsharp/workspaceLoad" then reloaded = params.TextDocuments end
  return call(method, params, ...)
end
vim.cmd.FSharpReloadWorkspace()
require("ionide").call = call
assert(reloaded and #reloaded > 0)
for _, doc in ipairs(reloaded) do
  assert(vim.startswith(vim.uri_to_fname(doc.Uri), root .. "/"), doc.Uri)
end
second[1]:stop(true)
api.nvim_set_current_buf(cs_buf)
assert(fn.maparg("<M-CR>", "n") == previous, "F# mappings leaked into C#")
assert(vim.v.errmsg == "", vim.v.errmsg)
cs:stop(true)
fs:stop(true)
