# Local Codex plugin fix

`codex-terminal-fallback.patch` fixes ishiooon/codex.nvim at commit
`35e1f0ca76887a8e675dd4e329578a67f8f07273`. Successful terminal delivery
must not also queue the same file or selection for WebSocket delivery.
The redundant queue caused `Connection timeout - clearing 1 queued @ mentions`.
Failed terminal sends now return failure instead of reporting success.

The patch is applied to the installed plugin. It survives Neovim restarts;
plugin updates or reinstalls may replace it. Reapply against the compatible
version using:

```sh
git -C ~/.local/share/nvim/lazy/codex.nvim apply ~/.config/nvim/patches/codex-terminal-fallback.patch
```

Run the regression checks without contacting Codex or opening terminals:

```sh
nvim --headless -u NONE -i NONE -n -l ~/.config/nvim/tests/codex/terminal_fallback.lua
```
