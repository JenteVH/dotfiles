local M = {}
M.names = {
  "debugpy", "delve", "php-debug-adapter", "js-debug-adapter",
  "bash-debug-adapter", "jdtls", "java-debug-adapter", "java-test",
}
function M.install()
  local registry = require("mason-registry")
  registry.refresh(function(ok)
    if not ok then vim.notify("Mason registry refresh failed; see :MasonLog", vim.log.levels.ERROR); return end
    for _, name in ipairs(M.names) do
      local package = registry.get_package(name)
      if not package:is_installed() and not package:is_installing() then
        package:install():once("closed", vim.schedule_wrap(function()
          vim.notify(name .. (package:is_installed() and " installed" or " installation failed; see :MasonLog"),
            package:is_installed() and vim.log.levels.INFO or vim.log.levels.ERROR)
        end))
      end
    end
  end)
  vim.notify("Installing missing debug adapters. Run :DapHealth afterward; DEBUGGING.md covers PHP/Java runtimes.")
end
return M
