local wezterm = require 'wezterm'
local act = wezterm.action
local M = {}
local saved_dir = (os.getenv('XDG_STATE_HOME') or (wezterm.home_dir .. '/.local/state')) .. '/wezterm/sessions'
local imported_dir = wezterm.config_dir .. '/sessions'
local shells = { zsh = true, bash = true, fish = true, sh = true, dash = true }

local function notify(window, message)
  window:toast_notification('WezTerm sessions', message, nil, 5000)
end

-- Reconstruct the binary split tree from pane rectangles. A split's boundary
-- never crosses a pane, even when its two halves have further nested splits.
function M.layout(panes)
  assert(#panes > 0, 'Cannot save an empty tab')
  if #panes == 1 then return panes[1].state end
  for _, axis in ipairs {
    { position = 'left', extent = 'width', direction = 'Right' },
    { position = 'top', extent = 'height', direction = 'Bottom' },
  } do
    local lo, hi = math.huge, -math.huge
    for _, p in ipairs(panes) do
      lo = math.min(lo, p[axis.position])
      hi = math.max(hi, p[axis.position] + p[axis.extent])
    end
    for _, candidate in ipairs(panes) do
      local cut = candidate[axis.position]
      local first, second, crossed = {}, {}, false
      for _, p in ipairs(panes) do
        if p[axis.position] >= cut then
          table.insert(second, p)
        elseif p[axis.position] + p[axis.extent] <= cut then
          table.insert(first, p)
        else
          crossed = true
        end
      end
      if not crossed and #first > 0 and #second > 0 then
        return {
          direction = axis.direction,
          size = (hi - cut) / (hi - lo - 1),
          first = M.layout(first), second = M.layout(second),
        }
      end
    end
  end
  error('Cannot reconstruct this pane layout')
end

function M.capture(window, foreground)
  local state = { version = 1, tabs = {} }
  for _, info in ipairs(window:mux_window():tabs_with_info()) do
    local panes = {}
    for _, p in ipairs(info.tab:panes_with_info()) do
      local process = p.pane:get_foreground_process_info()
      local cwd = p.pane:get_current_working_dir()
      local process_cwd = process and process.cwd
      local leaf = {
        cwd = (process_cwd and process_cwd ~= '' and process_cwd) or (cwd and cwd.file_path) or wezterm.home_dir,
        active = p.is_active,
      }
      if foreground and process and process.argv and #process.argv > 0 then
        local name = (process.executable or process.argv[1]):match('([^/]+)$')
        if not shells[name] then leaf.argv = process.argv end
      end
      table.insert(panes, { left = p.left, top = p.top, width = p.width, height = p.height, state = leaf })
    end
    table.insert(state.tabs, { title = info.tab:get_title(), active = info.is_active, root = M.layout(panes) })
  end
  return state
end

local function first_leaf(node)
  while node.first do node = node.first end
  return node
end

local function spawn_options(node)
  local leaf = first_leaf(node)
  local args = { 'zsh' }
  if leaf.argv and #leaf.argv > 0 then
    -- Preserve argv literally and return to an interactive shell after exit.
    args = { 'zsh', '-ic', '"$@"; exec zsh', 'wezterm-session' }
    for _, arg in ipairs(leaf.argv) do table.insert(args, arg) end
  end
  -- Explicitly change directory as well: this WezTerm build can inherit the
  -- active pane's directory when spawning subsequent tabs or splits.
  local options = { cwd = leaf.cwd, args = {
    'sh', '-c', 'cd -- "$1" || exit; shift; exec "$@"', 'wezterm-session-cwd', leaf.cwd,
  } }
  for _, arg in ipairs(args) do table.insert(options.args, arg) end
  return options
end

local function restore_splits(node, pane)
  if not node.first then return node.active and pane or nil end
  local options = spawn_options(node.second)
  options.direction, options.size = node.direction, node.size
  local other = pane:split(options)
  local first_active = restore_splits(node.first, pane)
  local second_active = restore_splits(node.second, other)
  return first_active or second_active
end

function M.restore(state, name)
  assert(state.version == 1 and state.tabs and #state.tabs > 0, 'Invalid session file')
  local mux_window, active_tab
  for _, saved in ipairs(state.tabs) do
    local options = spawn_options(saved.root)
    local tab, pane
    if mux_window then
      tab, pane = mux_window:spawn_tab(options)
    else
      options.workspace = wezterm.mux.get_active_workspace()
      tab, pane, mux_window = wezterm.mux.spawn_window(options)
    end
    tab:set_title(saved.title or '')
    local active_pane = restore_splits(saved.root, pane)
    if active_pane then active_pane:activate() end
    if saved.active then active_tab = tab end
  end
  if active_tab then active_tab:activate() end
  mux_window:set_title(name)
  return mux_window
end

function M.save_action(foreground)
  return act.PromptInputLine {
    description = foreground and 'Save session (including foreground commands):' or 'Save session (shells and directories only):',
    action = wezterm.action_callback(function(window, pane, name)
      if not name or name == '' then return end
      if not name:match('^[%w][%w_. -]*$') then
        notify(window, 'Use letters, numbers, spaces, dots, underscores or hyphens for the name.')
        return
      end
      local ok, err = pcall(function()
        local state = M.capture(window, foreground)
        local created = wezterm.run_child_process { 'mkdir', '-p', '-m', '700', saved_dir }
        assert(created, 'Could not create session directory')
        local path = saved_dir .. '/' .. name .. '.json'
        local tmp = path .. '.tmp'
        local file = assert(io.open(tmp, 'w'))
        local written, write_err = file:write(wezterm.json_encode(state))
        local closed, close_err = file:close()
        assert(written, write_err)
        assert(closed, close_err)
        assert(os.rename(tmp, path))
      end)
      notify(window, ok and ('Saved ' .. name) or tostring(err))
    end),
  }
end

function M.open_action()
  return wezterm.action_callback(function(window, pane)
    local files = {}
    -- User saves override imported snapshots with the same name.
    for _, dir in ipairs { imported_dir, saved_dir } do
      for _, path in ipairs(wezterm.glob(dir .. '/*.json')) do
        files[path:match('([^/]+)%.json$')] = path
      end
    end
    local choices = {}
    for name, path in pairs(files) do table.insert(choices, { id = path, label = name }) end
    table.sort(choices, function(a, b) return a.label < b.label end)
    if #choices == 0 then notify(window, 'No saved sessions yet. Use Ctrl+Shift+S to save one.'); return end
    window:perform_action(act.InputSelector {
      title = 'Open session', fuzzy = true, choices = choices,
      action = wezterm.action_callback(function(win, _, path, name)
        if not path then return end
        local ok, err = pcall(function()
          local file = assert(io.open(path, 'r'))
          local text = file:read('*a')
          file:close()
          M.restore(wezterm.json_parse(text), name)
        end)
        if not ok then notify(win, tostring(err)) end
      end),
    }, pane)
  end)
end

return M
