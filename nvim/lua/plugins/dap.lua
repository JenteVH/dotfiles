local function breakpoint(conditional)
  if vim.bo.buftype ~= "" or vim.api.nvim_buf_get_name(0) == "" then
    vim.notify("Select a source-file buffer to set a breakpoint.", vim.log.levels.INFO)
    return
  end
  local dap = require("dap")
  if conditional then
    dap.set_breakpoint(vim.fn.input("Breakpoint condition: "))
  else
    dap.toggle_breakpoint()
  end
end

local function stop()
  if require("config.debug.python").detach_docker() then return end
  require("dap").terminate({ hierarchy = true })
end

return {
  { "mason-org/mason.nvim", lazy = false, opts = {} },
  {
    "mfussenegger/nvim-dap",
    lazy = false,
    dependencies = {
      "mason-org/mason.nvim",
      -- v1.4.0 plus upstream #216 for conditional breakpoints on Neovim 0.12.
      { "igorlfs/nvim-dap-view", commit = "f06c8715ea112bd4ae0f3514fecfac8702072e28" },
      "mfussenegger/nvim-dap-python", "leoluz/nvim-dap-go", "jbyuki/one-small-step-for-vimkind",
    },
    keys = {
      { "<F5>", function() require("dap").continue() end, desc = "Debug: Continue" },
      { "<F10>", function() require("dap").step_over() end, desc = "Debug: Step Over" },
      { "<F11>", function() require("dap").step_into() end, desc = "Debug: Step Into" },
      { "<F12>", function() require("dap").step_out() end, desc = "Debug: Step Out" },
      { "<leader>db", function() breakpoint(false) end, desc = "Debug: Toggle Breakpoint" },
      { "<leader>dB", function() breakpoint(true) end, desc = "Debug: Conditional Breakpoint" },
      { "<leader>dr", function() require("config.debug.ui").repl() end, desc = "Debug: Open REPL" },
      { "<leader>dl", function() require("dap").run_last() end, desc = "Debug: Run Last" },
      { "<leader>dq", stop, desc = "Debug: Stop" },
      { "<leader>dR", function() require("dap").restart() end, desc = "Debug: Restart" },
      { "<leader>du", function() require("config.debug.ui").toggle() end, desc = "Debug: Toggle UI" },
      { "<leader>dE", function() require("dap-view").hover() end, desc = "Debug: Eval" },
      { "<leader>de", function() require("dap-view").hover() end, desc = "Debug: Eval Selection", mode = "v" },
    },
    config = function() require("config.debug").setup() end,
  },
  { "mfussenegger/nvim-jdtls", ft = "java", dependencies = { "mfussenegger/nvim-dap" } },
}
