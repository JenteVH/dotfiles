local M = {}
function M.runtime_args()
  local args = { "-dxdebug.mode=debug", "-dxdebug.start_with_request=yes" }
  local loaded = vim.system({ "php", "-r", "echo extension_loaded('xdebug') ? 'yes' : 'no';" }, { text = true }):wait()
  if loaded.code == 0 and loaded.stdout == "yes" then return args end
  local api = vim.system({ "php", "-r", 'echo PHP_MAJOR_VERSION, ".", PHP_MINOR_VERSION, "-", PHP_ZTS, "-", PHP_DEBUG;' }, { text = true }):wait()
  local path = require("config.debug.util").tools("php/" .. vim.trim(api.stdout or "") .. "/xdebug.so")
  assert(api.code == 0 and vim.fn.filereadable(path) == 1, "Xdebug missing for this PHP version. See DEBUGGING.md and run scripts/install-debug-runtimes.py")
  table.insert(args, 1, "-dzend_extension=" .. path)
  return args
end
function M.setup()
  local dap, util = require("dap"), require("config.debug.util")
  dap.adapters.php = { type = "executable", command = util.mason("bin/php-debug-adapter") }
  dap.configurations.php = {
    { name = "Launch PHP script", type = "php", request = "launch", program = "${file}", cwd = "${fileDirname}",
      port = 0, runtimeExecutable = "php", runtimeArgs = M.runtime_args,
      env = { XDEBUG_MODE = "debug", XDEBUG_CONFIG = "client_host=127.0.0.1 client_port=${port}" } },
    { name = "Listen for Xdebug", type = "php", request = "launch", port = 9003 },
    { name = "Listen for Docker Xdebug", type = "php", request = "launch", port = 9003,
      pathMappings = function() return { [vim.fn.input("Container source root: ", "/var/www/html")] = vim.fn.getcwd() } end },
  }
end
return M
