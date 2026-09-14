-- Compatibility shims for plugins that lag behind current Neovim APIs.

-- Silence deprecation notices: they pile up from third-party plugins and can
-- only be fixed upstream, so the warnings are pure noise.
vim.deprecate = function() end

return {}
