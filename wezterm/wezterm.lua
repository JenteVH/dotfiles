local wezterm = require 'wezterm'
local config = wezterm.config_builder()
local act = wezterm.action
local sessions = dofile(wezterm.config_dir .. '/sessions.lua')

-- Ported from kitty.conf (the last font_size setting there is 12.5).
-- WezTerm has no symbol_map equivalent; use JetBrains Mono Thin for missing glyphs.
config.font = wezterm.font_with_fallback {
  'AudioLink Mono',
  { family = 'JetBrains Mono', weight = 'Thin' },
}
config.font_size = 12.5
-- Keep underlines clear of AudioLink Mono's glyphs, including Neovim word matches.
config.underline_position = '-3px'
config.harfbuzz_features = { 'calt=1', 'clig=1', 'liga=1' }
config.default_prog = { 'zsh' }
config.send_composed_key_when_left_alt_is_pressed = false
config.send_composed_key_when_right_alt_is_pressed = false
config.enable_kitty_keyboard = true

-- Match Neovim's Ashen palette, including OLED black and saturated reds.
config.colors = {
  foreground = '#b4b4b4', background = '#000000',
  selection_fg = '#e5e5e5', selection_bg = '#323232',
  cursor_bg = '#ff4b4b', cursor_fg = '#000000', cursor_border = '#ff4b4b',
  scrollbar_thumb = '#737373', split = '#535353', visual_bell = '#e53935',
  ansi = { '#000000', '#e53935', '#d87c4a', '#e49a44', '#4a8b8b', '#a7a7a7', '#b4b4b4', '#d5d5d5' },
  brights = { '#949494', '#e53935', '#d87c4a', '#e49a44', '#4a8b8b', '#a7a7a7', '#b4b4b4', '#d5d5d5' },
  tab_bar = {
    background = '#000000',
    active_tab = { fg_color = '#000000', bg_color = '#e53935', intensity = 'Bold', italic = true },
    inactive_tab = { fg_color = '#b4b4b4', bg_color = '#191919' },
    inactive_tab_hover = { fg_color = '#e5e5e5', bg_color = '#323232' },
    new_tab = { fg_color = '#b4b4b4', bg_color = '#000000' },
    new_tab_hover = { fg_color = '#000000', bg_color = '#e53935' },
  },
}
config.window_background_opacity = 1.0

config.front_end = "WebGpu"
config.max_fps = 120
config.animation_fps = 60
config.scrollback_lines = 10000

config.initial_cols = 120
config.initial_rows = 35
config.window_padding = {
  left = '4pt',
  right = '4pt',
  top = '4pt',
  bottom = '4pt',
}
config.window_decorations = "NONE"

config.enable_tab_bar = true
config.hide_tab_bar_if_only_one_tab = true
config.tab_bar_at_bottom = false
config.use_fancy_tab_bar = false
config.show_new_tab_button_in_tab_bar = false

wezterm.on('format-tab-title', function(tab, tabs, panes, cfg, hover, max_width)
  local colors = cfg.colors.tab_bar
  local style = tab.is_active and colors.active_tab
    or (hover and colors.inactive_tab_hover or colors.inactive_tab)
  local title = tab.tab_title ~= '' and tab.tab_title or tab.active_pane.title
  title = wezterm.truncate_right(tostring(tab.tab_index + 1) .. ': ' .. title, math.max(1, max_width - 3))
  return {
    { Background = { Color = style.bg_color } },
    { Foreground = { Color = style.fg_color } },
    { Text = ' ' .. title .. ' ' },
    { Background = { Color = colors.background } },
    { Foreground = { Color = style.bg_color } },
    { Text = wezterm.nerdfonts.pl_right_hard_divider },
  }
end)

config.default_cursor_style = 'BlinkingBlock'

config.enable_scroll_bar = false
config.audible_bell = "Disabled"
config.hyperlink_rules = wezterm.default_hyperlink_rules()

config.keys = {
  { key = 'h', mods = 'ALT', action = act.SendString '\x1bh' },
  { key = 'j', mods = 'ALT', action = act.SendString '\x1bj' },
  { key = 'k', mods = 'ALT', action = act.SendString '\x1bk' },
  { key = 'l', mods = 'ALT', action = act.SendString '\x1bl' },
  { key = 's', mods = 'CTRL|SHIFT', action = sessions.save_action(true) },
  -- { key = 'o', mods = 'CTRL|ALT', action = sessions.open_action() },
  { key = 'F7', mods = 'NONE', action = act.ActivateKeyTable { name = 'sessions', one_shot = true, timeout_milliseconds = 5000 } },
  { key = 'c', mods = 'CTRL|SHIFT', action = act.CopyTo 'Clipboard' },
  { key = 'v', mods = 'CTRL|SHIFT', action = act.PasteFrom 'Clipboard' },

  { key = 't', mods = 'CTRL|SHIFT', action = act.SpawnTab 'CurrentPaneDomain' },
  { key = 'w', mods = 'CTRL|SHIFT', action = act.CloseCurrentPane { confirm = true } },

  { key = 'Enter', mods = 'CTRL|SHIFT', action = act.SplitVertical { domain = 'CurrentPaneDomain' } },
  { key = '-', mods = 'CTRL|SHIFT', action = act.SplitHorizontal { domain = 'CurrentPaneDomain' } },

  { key = '[', mods = 'CTRL|SHIFT', action = act.ActivatePaneDirection 'Prev' },
  { key = ']', mods = 'CTRL|SHIFT', action = act.ActivatePaneDirection 'Next' },

  { key = 'LeftArrow', mods = 'CTRL|SHIFT', action = act.ActivateTabRelative(-1) },
  { key = 'RightArrow', mods = 'CTRL|SHIFT', action = act.ActivateTabRelative(1) },
  { key = ',', mods = 'CTRL|SHIFT', action = act.MoveTabRelative(-1) },
  { key = '.', mods = 'CTRL|SHIFT', action = act.MoveTabRelative(1) },

  { key = 'f', mods = 'CTRL|SHIFT', action = act.Search { CaseSensitiveString = '' } },
  {
    key = 'r',
    mods = 'CTRL|SHIFT',
    action = act.PromptInputLine {
      description = 'Enter new name for tab',
      action = wezterm.action_callback(function(window, pane, line)
        if line then
          window:active_tab():set_title(line)
        end
      end),
    },
  },
  { key = 'k', mods = 'CTRL|SHIFT', action = act.ClearScrollback 'ScrollbackAndViewport' },

  { key = '+', mods = 'CTRL|SHIFT', action = act.IncreaseFontSize },
  { key = '_', mods = 'CTRL|SHIFT', action = act.DecreaseFontSize },
  { key = ')', mods = 'CTRL|SHIFT', action = act.ResetFontSize },

  { key = 'LeftArrow', mods = 'CTRL', action = act.SendKey { key = 'b', mods = 'ALT' } },
  { key = 'RightArrow', mods = 'CTRL', action = act.SendKey { key = 'f', mods = 'ALT' } },
  { key = 'Backspace', mods = 'CTRL', action = act.SendKey { key = 'w', mods = 'CTRL' } },
  { key = 'Home', mods = 'CTRL', action = act.SendKey { key = 'a', mods = 'CTRL' } },
  { key = 'End', mods = 'CTRL', action = act.SendKey { key = 'e', mods = 'CTRL' } },

  {
    key = 'e',
    mods = 'CTRL|SHIFT',
    action = act.QuickSelectArgs {
      label = 'open url',
      patterns = { 'https?://[^\\s]+' },
      action = wezterm.action_callback(function(window, pane)
        local url = window:get_selection_text_for_pane(pane)
        wezterm.open_with(url)
      end),
    },
  },
  {
    key = 'p',
    mods = 'CTRL|SHIFT',
    action = act.QuickSelectArgs {
      label = 'copy path',
      patterns = { '[~/]?[\\w.-]+(?:/[\\w.-]+)+' },
      action = wezterm.action_callback(function(window, pane)
        local path = window:get_selection_text_for_pane(pane)
        window:copy_to_clipboard(path, 'Clipboard')
      end),
    },
  },
  {
    key = 'o',
    mods = 'CTRL|SHIFT',
    action = act.QuickSelectArgs {
      label = 'copy file:line',
      patterns = { '[\\w./+-]+:\\d+' },
      action = wezterm.action_callback(function(window, pane)
        local ref = window:get_selection_text_for_pane(pane)
        window:copy_to_clipboard(ref, 'Clipboard')
      end),
    },
  },
  { key = 'Space', mods = 'CTRL|SHIFT', action = act.QuickSelect },

  { key = 'h', mods = 'CTRL|SHIFT', action = act.EmitEvent 'scrollback-to-vim' },
  { key = 'g', mods = 'CTRL|SHIFT', action = act.EmitEvent 'scrollback-to-less' },
}

config.key_tables = {
  sessions = {
    { key = 's', action = sessions.save_action(false) },
    { key = 'f', action = sessions.save_action(true) },
    { key = 'o', action = sessions.open_action() },
    { key = 'Escape', action = act.PopKeyTable },
  },
}

wezterm.on('scrollback-to-vim', function(window, pane)
  local text = pane:get_lines_as_text(pane:get_dimensions().scrollback_rows)
  local name = os.tmpname()
  local f = io.open(name, 'w+')
  f:write(text)
  f:flush()
  f:close()
  window:perform_action(
    act.SpawnCommandInNewTab {
      args = { 'vim', '-R', '+normal G', name },
    },
    pane
  )
  wezterm.sleep_ms(1000)
  os.remove(name)
end)

wezterm.on('scrollback-to-less', function(window, pane)
  local text = pane:get_lines_as_text(pane:get_dimensions().scrollback_rows)
  local name = os.tmpname()
  local f = io.open(name, 'w+')
  f:write(text)
  f:flush()
  f:close()
  window:perform_action(
    act.SpawnCommandInNewTab {
      args = { 'less', '+G', name },
    },
    pane
  )
  wezterm.sleep_ms(1000)
  os.remove(name)
end)

config.mouse_bindings = {
  {
    event = { Up = { streak = 1, button = 'Left' } },
    mods = 'NONE',
    action = act.CompleteSelection 'PrimarySelection',
  },
  {
    event = { Up = { streak = 2, button = 'Left' } },
    mods = 'NONE',
    action = act.CompleteSelection 'PrimarySelection',
  },
  {
    event = { Up = { streak = 3, button = 'Left' } },
    mods = 'NONE',
    action = act.CompleteSelection 'PrimarySelection',
  },

  {
    event = { Down = { streak = 1, button = 'Middle' } },
    mods = 'NONE',
    action = act.PasteFrom 'PrimarySelection',
  },

  {
    event = { Up = { streak = 1, button = 'Left' } },
    mods = 'CTRL',
    action = act.OpenLinkAtMouseCursor,
  },
}

return config
