# Twig language support

Twiggy is enabled in `lua/plugins/lsp-native.lua` and inherits the shared LSP
keymaps (`gd`, `K`, `gr`, rename, completion, and code actions when supported).
Its root markers are `composer.json` and `.git`, supplied by nvim-lspconfig.

Install with the existing Mason setup:

```vim
:MasonInstall twiggy-language-server@26.4.1
```

Restart Neovim after changing the LSP configuration. Once loaded, use
`:LspRestart` to refresh clients or `:LspInfo` to inspect attachment.

## Craft and DDEV

Twiggy detects Craft/Symfony from `composer.json` and loads the project's Twig
environment for completion metadata and template loader paths. The PHP executable
is `scripts/twiggy-php`:

- Projects without `.ddev/config.yaml` use the host `php` executable.
- DDEV projects use the running web container's PHP, extensions, and database
  connection. Start the project with `ddev start` before editing Twig.
- Twiggy's installed PHP introspection helpers are copied into container
  `/tmp/nvim-twiggy-php`; nothing is added to the application repository.
- Template/class paths in the metadata are translated from `/var/www/html` to
  the local workspace path. This assumes DDEV's standard project mount.

The bridge needs Python 3 and DDEV on the host. Twig-CS-Fixer diagnostics are
disabled; this setup does not add a formatter or change the project's formatting.

## Verified behavior and limitations

Verified with Twiggy 26.4.1 and Neovim 0.12.5 against a Craft 5/DDEV project:

- `.twig` attachment and the existing `gd` mapping.
- Definition navigation for `{% extends '_layouts/base' %}` and local variables.
- Runtime Craft/Formie completion metadata, including `formieInclude`.

Twiggy does not resolve Formie's custom include functions by itself. Twig buffers
therefore use `lua/config/twig_navigation.lua` for these additional `gd` targets:

- `formieInclude`, `formieSiteInclude`, and `formiePluginInclude` jump to their PHP
  methods in the installed Formie `Extension.php`.
- A literal first argument to `formieInclude` checks the current template's
  ancestors under `templates/` for an override, then Formie's default templates.
  For example, from `_formie/contact/page.twig`, `_includes/alert-success` opens
  `_formie/contact/_includes/alert-success.twig`.
- `formieSiteInclude` checks the project templates root; `formiePluginInclude`
  checks only Formie's default form templates.
- Other definitions continue through the LSP. Jumps preserve the jumplist and
  tag stack (`Ctrl-o` / `Ctrl-t` to return).

This is static navigation: it infers an override root from the current file,
without querying the active form or notification settings. Computed paths,
template arrays, namespaced paths, and runtime-selected overrides cannot be
resolved by this fallback. It assumes the standard Composer vendor directory
and Craft `templates/` directory.

To activate the mapping in an already-open Twig buffer without restarting:

```vim
:lua vim.keymap.set('n', 'gd', require('config.twig_navigation').definition, { buffer = true, desc = 'Go to definition' })
```

The next Neovim launch loads it automatically for every attached Twig buffer.

Upstream: https://github.com/moetelo/twiggy
