# WezTerm

Link this directory to `~/.config/wezterm`. The CachyOS installation already
has WezTerm. AudioLink Mono and JetBrains Mono Thin must also be installed.

The colors match Tokyo Night's night variant in Neovim, using WezTerm's built-in
`tokyonight_night` scheme for the terminal and Powerline tabs.
The configuration retains AudioLink Mono at 12.5 pt, ligatures, an opaque
background, 4 pt padding, no title bar, silent bell, and explicit
Alt+H/J/K/L escape sequences. It retains the older WezTerm configuration's
120 FPS rendering, 10,000-line scrollback, search, splits, and quick selection.
The native window title bar is disabled. Powerline tabs remain visible when
there is more than one tab; Ctrl+Shift+Left/Right switches tabs.

## Sessions

| Shortcut | Action |
| --- | --- |
| Ctrl+Shift+R | Rename the tab |
| Ctrl+Shift+S | Save this window's tabs, splits, directories and foreground commands |
| Ctrl+Alt+O | Pick a saved session |
| F7, then S | Save tabs, splits and directories, opening shells on restore |
| F7, then F | Save including foreground commands |
| F7, then O | Pick a saved session |

The imported `autralis`, `engine`, and `entropy` snapshots are in `sessions/`.
New saves go to `${XDG_STATE_HOME:-~/.local/state}/wezterm/sessions/`, outside
the dotfiles checkout. Saving a name again replaces its user snapshot;
user snapshots take precedence over imports.

Opening a session creates a new window. Existing windows remain open. Restoring
launches saved commands again and returns to Zsh when they finish; it does not
recover a running process, scrollback, unsaved editor buffers, shell history,
environment changes, or remote SSH process state. The imported Autralis session
includes its original Teleport tunnel command, run only when you open it.

## Translation limits

WezTerm's [font fallback](https://wezterm.org/config/lua/wezterm/font_with_fallback.html)
handles missing glyphs with JetBrains Mono Thin. It cannot force Kitty's
`U+00C0–U+024F` symbol mapping for characters AudioLink already supplies.
Underlines sit 3 px below the baseline instead of Kitty's relative 2 px adjustment.
Kitty's URL underline color, three marking colors, and automatic layout cycling
have no direct equivalents in this config.
Normal terminal applications can still choose their own cursor and text styles.

Hyprland, both Niri keyboard profiles, Mango, and the Waybar launchers use
WezTerm. On this laptop, Noctalia, KDE's terminal preference, GNOME's terminal
preference, `xdg-terminals.list`, and `TERMINAL` are also configured. New desktop
sessions inherit `TERMINAL` from `~/.config/environment.d/terminal.conf`.
