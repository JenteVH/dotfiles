local config = assert(vim.env.DEBUG_CONFIG)
local data = vim.fn.stdpath("data")
vim.opt.rtp:prepend(config)
vim.opt.rtp:append(data .. "/treesitter-parsers")
vim.opt.rtp:prepend(data .. "/lazy/lazy.nvim")
require("lazy").setup(dofile(config .. "/lua/plugins/dap.lua"), {
  root = data .. "/lazy", lockfile = vim.env.DEBUG_TEST_ROOT .. "/lazy-lock.json",
  checker = { enabled = false }, change_detection = { enabled = false }, install = { missing = false },
  performance = { rtp = { reset = false } },
})
