local M = {}
-- Load the pretty-printers supplied by the active Rust toolchain.
local function rust_formatters(config)
  if not config.cargo and vim.bo.filetype ~= "rust" then return config end
  local result = vim.system({ "rustc", "--print", "sysroot" }, { text = true, cwd = config.cwd }):wait()
  if result.code == 0 then
    local dir = vim.trim(result.stdout) .. "/lib/rustlib/etc/"
    local commands = vim.deepcopy(config.initCommands or {})
    if vim.fn.filereadable(dir .. "lldb_lookup.py") == 1 then
      table.insert(commands, 'command script import "' .. dir .. 'lldb_lookup.py"')
    end
    if vim.fn.filereadable(dir .. "lldb_commands") == 1 then
      table.insert(commands, 'command source -s 0 "' .. dir .. 'lldb_commands"')
    end
    config.initCommands = commands
  end
  return config
end

function M.setup()
  local dap, util = require("dap"), require("config.debug.util")
  dap.adapters.lldb = function(callback)
    callback({
      type = "executable", command = util.require_executable("lldb-dap", "lldb-vscode"),
      enrich_config = function(config, on_config)
        config = rust_formatters(config)
        if config.cargo then
          local options = vim.deepcopy(config.cargo)
          options.cwd = options.cwd or config.cwd
          require("config.debug.cargo").build(options, function(program)
            config = vim.deepcopy(config)
            config.program, config.cargo = program, nil
            on_config(config)
          end)
        else on_config(config) end
      end,
    })
  end
  local configs = {
    { name = "Launch executable", type = "lldb", request = "launch", program = util.program, cwd = "${workspaceFolder}" },
    { name = "Launch executable with arguments", type = "lldb", request = "launch", program = util.program, args = util.arguments, cwd = "${workspaceFolder}" },
    { name = "Attach to process", type = "lldb", request = "attach", pid = require("dap.utils").pick_process, cwd = "${workspaceFolder}" },
  }
  for _, ft in ipairs({ "c", "cpp", "objc", "objcpp" }) do dap.configurations[ft] = vim.deepcopy(configs) end
  dap.configurations.rust = {
    { name = "Cargo: build and debug binary", type = "lldb", request = "launch", cargo = { args = { "build", "--bins" } }, cwd = "${workspaceFolder}" },
    { name = "Cargo: build and debug binary with arguments", type = "lldb", request = "launch", cargo = { args = { "build", "--bins" } }, args = util.arguments, cwd = "${workspaceFolder}" },
    { name = "Cargo: debug tests", type = "lldb", request = "launch", cargo = { args = { "test", "--no-run" } }, args = { "--nocapture" }, cwd = "${workspaceFolder}" },
  }
  vim.list_extend(dap.configurations.rust, vim.deepcopy(configs))

end

return M
