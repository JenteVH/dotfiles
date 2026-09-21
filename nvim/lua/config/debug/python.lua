local M = {}
function M.setup()
  local util, python, dap = require("config.debug.util"), require("dap-python"), require("dap")
  python.setup(util.mason("packages/debugpy/venv/bin/python"))
  -- Leave test-runner and project-venv discovery to dap-python.
  table.insert(dap.configurations.python, {
    name = "Attach to debugpy", type = "python", request = "attach",
    connect = function() return { host = "127.0.0.1", port = util.port(5678) } end,
  })
  table.insert(dap.configurations.python, {
    name = "Attach to Docker debugpy", type = "python", request = "attach",
    connect = function() return { host = "127.0.0.1", port = util.port(5678) } end,
    pathMappings = function()
      return { { localRoot = vim.fn.getcwd(), remoteRoot = vim.fn.input("Container source root: ", "/app") } }
    end,
  })
end
return M
