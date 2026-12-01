-- Run from the Neovim config directory:
-- nvim --headless -u NONE -i NONE -l tests/debug/breakpoints.lua
vim.o.swapfile = false
local script = vim.fn.fnamemodify(debug.getinfo(1, 'S').source:sub(2), ':p')
local config = vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(script)))
vim.opt.rtp:append(vim.fn.stdpath('data') .. '/lazy/nvim-dap')
local keys = {}
for _, key in ipairs(dofile(config .. '/lua/plugins/dap.lua')[2].keys) do keys[key[1]] = key[2] end
local toggle, conditional = keys['<leader>db'], keys['<leader>dB']
local api, breakpoints = vim.api, require('dap.breakpoints')
local prompts, notices = 0, 0
vim.notify = function() notices = notices + 1 end
vim.fn.input = function() prompts = prompts + 1; return 'value == 41' end
local source = api.nvim_create_buf(true, false)
api.nvim_buf_set_name(source, vim.fn.tempname() .. '.lua')
api.nvim_set_current_buf(source)
api.nvim_buf_set_lines(source, 0, -1, false, { 'local value = 41' })
toggle()
assert(#breakpoints.get(source)[source] == 1)
toggle()
assert(#(breakpoints.get(source)[source] or {}) == 0)
conditional()
assert(prompts == 1 and breakpoints.get(source)[source][1].condition == 'value == 41')
local source_breakpoint = vim.deepcopy(breakpoints.get(source))
for _, special in ipairs({
  { 'nofile', 'dapui_breakpoints' }, { 'nofile', 'dapui_scopes' },
  { 'nofile', 'dapui_stacks' }, { 'prompt', 'dapui_watches' },
  { 'prompt', 'dap-repl' }, { 'terminal', 'dapui_console' }, { '', '' },
}) do
  local buf = api.nvim_create_buf(false, true)
  if special[1] == 'terminal' then
    api.nvim_open_term(buf, {})
  else
    vim.bo[buf].buftype = special[1]
  end
  vim.bo[buf].filetype = special[2]
  if special[1] ~= '' then api.nvim_buf_set_name(buf, 'debug-test-' .. special[2]) end
  api.nvim_set_current_buf(buf)
  local previous_notices = notices
  toggle()
  conditional()
  assert(#(breakpoints.get(buf)[buf] or {}) == 0, 'breakpoint added to ' .. special[2])
  assert(prompts == 1, 'condition prompt shown in special buffer')
  assert(notices == previous_notices + 2)
end
assert(vim.deep_equal(source_breakpoint, breakpoints.get(source)), 'source breakpoint changed')
print('PASS breakpoint shortcuts: source toggle/condition work; UI, terminal, and unnamed buffers rejected before prompting')
