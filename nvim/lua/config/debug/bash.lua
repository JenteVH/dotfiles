local M = {}
function M.setup()
  local dap, util = require("dap"), require("config.debug.util")
  local bashdb = util.mason("packages/bash-debug-adapter/extension/bashdb_dir")
  dap.adapters.bashdb = { type = "executable", command = util.mason("bin/bash-debug-adapter") }
  dap.configurations.sh = {
    { name = "Bash: launch script", type = "bashdb", request = "launch", program = "${file}", cwd = "${fileDirname}",
      pathBash = util.executable("bash"), pathBashdb = bashdb .. "/bashdb", pathBashdbLib = bashdb,
      pathCat = util.executable("cat"), pathMkfifo = util.executable("mkfifo"), pathPkill = util.executable("pkill"),
      terminalKind = "integrated", args = {}, argsString = "", env = vim.empty_dict() },
  }
  dap.configurations.bash = dap.configurations.sh
end
return M
