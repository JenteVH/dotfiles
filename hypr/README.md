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
| Super+Shift+V | Toggle the focused workspace between dwindle tiling and scrolling. |
| Super+Tab | Switch to the next window in the focused group. |
| Super+Shift+Tab | Switch to the previous window in the focused group. |
| Super+T | Toggle windows on the focused monitor between fully opaque (the default) and transparent (95% SDR, 99.5% HDR), including inactive and fullscreen windows. |
| Super+B | Show or hide the Noctalia top bar on all monitors. |
| Super+R | Start recording dictation; press again to transcribe and paste into the same terminal. |
| Super+Shift+R | Cancel recording or transcription. |

The layout toggle applies to the open scratchpad when one is visible on the
focused monitor. Each workspace toggles independently; reloading the config or
starting a new session restores the configured layouts (dwindle by default).
The scrolling layout runs horizontally, with new windows appearing to the right.

Windows are fully opaque by default. Each monitor toggles independently, using a
named opacity rule that also applies to new windows and follows window moves
between monitors. The other monitors keep their current opacity. An entirely
empty monitor is a no-op until it has a window. The toggle changes the running
session; reloading the config or starting a new session restores full opacity.
`hypr-monitor-opacity.service` watches monitor/reload events and
checks color modes every two seconds, so reconnects and HDR/SDR switches update
the rules automatically, without fixed connector names or monitor models.
When transparency is enabled, HDR (`hdr` or `hdredid`) uses 99.5% opacity and SDR
uses 95%. The higher HDR value compensates for linear-light blending. The toggle
state survives a color-mode switch, with transparency adjusted to the monitor's
current mode. Both the watcher and Super+T use `monitor-opacity.py`, which owns
the transparent opacity levels.

Install the opacity watcher once; the Hyprland startup entry starts it each session:

```sh
mkdir -p ~/.config/systemd/user
ln -s ~/.config/hypr/hypr-monitor-opacity.service ~/.config/systemd/user/hypr-monitor-opacity.service
systemctl --user daemon-reload
systemctl --user start hypr-monitor-opacity.service
```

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
power cycles. Display activation itself is handled by the display guard below.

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

`hypr-display-guard.service` runs `display-guard.py --watch` for this Hyprland
session. It holds logind's `handle-lid-switch` inhibitor, so only this controller
decides whether closing the lid should suspend. If the service exits, logind's
normal lid policy resumes. Noctalia continues to own the existing idle timers.

| State | Policy |
|---|---|
| Lid open | Restore the panel's saved resolution, position and scale. |
| Lid closed, usable external | Disable the internal output; its windows move to the external desktop. |
| Lid closed, no external | Lock and suspend after a two-second disconnect debounce. |
| Lid closed, external still initializing | Allow recovery time; suspend if no usable external returns. |
| Resume | Wake appropriate displays, repair failed outputs, then re-evaluate the current lid state. |
| Intentional idle screen-off | Respect DPMS-off; keyboard/mouse input can wake the displays. |

The controller checks lid, DRM connector state and Hyprland every half second.
Recovery uses timed steps rather than sleeps under a shared lock, so lid opening
takes priority. Missing, disabled and 0x0 recovery targets do not count as success;
the same expected displays (matched by description across connector renumbering)
must be healthy for two seconds. Two attempts are followed by a cooldown and a
notification. It never switches text consoles automatically. The old system-level
`drm-reprobe-resume.service` is disabled to avoid simultaneous recovery attempts.
The webcam and audio resume services address separate hardware failures and remain
independent.

Software checks cannot confirm that a monitor actually shows a picture. If an
external screen is dark but still reports connected and enabled, manual recovery
resets the connected, enabled external outputs even when no failure is detected.
When a failed output can be identified, only that recovery target is reset.

Normal lid handling no longer changes brightness. Any saved brightness-zero state
from the old guard is restored once on opening. The panel rule comes from
`monitors.conf`, with a last-known rule in `~/.local/state/hypr-display-panel.json`
as a fallback. The guard reads both `monitor=` rules and Monique's `monitorv2`
blocks, including colour/ICC/HDR properties. Saving a disabled panel keeps the
last enabled panel settings for the next lid opening. Configure panel placement
with the lid open. Panel workspaces are returned on opening if they still reside
on their automatic fallback monitor;
workspaces deliberately moved to another monitor are left there. Empty workspaces
may be removed/recreated by the workspace plugin.

Monique is available from the app launcher or `monique`, installed in the user
environment at `~/.local/share/monique/venv`. Its settings and profiles live in
`~/.config/monique/`. It writes the existing `monitors.conf` in legacy Hyprland
format (using `monitorv2` blocks). Its daemon, clamshell handling, workspace
migration and login-screen integration are disabled for the trial. Port names
are enabled because the current dock's two Samsung outputs report identical
descriptions. Display guard and the workspace plugin remain responsible for lid,
recovery and workspace behaviour.

`hypr-sleep-lock.service` runs Hypridle using `hypridle-sleep.conf` with **no idle
listeners**. It handles logind lock requests and all PrepareForSleep signals,
including power-button, lid, menu and command-line suspend. `inhibit_sleep = 3`
holds logind's sleep delay inhibitor until the compositor confirms session locking.
The helper `lock-before-sleep.py --suspend` also checks `hyprctl -j locked` before
requesting sleep; failure cancels its own suspend request. Logind ultimately limits
delay inhibitors to its configured timeout, so this cannot prevent an administrator
from forcing sleep or compensate for a failed locker indefinitely.

**Super+Ctrl+P** locks and suspends. **Super+Shift+P** blanks displays on key release;
normal keyboard/mouse input wakes them. **Super+Ctrl+Shift+F12** requests display
recovery. `display-guard.py --status` inspects actual output state without changing
it. Logs are available from both user services.

Install on a fresh setup with Hypridle and Python GObject available:

```sh
ln -s ~/.config/hypr/hypr-display-guard.service ~/.config/systemd/user/hypr-display-guard.service
ln -s ~/.config/hypr/hypr-sleep-lock.service ~/.config/systemd/user/hypr-sleep-lock.service
systemctl --user daemon-reload
systemctl --user enable --now hypr-sleep-lock.service hypr-display-guard.service
python3 -B -m unittest discover -s ~/.config/hypr -p 'test_display_guard.py'
```

The installed Aquamarine is the official CachyOS `0.15.1-1.1` package. Upstream
[release 0.15.1](https://github.com/hyprwm/aquamarine/releases/tag/v0.15.1) includes
the disconnected display-controller fix (#410) and a fix for missing input events
after resume. It replaces the temporary local `0.15.0-2.2` backport. The package
signature, repository checksum, dependencies and Hyprland linking were verified;
the package and verification records are in
`~/.cache/aquamarine-release-upgrade-20260927`. A running compositor only loads the
new library after logout/login. The earlier backport build remains in
`~/.cache/lid-display-fix-20260927`, and pre-change user files are in
`~/.local/state/lid-display-fix-20260927/backup`.
