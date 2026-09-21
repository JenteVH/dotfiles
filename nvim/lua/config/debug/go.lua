local M = {}
function M.setup()
  require("dap-go").setup({
    delve = { path = require("config.debug.util").mason("bin/dlv"), initialize_timeout_sec = 20 },
    dap_configurations = {
      { name = "Attach to remote Delve", type = "go", request = "attach", mode = "remote",
        host = "127.0.0.1", port = function() return require("config.debug.util").port(38697) end },
    },
  })
end
return M
