local M = {}
function M.setup()
  local dap, util = require("dap"), require("config.debug.util")
  dap.adapters.lua = { type = "executable", command = util.tools("lua-debug/bin/lua-debug") }
  dap.adapters.nlua = function(callback, config)
    callback({ type = "server", host = config.host or "127.0.0.1", port = config.port or 8086 })
  end
  dap.configurations.lua = {}
  for _, runtime in ipairs({
    { "Lua: launch file", "lua", "lua55" },
    { "LuaJIT: launch file", "luajit", "luajit" },
    { "Lua 5.4: launch file", "lua5.4", "lua54" },
    { "Lua 5.1: launch file", "lua5.1", "lua51" },
  }) do
    if util.executable(runtime[2]) then
      table.insert(dap.configurations.lua, {
        name = runtime[1], type = "lua", request = "launch", cwd = "${workspaceFolder}",
        program = "${file}", luaexe = util.executable(runtime[2]), luaVersion = runtime[2] == "lua" and function()
          local result = vim.system({ util.require_executable("lua"), "-e", "io.write(_VERSION)" }, { text = true }):wait()
          local minor = (result.stdout or ""):match("Lua 5%.(%d)")
          assert(result.code == 0 and minor, "Unable to detect Lua interpreter version")
          return "lua5" .. minor
        end or runtime[3],
        console = "integratedTerminal", stopOnEntry = false,
      })
    end
  end
  table.insert(dap.configurations.lua, {
    name = "Neovim: attach to Lua", type = "nlua", request = "attach", host = "127.0.0.1",
    port = function() return util.port(8086) end,
  })
  vim.api.nvim_create_user_command("DapLuaServer", function(opts)
    require("osv").launch({ host = "127.0.0.1", port = tonumber(opts.args) or 8086 })
  end, { nargs = "?", desc = "Start Lua debugging in this Neovim; attach from another instance" })
end
return M
