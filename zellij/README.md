# Zellij

## Save and restore layouts

Press **Ctrl+o, then m** to open the layout manager.

- **F2** or **Save current session as a layout**: save all current tabs under a name.
- **F3** on a layout: rename it and its matching swap-layout file in the same
  folder. Existing names cannot be overwritten. Choose another default before
  renaming the configured startup layout.
- **F4** on a layout: update that exact saved file from the current session,
  including project layouts under `kdl/`. Confirm to replace it with all current
  tabs; its previous contents are backed up.
- **Enter** on a saved layout: restore it in a fresh session. The previous
  session stays running; use **Ctrl+o, then w** to switch back.
- **Delete** or **F8** on a layout: confirm removal from the manager. The layout and any
  matching swap layout are backed up; running sessions stay open. The configured
  startup layout is labelled `[startup]` and protected until you choose another default.
- **Esc**: close the manager.

The manager lists layouts from `layouts/` and existing project layouts from
`kdl/`. It saves to `layouts/<name>.kdl`, excludes its own popup, and asks before
replacing an existing file. Updated, renamed, and removed files are backed up under
`~/.local/state/zellij/layout-backups/`.

Saved snapshots include their swap layouts. When updating a layout with a
separate swap-layout file, the old companion is backed up and removed so that
restoration uses the arrangements captured in the new snapshot.

If an older snapshot captured `zellij action dump-layout` as a pane command,
saving through the manager converts that entry to a normal shell while keeping
its directory and position. This prevents restored tabs from printing layout
configuration instead of opening a shell.

Restoration preserves Zellij's saved command settings, including suspended
commands that wait for Enter. Running process memory and editor buffers are
not part of a layout snapshot. The manager uses the installed Python 3 and fzf;
no additional Zellij plugin permissions are needed.

**Ctrl+o, then l** still opens Zellij's built-in layout manager for applying a
layout to existing tabs.

## Left sidebar

New sessions use a 22-column left tab sidebar with Catppuccin Macchiato colors.
The bottom status bar and existing keybindings remain available. Click a sidebar
entry to switch tabs, or use `Ctrl+t` followed by a tab number.

Start a session with `zellij`, or explicitly select the layout:

```sh
zellij --layout vertical-tabs-left
```

Existing sessions keep their current layout. Detaching and reattaching does not
change it; start a new session to use the sidebar. On first load, Zellij asks for
the plugin's `ReadApplicationState` and `ChangeApplicationState` permissions so
it can display and switch tabs. Focus the sidebar and press `y` to allow them.

Sidebar colors and label formatting are in the `vertical-tabs` plugin alias in
`config.kdl`. Width is set by `size=22` in `layouts/vertical-tabs-left.kdl`, its
matching swap layout file, and the saved project layouts under `kdl/`.

The sidebar plugin is [cfal/zellij-vertical-tabs v0.1.0](https://github.com/cfal/zellij-vertical-tabs/releases/tag/v0.1.0)
with the local [mouse-click fix](plugins/vertical-tabs-click-fix.patch). The patch
accounts for `padding_top` when selecting a clicked tab and calculating the
visible range, and ignores clicks on empty rows. It preserves the sidebar spacing.
The patched `plugins/zellij-vertical-tabs.wasm` has SHA-256:

```text
202d22e5f73a5ba37be59c8209cda7d892c0ee0f0f71a44d6b54dce08d3dd474
```

To rebuild, unpack the upstream v0.1.0 source and run from its directory:

```sh
patch -p1 < ~/.config/zellij/plugins/vertical-tabs-click-fix.patch
rustup target add wasm32-wasip1
cargo build --release --locked
```

The result is `target/wasm32-wasip1/release/zellij-vertical-tabs.wasm`.
Keep the upstream `Cargo.lock` to retain its original Zellij SDK dependency.

To restore the built-in layout for new sessions, set `default_layout "default"`
in `config.kdl`. Saved project layouts explicitly define their own sidebars.
