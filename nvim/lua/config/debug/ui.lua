local M = {}
local debug_tab

-- Keep debugger splits away from existing terminals. Resizing a Codex terminal
-- while it redraws can crash Neovim 0.12's libvterm renderer (upstream #40069).
function M.open()
  local api = vim.api
  local source = api.nvim_get_current_buf()
  local cwd = vim.fn.getcwd()
  if not debug_tab or not api.nvim_tabpage_is_valid(debug_tab) then
    vim.cmd("tabnew")
    debug_tab = api.nvim_get_current_tabpage()
    vim.cmd.tcd(cwd)
    if vim.bo[source].buftype == "" then api.nvim_set_current_buf(source) end
  else
    api.nvim_set_current_tabpage(debug_tab)
  end
  require("dapui").open()
end

function M.toggle()
  local ui = require("dapui")
  if debug_tab and vim.api.nvim_tabpage_is_valid(debug_tab)
    and vim.api.nvim_get_current_tabpage() == debug_tab then
    ui.toggle()
  else
    M.open()
  end
end

function M.repl()
  M.open()
  require("dap").repl.open()
end

function M.setup()
  local dap, ui = require("dap"), require("dapui")
  ui.setup({
    icons = { expanded = "▾", collapsed = "▸" },
    mappings = { expand = { "<CR>", "<2-LeftMouse>" }, open = "o", remove = "d", edit = "e", repl = "r", toggle = "t" },
    layouts = {
      { elements = { { id = "scopes", size = 0.25 }, { id = "breakpoints", size = 0.25 }, { id = "stacks", size = 0.25 }, { id = "watches", size = 0.25 } }, size = 40, position = "left" },
      { elements = { { id = "repl", size = 0.5 }, { id = "console", size = 0.5 } }, size = 10, position = "bottom" },
    },
  })
  dap.listeners.after.event_initialized["dapui_config"] = M.open
  -- Preserve output after normal exits, failed programs, and terminated sessions.
  -- Closing these panels hid the exit reason and looked like a debugger crash.
  dap.listeners.after.event_terminated["dapui_config"] = nil
  dap.listeners.after.event_exited["dapui_config"] = function(session, event)
    local code = event and event.exitCode
    local message = string.format('Debug session "%s" exited%s. Output remains in the debug tab.',
      session.config.name or "unnamed", code ~= nil and (" with code " .. code) or "")
    vim.notify(message, code and code ~= 0 and vim.log.levels.WARN or vim.log.levels.INFO)
  end
  require("nvim-dap-virtual-text").setup()
end
return M
