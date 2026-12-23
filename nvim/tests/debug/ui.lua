-- Run from the config directory with the UI test command in DEBUGGING.md.
-- Use normal startup (-c), since -l skips screen initialization.
vim.o.swapfile = false
local script = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p')
local config = vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(script)))
vim.opt.rtp:prepend(config)
for _, plugin in ipairs({ 'nvim-dap', 'nvim-dap-view' }) do
  vim.opt.rtp:append(vim.fn.stdpath('data') .. '/lazy/' .. plugin)
end
local state = vim.fn.tempname()
vim.env.XDG_STATE_HOME = state
vim.fn.mkdir(vim.fn.stdpath('state'), 'p')
vim.g.mapleader = ' '
local layout = require('config.keyboard_layout')
layout.setup()
local ui = vim.env.DEBUG_UI_FILE and dofile(vim.env.DEBUG_UI_FILE) or require('config.debug.ui')
local dap, api = require('dap'), vim.api
ui.setup()
vim.o.lines, vim.o.columns, vim.o.showtabline = 80, 200, 2
local original_tab, source = api.nvim_get_current_tabpage(), api.nvim_get_current_buf()
api.nvim_buf_set_name(source, state .. '/fixture.lua')
api.nvim_buf_set_lines(source, 0, -1, false, { 'local value = 41', 'value = value + 1' })
require('dap.breakpoints').set({ condition = 'value == 41' }, source, 2)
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
dap.listeners.after.event_initialized.debug_tab()
settle()
local debug_tab = api.nvim_get_current_tabpage()
assert(debug_tab ~= original_tab, 'debugger needs its own tab')
assert(api.nvim_get_current_buf() == source, 'debug tab should show source')
local view = require('dap-view')
local view_state = require('dap-view.state')
assert(require('dap-view.setup').config.virtual_text.enabled, 'inline values disabled')
assert(view_state.current_section == 'scopes')
assert(#api.nvim_tabpage_list_wins(debug_tab) == 2, 'expected source and one debugger panel')
-- The plugin swaps mappings in one buffer on every section change.
local source_win = api.nvim_get_current_win()
layout.set('colemak')
for _, section in ipairs({ 'watches', 'breakpoints', 'threads', 'exceptions', 'sessions', 'scopes', 'watches' }) do
  view.jump_to_view(section)
  assert(view_state.current_section == section and vim.bo.filetype == 'dap-view')
  for key, movement in pairs({ n = 'h', u = 'k', e = 'j', i = 'l' }) do
    assert(vim.fn.maparg(key, 'n') == movement, section .. ' shadows Colemak ' .. key)
  end
  if section == 'watches' then
    assert(vim.fn.maparg('gE', 'n', false, true).desc == 'edit expression')
    assert(vim.fn.maparg('gi', 'n', false, true).desc == 'insert expression')
  elseif section == 'breakpoints' then
    assert(vim.fn.maparg('t', 'n', false, true).desc == 'disable breakpoint')
    local marks = api.nvim_buf_get_extmarks(0, api.nvim_get_namespaces()['dap-view'], 0, -1, { details = true })
    assert(vim.inspect(marks):find('Condition: value == 41', 1, true), 'breakpoint condition missing')
  end
end
layout.set('qwerty')
assert(vim.fn.maparg('e', 'n') ~= 'j', 'Colemak navigation persisted after switching back')
api.nvim_set_current_win(source_win)
ui.toggle()
settle()
assert(#api.nvim_tabpage_list_wins(debug_tab) == 1, 'panel failed to close')
ui.toggle()
settle()
api.nvim_set_current_tabpage(original_tab)
ui.open()
assert(api.nvim_get_current_tabpage() == debug_tab, 'debug tab must be reused')
assert(#api.nvim_list_tabpages() == 2)
settle()
ui.repl()
settle()
assert(vim.bo.filetype == 'dap-repl' and #api.nvim_tabpage_list_wins(debug_tab) == 2)
local debug_wins = api.nvim_tabpage_list_wins(debug_tab)
local repl = require('dap').repl
repl.append('fixture failure details must remain visible')
local notices, notify = {}, vim.notify
vim.notify = function(message, level) notices[#notices + 1] = { message = message, level = level } end
for _, code in ipairs({ 0, 2 }) do
  local session = { config = { name = 'Test program' } }
  api.nvim_set_current_win(source_win)
  dap.listeners.after.event_initialized.debug_tab(session)
  assert(view_state.current_section == 'scopes', 'new launch still showing previous output')
  api.nvim_set_current_tabpage(original_tab)
  dap.listeners.after.event_exited.debug_tab(session, { exitCode = code })
  dap.listeners.on_session.debug_tab(session, nil)
  settle()
  assert(api.nvim_get_current_tabpage() == original_tab, 'finishing must not steal focus')
  for _, win in ipairs(debug_wins) do
    assert(api.nvim_win_is_valid(win), 'session exit hid the debugger output')
  end
  api.nvim_set_current_tabpage(debug_tab)
  assert(api.nvim_get_current_win() == source_win, 'output stole source focus')
  assert(view_state.current_section == 'repl', 'returning to debug tab should reveal output')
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
-- Node can close its last child without sending an exit code. The adapter's
-- terminal should still be available even when the panel was hidden.
local console = api.nvim_create_buf(false, true)
local console_channel = api.nvim_open_term(console, {})
vim.bo[console].filetype = 'dap-view-term'
api.nvim_chan_send(console_channel, 'program output\r\n')
view_state.last_session_buf = console
ui.toggle()
dap.listeners.on_session.debug_tab({}, nil)
assert(#api.nvim_tabpage_list_wins(debug_tab) == 1, 'completion reopened a hidden panel')
ui.toggle()
settle()
assert(view_state.current_section == 'console')
assert(api.nvim_win_get_buf(view_state.winnr) == console)
assert(api.nvim_buf_get_lines(console, 0, 1, false)[1]:find('program output', 1, true))
-- Recreate a manually closed debug tab without copying a terminal into it.
api.nvim_set_current_tabpage(debug_tab)
vim.cmd('tabclose')
api.nvim_set_current_win(terminal_win)
ui.open()
assert(api.nvim_get_current_buf() ~= terminal, 'terminal must not be copied into debug tab')
settle()
api.nvim_create_autocmd('VimLeave', { once = true, callback = function() vim.fn.delete(state, 'rf') end })
print('PASS debugger UI: terminal layout, tab reuse, Colemak, breakpoint conditions, views, output, exit status and tab recovery')
