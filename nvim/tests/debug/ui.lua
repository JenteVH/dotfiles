-- Run from the config directory with the UI test command in DEBUGGING.md.
-- Use normal startup (-c), since -l skips screen initialization.
vim.o.swapfile = false
local script = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p')
local config = vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(script)))
vim.opt.rtp:prepend(config)
for _, plugin in ipairs({ 'nvim-dap', 'nvim-nio', 'nvim-dap-ui', 'nvim-dap-virtual-text' }) do
  vim.opt.rtp:append(vim.fn.stdpath('data') .. '/lazy/' .. plugin)
end
local state = vim.fn.tempname()
vim.env.XDG_STATE_HOME = state
vim.fn.mkdir(vim.fn.stdpath('state'), 'p')
local ui = vim.env.DEBUG_UI_FILE and dofile(vim.env.DEBUG_UI_FILE) or require('config.debug.ui')
local dap, api = require('dap'), vim.api
ui.setup()
vim.o.lines, vim.o.columns, vim.o.showtabline = 80, 200, 2
local original_tab, source = api.nvim_get_current_tabpage(), api.nvim_get_current_buf()
api.nvim_buf_set_lines(source, 0, -1, false, { 'unsaved source edits' })
vim.cmd('botright vnew')
local terminal, terminal_win = api.nvim_get_current_buf(), api.nvim_get_current_win()
local channel = api.nvim_open_term(terminal, {})
api.nvim_chan_send(channel, '\27[2J\27[HTerminal output\r\n')
vim.cmd('wincmd p')
vim.cmd.redraw()
vim.wait(50)
local originals = {}
for _, win in ipairs(api.nvim_tabpage_list_wins(original_tab)) do
  originals[win] = { width = api.nvim_win_get_width(win), height = api.nvim_win_get_height(win), buf = api.nvim_win_get_buf(win) }
end
local function unchanged()
  for win, before in pairs(originals) do
    assert(api.nvim_win_is_valid(win), 'original window was closed')
    assert(api.nvim_win_get_width(win) == before.width, 'existing terminal layout width changed')
    assert(api.nvim_win_get_height(win) == before.height, 'existing terminal layout height changed')
    assert(api.nvim_win_get_buf(win) == before.buf, 'original window buffer was replaced')
  end
  assert(vim.bo[source].modified, 'source edits were lost')
end
local function settle()
  vim.cmd.redraw()
  vim.wait(50)
  api.nvim_chan_send(channel, '\27[Hstill alive\r\n')
  unchanged()
end
-- This assertion fails with the old listener: dapui.open() resizes the terminal.
dap.listeners.after.event_initialized.dapui_config()
settle()
local debug_tab = api.nvim_get_current_tabpage()
assert(debug_tab ~= original_tab, 'debugger needs its own tab')
assert(api.nvim_get_current_buf() == source, 'debug tab should show source')
ui.toggle()
settle()
ui.toggle()
settle()
api.nvim_set_current_tabpage(original_tab)
ui.open()
assert(api.nvim_get_current_tabpage() == debug_tab, 'debug tab must be reused')
assert(#api.nvim_list_tabpages() == 2)
settle()
ui.repl()
settle()
local debug_wins = api.nvim_tabpage_list_wins(debug_tab)
local repl = require('dap').repl
repl.append('fixture failure details must remain visible')
local notices, notify = {}, vim.notify
vim.notify = function(message, level) notices[#notices + 1] = { message = message, level = level } end
api.nvim_set_current_tabpage(original_tab)
for _, code in ipairs({ 0, 2 }) do
  dap.listeners.after.event_exited.dapui_config({ config = { name = 'Test program' } }, { exitCode = code })
  local ended = dap.listeners.after.event_terminated.dapui_config
  if ended then ended() end
  settle()
  assert(api.nvim_get_current_tabpage() == original_tab, 'finishing must not steal focus')
  for _, win in ipairs(debug_wins) do
    assert(api.nvim_win_is_valid(win), 'session exit hid the debugger output')
  end
end
assert(#notices == 2)
assert(notices[1].message:find('with code 0', 1, true) and notices[1].level == vim.log.levels.INFO)
assert(notices[2].message:find('with code 2', 1, true) and notices[2].level == vim.log.levels.WARN)
local repl_buf
for _, win in ipairs(debug_wins) do
  local buf = api.nvim_win_get_buf(win)
  if vim.bo[buf].filetype == 'dap-repl' then repl_buf = buf end
end
local contents = table.concat(api.nvim_buf_get_lines(assert(repl_buf), 0, -1, false), '\n')
assert(contents:find('fixture failure details must remain visible', 1, true))
vim.notify = notify
-- Recreate a manually closed debug tab without copying a terminal into it.
api.nvim_set_current_tabpage(debug_tab)
vim.cmd('tabclose')
api.nvim_set_current_win(terminal_win)
ui.open()
assert(api.nvim_get_current_buf() ~= terminal, 'terminal must not be copied into debug tab')
settle()
vim.fn.delete(state, 'rf')
print('PASS debugger UI: terminal dimensions, source edits, tab reuse, toggles, REPL output after exits, exit status, and closed-tab recovery')
