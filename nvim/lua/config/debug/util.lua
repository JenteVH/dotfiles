local M = {}

function M.mason(path)
  return vim.fn.stdpath("data") .. "/mason/" .. path
end

function M.tools(path)
  return vim.fn.stdpath("data") .. "/debug-tools/" .. path
end

function M.executable(...)
  for _, name in ipairs({ ... }) do
    local path = vim.fn.exepath(name)
    if path ~= "" then return path end
  end
end

function M.require_executable(...)
  local names = { ... }
  return assert(M.executable(unpack(names)), "Missing " .. table.concat(names, " / ") .. "; run :DapInstall and :DapHealth")
end

function M.root(markers)
  return vim.fs.root(0, markers or { ".git" }) or vim.fn.getcwd()
end

function M.port(default)
  local value = tonumber(vim.fn.input("Debug port: ", tostring(default)))
  if not value or value < 1 or value > 65535 then return require("dap").ABORT end
  return value
end

-- JSON keeps quoted spaces intact and never executes shell substitutions.
function M.arguments()
  local input = vim.fn.input('Arguments (JSON array): ', '[]')
  local ok, args = pcall(vim.json.decode, input)
  if not ok or type(args) ~= "table" or not vim.islist(args) then
    vim.notify('Expected a JSON array, e.g. ["--config", "path with spaces.yaml"]', vim.log.levels.ERROR)
    return require("dap").ABORT
  end
  for _, arg in ipairs(args) do
    if type(arg) ~= "string" then return require("dap").ABORT end
  end
  return args
end

function M.program()
  local path = vim.fn.input("Executable: ", vim.fn.getcwd() .. "/", "file")
  if path == "" then return require("dap").ABORT end
  return vim.fn.fnamemodify(path, ":p")
end

return M
