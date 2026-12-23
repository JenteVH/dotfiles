local M = {}
local api = vim.api
local view = require("dap-view")
local state = require("dap-view.state")
local debug_tab
local pending_view

local function panel_open()
  return api.nvim_get_current_tabpage() == debug_tab
    and state.winnr and api.nvim_win_is_valid(state.winnr)
    and api.nvim_win_get_tabpage(state.winnr) == debug_tab
end

-- Wait until the user returns to the debug tab if the program exited elsewhere.
-- show_view focuses an already selected view, so leave that case alone.
local function show_pending_view()
  if not pending_view or not panel_open() then return end
  if state.current_section ~= pending_view then view.show_view(pending_view) end
  pending_view = nil
end

-- Keep debugger splits away from existing terminals. Resizing a Codex terminal
-- while it redraws can crash Neovim 0.12's libvterm renderer (upstream #40069).
function M.open()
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
  if not panel_open() then view.open() end
  show_pending_view()
end

function M.toggle()
  if panel_open() then
    view.close(true)
  else
    M.open()
  end
end

function M.repl()
  M.open()
  view.jump_to_view("repl")
end

function M.setup()
  local dap = require("dap")
  view.setup({
    auto_toggle = false,
    follow_tab = false,
    switchbuf = "useopen,uselast",
    winbar = {
      default_section = "scopes",
      sections = { "scopes", "watches", "breakpoints", "threads", "exceptions", "sessions", "repl", "console" },
    },
    -- Views share a buffer and replace their own mappings on each switch.
    -- Leave n/u/e/i free for the global Colemak movement keys.
    keymaps = {
      watches = { edit_expression = "gE", insert_expression = "gi" },
      scopes = { set_value = { "s", "gE" } },
      breakpoints = { toggle_breakpoint = "t", set_condition = { "s", "gE" } },
      hover = { set_value = { "s", "gE" }, quit = { "q", "<Esc>" } },
    },
    virtual_text = {
      enabled = true,
      position = "inline",
      format = function(variable) return " = " .. variable.value:gsub("%s+", " ") end,
    },
  })
  api.nvim_create_autocmd("TabEnter", {
    group = api.nvim_create_augroup("DebugOutput", { clear = true }),
    callback = show_pending_view,
  })
  dap.listeners.after.event_initialized["debug_tab"] = function(session)
    if not (session and session.parent) then pending_view = "scopes" end
    M.open()
  end
  -- Some adapters only send "terminated". dap-view retains the terminal even
  -- after the JS adapter has detached its child session from its parent.
  dap.listeners.on_session["debug_tab"] = function(previous, current)
    if current or not previous then return end
    local terminal = state.last_session_buf
    pending_view = terminal and api.nvim_buf_is_valid(terminal) and "console" or "repl"
    show_pending_view()
  end
  dap.listeners.after.event_exited["debug_tab"] = function(session, event)
    local code = event and event.exitCode
    local message = string.format('Debug session "%s" exited%s. Output remains in the debug tab.',
      session.config.name or "unnamed", code ~= nil and (" with code " .. code) or "")
    vim.notify(message, code and code ~= 0 and vim.log.levels.WARN or vim.log.levels.INFO)
  end
end
return M
