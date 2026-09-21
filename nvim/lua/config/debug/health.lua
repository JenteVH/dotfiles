local M = {}
function M.check()
  local health, util = vim.health, require("config.debug.util")
  health.start("Debugger adapters")
  for _, name in ipairs(require("config.debug.packages").names) do
    if vim.fn.filereadable(util.mason("packages/" .. name .. "/mason-receipt.json")) == 1 then
      health.ok(name .. " installed")
    else health.error(name .. " missing", { "Run :DapInstall" }) end
  end
  for _, exe in ipairs({ "lldb-dap", "node", "python3", "go", "cargo", "rustc", "php", "lua", "bash" }) do
    if util.executable(exe) then health.ok(exe .. ": " .. util.executable(exe))
    else health.warn(exe .. " missing; install it before debugging this language") end
  end
  if vim.fn.executable(util.tools("lua-debug/bin/lua-debug")) == 1 then health.ok("Lua 5.1–5.5 / LuaJIT debugger installed")
  else health.error("Lua debugger missing", { "Run scripts/install-debug-runtimes.py" }) end
  health.start("PHP / Java runtime dependencies")
  local ok, args = pcall(require("config.debug.php").runtime_args)
  if ok then
    local cmd = { "php" }
    vim.list_extend(cmd, args)
    vim.list_extend(cmd, { "-r", "echo extension_loaded('xdebug') ? 'yes' : 'no';" })
    local result = vim.system(cmd, { text = true }):wait()
    if result.code == 0 and result.stdout == "yes" then health.ok("Xdebug loads in debugger PHP")
    else health.error("Xdebug failed to load", { result.stderr or "", "Run scripts/install-debug-runtimes.py" }) end
  else health.error(tostring(args), { "Run scripts/install-debug-runtimes.py" }) end
  if vim.fn.executable(util.tools("jdk-21/bin/java")) == 1 then health.ok("Private Java 21 available for jdtls")
  else health.error("Java 21 missing", { "Run scripts/install-debug-runtimes.py" }) end
end
return M
