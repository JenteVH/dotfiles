local M = {}

function M.configurations()
  local path = vim.fn.getcwd() .. "/.nvim/dap.lua"
  local contents = vim.secure.read(path)
  if not contents then return {} end

  local function failed(message)
    vim.notify("Cannot load " .. path .. ":\n" .. tostring(message), vim.log.levels.ERROR)
    return {}
  end

  local chunk, error_message = loadstring(contents, "@" .. path)
  if not chunk then return failed(error_message) end
  local ok, configurations = pcall(chunk)
  if not ok then return failed(configurations) end
  if type(configurations) ~= "table" or not vim.islist(configurations) then
    return failed("Expected a list of debug configurations")
  end
  for index, config in ipairs(configurations) do
    if type(config) ~= "table" or type(config.name) ~= "string"
      or type(config.type) ~= "string" or type(config.request) ~= "string" then
      return failed("Configuration " .. index .. " needs name, type, and request strings")
    end
  end
  return configurations
end

function M.setup()
  local providers = require("dap").providers.configs
  providers["dap.launch.json"] = nil
  providers["dap.project.lua"] = M.configurations
end

return M
