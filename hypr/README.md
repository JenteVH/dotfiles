The QWERTY and Colemak shortcut profiles match the Niri profiles. Press
**Super+Ctrl+Space** to switch profiles. The selection is stored in the
`keymap.conf` symlink and persists across sessions.

| Action | QWERTY | Colemak |
| --- | --- | --- |
| Left / down / up / right | H / J / K / L | N / E / U / I |
| Next / previous workspace | U / I | Y / L |
| Main monitor | E | G |

These assignments also apply to the existing Ctrl, Shift, and Alt variants.
Arrow keys and other shortcuts work in both profiles. Keyboard input remains
configured as `kb_layout = pl`, matching both Niri input profiles.

These window and workspace shortcuts work in both profiles:

| Shortcut | Action |
| --- | --- |
| Super+Shift+direction | Move floating windows by 40 logical pixels; move tiled windows within their layout. Hold to repeat. Works with the profile's direction keys and arrows. |
| Super+1–9 | Switch to the Nth regular workspace on the focused monitor. |
| Super+Shift+1–9 | Move the focused window to that workspace and follow it. |
| Super+Ctrl+1–9 | Switch every monitor to its Nth workspace, then restore the original monitor focus. |
| Super+Space | Focus the most recently used window in the other floating/tiling layer on the current workspace. |
| Super+Shift+Space | Toggle whether the focused window floats. |
| Super+Tab | Switch to the next window in the focused group. |
| Super+Shift+Tab | Switch to the previous window in the focused group. |
| Super+T | Toggle windows on the focused monitor between 95% opacity and fully opaque, including inactive and fullscreen windows. |
| Super+B | Show or hide the Noctalia top bar on all monitors. |
| Super+R | Start recording dictation; press again to transcribe and paste into the same terminal. |
| Super+Shift+R | Cancel recording or transcription. |

Transparency is enabled by default. Each monitor toggles independently, using a
named opacity rule that also applies to new windows and follows window moves
between monitors. The other monitors keep their current opacity. An entirely
empty monitor is a no-op until it has a window. The toggle changes the running
session; reloading the config or starting a new session restores 95% opacity.

Numbered workspaces use their position on each monitor, including workspaces
migrated from disconnected monitors; scratchpads do not count. The all-monitor
shortcut clamps to the last available workspace on monitors with fewer entries.
Super+Space does nothing if the other layer has no available window. It uses
Hyprland's focus history, so ordinary mouse and keyboard focus changes are remembered.

Workspace creation requires `split-monitor-workspaces` to be loaded. The root-owned
hyprpm cache remained on Hyprland 0.55.4 after the upgrade to 0.56.2, so the config
uses `workspace-plugin.sh` to load a user-installed build matched by `abiHash`.
`keep_focused = 1` preserves workspace selection during config reloads.

To rebuild after a Hyprland upgrade, select the matching compositor commit from
the upstream [hyprpm pins](https://github.com/zjeffer/split-monitor-workspaces/blob/main/hyprpm.toml),
then build against the installed system headers. For 0.56.2:

```sh
build_dir=$(mktemp -d)
git clone https://github.com/zjeffer/split-monitor-workspaces "$build_dir/src"
git -C "$build_dir/src" checkout b28df0d0df6bc8b07389552c38f645bbba13008b
meson setup "$build_dir/build" "$build_dir/src"
meson compile -C "$build_dir/build"
abi=$(hyprctl -j version | jq -er '.abiHash')
install -Dm755 "$build_dir/build/libsplit-monitor-workspaces.so" \
  "${XDG_DATA_HOME:-$HOME/.local/share}/hyprland/plugins/$abi/split-monitor-workspaces.so"
~/.config/hypr/workspace-plugin.sh
```

Use headers matching the running compositor, and rebuild rather than copying an
older binary into a new ABI directory. Loading the plugin recreates its monitor
workspace blocks, so do this at session startup when possible.

`hypr-toggle-keymap` toggles the selection; `hypr-toggle-keymap qwerty` and
`hypr-toggle-keymap colemak` choose a profile directly. Use
`hypr-toggle-keymap status` to print the selection. Inside a Hyprland session,
the helper reloads the config and shows a notification. Outside Hyprland, it
saves the selection for the next session.

For a new machine, link `hypr` to `~/.config/hypr`, then install the helper
from the repository root:

```sh
mkdir -p ~/.local/bin
ln -s "$PWD/bin/hypr-toggle-keymap" ~/.local/bin/hypr-toggle-keymap
```

Floating-window recovery runs as `hypr-float-recovery.service`. It watches monitor
and workspace relocation events and checks display power/geometry every two
seconds. After three seconds without display changes, it brings inaccessible
floating windows back onto their workspace's monitor, using their last accessible
relative position when available. Two follow-up passes cover delayed toolkit
updates. It leaves accessible windows, tiled windows, pinned windows, fullscreen
windows, and special workspaces alone, and never switches focus or workspaces.
This works around Hyprland leaving stale floating coordinates after DisplayPort
power cycles; the existing lid-resume service only handles actual system suspend.

Install the user service once; the Hyprland startup entry starts it each session:

```sh
ln -s ~/.config/hypr/float-recovery.service ~/.config/systemd/user/hypr-float-recovery.service
systemctl --user daemon-reload
systemctl --user import-environment HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR
systemctl --user restart hypr-float-recovery.service
```

For manual recovery, run `python3 ~/.config/hypr/float-recovery.py`; add `--dry-run`
to preview moves. Manual recovery centers inaccessible windows because the last
good positions are held in the watcher's memory. Inspect its log with
`journalctl --user -u hypr-float-recovery.service`.

Lid and resume handling is `display-guard.py`. The lid binds and the startup entry
run it directly. While docked, closing the lid saves the panel brightness and sets
it to zero, keeping eDP-1 logically enabled. Opening the lid restores the saved
level without changing any monitor rules. The laptop's workspaces and pointer area
remain in the layout while closed. Undocked lid-close still uses logind's normal
suspend behavior. The saved brightness lives at `~/.local/state/hypr-lid-panel.json`
so it can also be restored after a reboot while the lid was closed. Repeated events
are serialized and cannot overwrite the original level with zero. An unknown lid
switch never blanks the panel.

This works around the observed Aquamarine 0.15.0 CRTC reassignment failure when
HDMI reconnects while eDP is disabled. DPMS-off can release the same controller;
brightness-only blanking avoids that path. Keep eDP enabled in the display GUI.
This is a local workaround, not a patch to the graphics backend.

Every run also checks each enabled output against both Hyprland and the DRM driver.
An output that Hyprland reports at 0x0, or that the driver reports disabled while
Hyprland believes it is on, gets recovered automatically: the guard disables it with
a temporary `monitor` keyword rule, waits for Hyprland to commit that, then runs
`hyprctl reload` so the saved layout re-applies with a fresh modeset. The panel is
never disabled; it gets a `preferred` rule instead. Two attempts are made, each
waiting up to twenty seconds for the outputs to settle. This covers the resume
failure where Aquamarine's post-resume restore is refused by the kernel and every
external stays dark at 0x0 while `hyprctl reload` alone does nothing, because the
configured rule already matches. Cycling a dock output can bounce the whole
Thunderbolt dock for a few seconds; the description-based rules make that harmless.
If recovery fails, a notification asks for the manual path below.

`hypr-display-guard.service` runs `display-guard.py --watch`, which subscribes to
logind's `PrepareForSleep` signal on the system bus and runs the reconcile four and
thirty seconds after every resume. It derives the Hyprland instance itself, so it
needs no session environment. Install it once:

```sh
ln -s ~/.config/hypr/display-guard.service ~/.config/systemd/user/hypr-display-guard.service
systemctl --user daemon-reload
systemctl --user enable --now hypr-display-guard.service
```

Inspect its log with `journalctl --user -u hypr-display-guard.service`.

If a display is still stuck, press **Super+Ctrl+Shift+F12** or run
`~/.config/hypr/display-guard.py --recover`. It tries the same toggle first and only
if that fails briefly switches to another text console and back to reset the display
controllers, then toggles again. Applications stay open. Use
`~/.config/hypr/display-guard.py --status` for a check without changing any displays.
