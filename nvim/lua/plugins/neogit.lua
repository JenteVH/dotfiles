return {
  {
    "NeogitOrg/neogit",
    dependencies = {
      "nvim-lua/plenary.nvim",
      "nvim-telescope/telescope.nvim",
    },
    keys = {
      { "<leader>gg", "<cmd>Neogit<cr>", desc = "Neogit" },
    },
    opts = {
      mappings = {
        popup = {
          -- Keep navigation keys free and provide aliases for both layouts.
          ["l"] = false,
          ["gl"] = "LogPopup",
          ["gi"] = "IgnorePopup",
        },
        status = {
          ["gu"] = "Unstage",
        },
      },
    },
  },
}
