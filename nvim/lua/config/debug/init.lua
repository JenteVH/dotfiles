local M = {}
function M.setup()
  for _, language in ipairs({ "native", "python", "go", "php", "javascript", "lua", "bash" }) do
    require("config.debug." .. language).setup()
  end
  require("config.debug.ui").setup()
  require("config.debug.project").setup()
  vim.api.nvim_create_user_command("DapInstall", function() require("config.debug.packages").install() end, {})
  vim.api.nvim_create_user_command("DapHealth", function() vim.cmd("checkhealth config.debug") end, {})
  local function test_keys(buf)
    local function map(key, callback, description, mode)
      vim.keymap.set(mode or "n", "<leader>" .. key, callback, { buffer = buf, desc = description })
    end
    if vim.bo[buf].filetype == "python" then
      map("dn", function() require("dap-python").test_method() end, "Debug: nearest Python test")
      map("df", function() require("dap-python").test_class() end, "Debug: Python test class")
      map("ds", function() require("dap-python").debug_selection() end, "Debug: Python selection", "v")
    elseif vim.bo[buf].filetype == "go" then
      map("dt", function() require("dap-go").debug_test() end, "Debug: nearest Go test")
      map("dT", function() require("dap-go").debug_last_test() end, "Debug: previous Go test")
    elseif vim.bo[buf].filetype == "java" then
      map("dn", function() require("jdtls").test_nearest_method() end, "Debug: nearest Java test")
      map("df", function() require("jdtls").test_class() end, "Debug: Java test class")
    end
  end
  vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("DebugTestKeys", { clear = true }),
    pattern = { "python", "go", "java" }, callback = function(event) test_keys(event.buf) end,
  })
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do if vim.api.nvim_buf_is_loaded(buf) then test_keys(buf) end end
end
return M
