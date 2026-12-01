# Debugging in Neovim

Open Neovim from the project root, open a source file, set a breakpoint with
`Space d b`, then press `F5` and choose a launch configuration.

| Key | Action |
| --- | --- |
| F5 | Start / continue |
| F10 / F11 / F12 | Step over / into / out |
| Space d b / Space d B | Breakpoint / conditional breakpoint |
| Space d u | Toggle scopes, watches, stack and console |
| Space d E | Inspect expression under cursor |
| Space d e (visual mode) | Inspect selection |
| Space d r | Debug REPL |
| Space d l | Run last configuration |
| Space d q | Stop the session and its child sessions |
| Space d R | Restart |

Debugger panels open in a separate, reusable tab so existing terminal splits
keep their dimensions. This avoids a Neovim terminal-renderer crash seen when
resizing the embedded Codex terminal. Use `gt` / `gT` to switch between the
debugger and your original tab. `Space d u` focuses the debugger tab from
elsewhere, or toggles its panels when already there. Panels and output stay open
after a program exits or a session ends; an exit notification shows the status
code. Close the panels with `Space d u` when finished reviewing the output.

`DapHealth` checks installed adapters and runtime dependencies. `DapShowLog`
opens the DAP log; `MasonLog` shows adapter installation failures.

## Installation

The plugin declarations have one owner for DAP setup. Language modules live in
`lua/config/debug/`; adding a language must not add another `nvim-dap` config
function that would replace the shared setup.

On a fresh machine:

1. Run `:Lazy install` to install plugins.
2. Run `:DapInstall` to install missing Mason packages. `:Mason` shows progress.
3. Run `python3 ~/.config/nvim/scripts/install-debug-runtimes.py`.
4. Restart Neovim and run `:DapHealth`.

The runtime script supports Linux x86_64 and requires Python 3.12+, curl, tar,
PHP development headers (`phpize`, `php-config`), make and a C compiler. It installs
Temurin Java 21, Xdebug for the current PHP ABI, and the Lua debugger under
`~/.local/share/nvim/debug-tools/` (or `$XDG_DATA_HOME/nvim/debug-tools/`). Java and
Lua downloads are checked against their published SHA-256 checksums. Rerunning
the script skips installed runtimes; rerun after upgrading PHP to a new minor
version or changing its thread-safety/debug build.

Mason manages debugpy, Delve, the PHP/JS/Bash adapters, jdtls, java-debug and
java-test. It stores installation versions in `mason-receipt.json`; plugin
versions are pinned in `lazy-lock.json`. Adapter upgrades are explicit through
`:Mason`. Install the language runtimes and `lldb-dap` with your system package
manager. The installer leaves system PHP configuration and the default Java
runtime unchanged.

## Language workflows

### Rust, C and C++

Rust uses LLDB and the pretty-printers from the active Rust toolchain. Cargo
configurations build before launch and read executable paths from Cargo's JSON
output, including custom target directories. Multiple binary/test artifacts
produce a picker. Build failures and picker cancellation do not launch a stale
binary. The tests choice adds `--no-run` and debugs the resulting test executable.

For C/C++, build an executable with debug symbols (`-g`, usually `-O0`), then
choose it in the executable picker. The same launch/attach configurations are
available for Objective-C and Objective-C++ when their toolchains are installed.

For optimized-away Rust variables, use a Cargo configuration with
`env = { CARGO_PROFILE_DEV_OPT_LEVEL = "0" }` inside its `cargo` table.
This also changes build performance. `Space d l` rebuilds Cargo launches.

### Python and Go

Python's adapter has its own virtualenv. The program interpreter comes from
`VIRTUAL_ENV`, Conda or the project's `.venv`/`venv`; install project dependencies
and test frameworks there. Test runner detection supports unittest, pytest and
Django. `Space d n` debugs the nearest Python test, `Space d f` its class, and
visual `Space d s` debugs a selection.

Go uses Delve's build/debug and test modes. `Space d t` debugs the nearest test;
`Space d T` repeats it. Python/Go test navigation requires their Tree-sitter
parsers (the existing Tree-sitter configuration installs parsers on demand).

Remote Python/Go choices ask for a port. Start the remote debugger yourself and
forward the port as needed. Docker Python also asks for its source root; put
permanent mappings in the project's launch file.

### PHP

`Launch PHP script` loads the private Xdebug extension only for that debug
process and connects it to an automatically selected port. After a PHP upgrade,
rerun the runtime installer if `DapHealth` reports an ABI mismatch.

The listener choices use port 9003. PHP-FPM, a web server or a container must
load Xdebug in its own PHP runtime and enable `xdebug.mode=debug`, with its client
host/port pointing at Neovim. Trigger the request after starting the listener.
The Docker choice asks for the remote source root. No global Docker mapping is
applied to local scripts.

### JavaScript and TypeScript

Node can launch a JS file or attach to an inspector (default port 9229).
TypeScript launches the compiled JS entry you select; compile with
`sourceMap: true` in `tsconfig.json`. Project launch files are preferable for
bundlers, tsx/ts-node and monorepos. The adapter is given the workspace directory
explicitly so it can resolve TypeScript breakpoints before execution.

The Chrome choice asks for a development-server URL. Start that server first;
Chrome/Chromium must be installed. Set `runtimeExecutable` in a project launch
file if the browser is not in the adapter's usual locations.

### Lua and Bash

The native Lua adapter supports Lua 5.1–5.5 and LuaJIT. Installed interpreter
choices appear in the menu. For Neovim plugins/configuration, start
`:DapLuaServer` in the **target Neovim**, then choose `Neovim: attach to Lua` in a
second instance (default port 8086). Run the target code after attaching.

Bash uses the adapter's bundled bashdb. It initially stops at the first
statement; press F5 to continue to your breakpoint. Inspect shell variables by
adding `$name` to Watches or evaluating `$name` in the REPL. The adapter's Scopes
list only exposes a few shell status values. This configuration is for Bash,
not scripts requiring zsh/fish semantics.

### Java

Opening a Java buffer starts jdtls using the private Java 21 runtime, with debug
and test bundles. Wait for the server to import the project before F5; it
discovers main classes automatically. The existing system Java 17 remains the
default project runtime when present. Maven/Gradle project configuration can
select another installed JDK. `Space d n` / `Space d f` debug the nearest Java
test / test class.

## Project launch configurations

The F5 menu combines language defaults from `lua/config/debug/` with the list
returned by `.nvim/dap.lua` in the current working directory. Use
`:cd /path/to/project` when switching projects. The project file is read again
on each launch, so saved edits appear without restarting Neovim.

Project Lua uses Neovim's file trust mechanism. For a new or changed file, open
it, review it, and run `:trust`. The migrated Lowlands file is already trusted.

Create a `.nvim/dap.lua` returning a list of configurations. The `name` field is
the menu label; Lua functions can provide dynamic values. For Rust, the `cargo`
field builds the selected target before launching:

```lua
return {
  {
    name = "My Rust application",
    type = "lldb",
    request = "launch",
    cargo = {
      args = { "build", "--bin", "my-app" },
      filter = { name = "my-app", kind = "bin" },
    },
    cwd = "${workspaceFolder}",
    args = { "--config", "config/dev.yaml" },
  },
}
```

The Lowlands project has launch choices for its client, editor, Rust services,
and Go services. Run `tools/run-dev.sh` in a separate terminal when debugging
the client against the development stack. When debugging a service, stop the
existing copy first to free its port; run the other services separately.

Generic argument prompts accept a JSON array, such as
`["--config", "a path with spaces.yaml"]`. Arguments are passed as values and
are never evaluated by a shell.

## Validation

From this `nvim` directory, run `python3 tests/debug/smoke.py`. The tests build
temporary fixtures, use the installed adapters through nvim-dap, verify a
breakpoint and a value before/after stepping, then terminate each session.
They need local sockets/process tracing and the language toolchains. They do
not attach to existing application processes. See the runner's default case
list; pass case names to run a subset.

Run the UI regression test from this Neovim config directory:

```sh
nvim --headless -u NONE -i NONE -c 'lua local ok, err = pcall(dofile, "tests/debug/ui.lua"); if not ok then print(err); vim.cmd("cquit 1") end' -c 'qa!'
```

It checks that existing terminal windows keep their dimensions through debugger
open/close, toggles, REPL use, and debug-tab recreation. It also checks that
normal and failed program exits preserve the output and report their exit codes.

Run `nvim --headless -u NONE -l tests/debug/project.lua` to check project-file
loading, reloads, error handling, and provider registration.

References: [nvim-dap](https://github.com/mfussenegger/nvim-dap),
[Mason](https://github.com/mason-org/mason.nvim),
[Java integration](https://github.com/mfussenegger/nvim-jdtls),
[Lua debugger](https://github.com/actboy168/lua-debug).
