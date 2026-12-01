local opt = vim.opt

-- Add local bin and Mason bin to PATH for custom scripts and LSP servers
vim.env.PATH = vim.fn.stdpath("data") .. "/mason/bin:" .. vim.fn.expand("~/.local/bin") .. ":" .. vim.env.PATH

-- General options
opt.number = true
opt.relativenumber = true

opt.expandtab = true
opt.shiftwidth = 4
opt.tabstop = 4
opt.smartindent = true
opt.wrap = false
opt.swapfile = false
opt.backup = false
opt.undodir = vim.fn.expand("~/.vim/undodir")
opt.undofile = true
opt.hlsearch = false
opt.incsearch = true
opt.termguicolors = true
opt.scrolloff = 8
opt.signcolumn = "yes"
opt.updatetime = 50
opt.colorcolumn = "88"
opt.cursorline = true
-- Keep characters readable: underline when navigating, bar when typing.
opt.guicursor = "n-v-c-sm:hor20,i-ci-ve-t:ver35,r-cr-o:hor25,a:blinkon0-Cursor/lCursor"
opt.splitbelow = true
opt.splitright = true
opt.mouse = "a"
opt.mousescroll = "ver:1,hor:1"
opt.ignorecase = true
opt.smartcase = true
opt.completeopt = "menuone,noselect"
opt.pumheight = 10
opt.hidden = true  -- Allow hidden buffers (don't force save when switching)
opt.ttimeoutlen = 150  -- Give Alt/Meta key sequences enough time to arrive
opt.autoread = true  -- Reload files changed outside Neovim
opt.clipboard = "unnamedplus"  -- Yank/delete/paste use the system clipboard

-- Python specific
local python3 = vim.fn.exepath("python3")
if python3 ~= "" then
  vim.g.python3_host_prog = python3
end
opt.pyxversion = 3

-- Folding (configured by nvim-ufo plugin)
-- Basic settings, ufo will override these
opt.foldlevel = 99
opt.foldlevelstart = 99
