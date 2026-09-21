local M = {}
function M.setup()
  local dap, util = require("dap"), require("config.debug.util")
  for _, name in ipairs({ "pwa-node", "pwa-chrome", "node", "chrome" }) do
    dap.adapters[name] = {
      type = "server", host = "127.0.0.1", port = "${port}",
      executable = { command = util.mason("bin/js-debug-adapter"), args = { "${port}", "127.0.0.1" } },
      enrich_config = function(config, callback)
        config = vim.deepcopy(config)
        config.__workspaceFolder = config.__workspaceFolder or config.cwd or vim.fn.getcwd()
        if config.type == "node" then config.type = "pwa-node" end
        if config.type == "chrome" then config.type = "pwa-chrome" end
        callback(config)
      end,
    }
  end
  local configs = {
    { name = "Node: launch file", type = "pwa-node", request = "launch", program = "${file}", cwd = "${workspaceFolder}",
      sourceMaps = true, skipFiles = { "<node_internals>/**" }, console = "integratedTerminal" },
    { name = "Node: attach inspector", type = "pwa-node", request = "attach", address = "127.0.0.1",
      port = function() return util.port(9229) end, cwd = "${workspaceFolder}", sourceMaps = true },
    { name = "Chrome: debug web app", type = "pwa-chrome", request = "launch",
      url = function() return vim.fn.input("Application URL: ", "http://localhost:3000") end,
      webRoot = "${workspaceFolder}", sourceMaps = true },
  }
  for _, ft in ipairs({ "javascript", "javascriptreact", "typescript", "typescriptreact" }) do
    dap.configurations[ft] = vim.deepcopy(configs)
  end
  -- Compile TS with sourceMap enabled, then choose its emitted JS entry point.
  for _, ft in ipairs({ "typescript", "typescriptreact" }) do
    dap.configurations[ft][1].name = "Node: launch compiled TypeScript"
    dap.configurations[ft][1].program = util.program
    dap.configurations[ft][1].outFiles = { "${workspaceFolder}/**/*.js", "!**/node_modules/**" }
  end
end
return M
