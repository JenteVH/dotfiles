return {
  {
    "nvim-treesitter/nvim-treesitter",
    branch = "main",
    lazy = false,
    build = ":TSUpdate",
    config = function()
      local treesitter = require("nvim-treesitter")
      -- Keep parsers and queries in a writable location (also used in Docker).
      treesitter.setup({ install_dir = vim.fn.stdpath("data") .. "/treesitter-parsers" })

      local function enable(bufnr)
        if not vim.api.nvim_buf_is_valid(bufnr) or not vim.api.nvim_buf_is_loaded(bufnr) then
          return
        end
        local lang = vim.treesitter.language.get_lang(vim.bo[bufnr].filetype)
        if not lang or not vim.treesitter.get_parser(bufnr, lang) then
          return
        end

        vim.treesitter.start(bufnr, lang)
        if lang ~= "dart" and lang ~= "rust" and vim.treesitter.query.get(lang, "indents") then
          vim.bo[bufnr].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
          vim.bo[bufnr].smartindent = false
        end
      end

      local function enable_loaded_buffers()
        for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
          enable(bufnr)
        end
      end

      treesitter.install({
        "python", "lua", "rust", "vim", "vimdoc", "json", "yaml", "toml",
        "markdown", "markdown_inline", "diff", "bash", "dockerfile", "html", "xml", "css",
        "javascript", "typescript", "tsx", "regex", "sql", "dart", "php",
        "php_only", "blade", "cpp", "c",
      }):await(function(err)
        if not err then
          vim.schedule(enable_loaded_buffers)
        end
      end)

      vim.api.nvim_create_autocmd("FileType", {
        group = vim.api.nvim_create_augroup("TreesitterSetup", { clear = true }),
        callback = function(args)
          enable(args.buf)
          local lang = vim.treesitter.language.get_lang(args.match)
          if lang and require("nvim-treesitter.parsers")[lang] then
            -- Install additional languages on demand and enable the first buffer too.
            treesitter.install({ lang }):await(function(err)
              if not err then
                vim.schedule(function() enable(args.buf) end)
              end
            end)
          end
        end,
      })

      local selection = require("config.treesitter_selection")
      for _, lhs in ipairs({ "<M-Space>", "<C-Space>", "<C-@>" }) do
        vim.keymap.set({ "n", "x" }, lhs, selection.grow, {
          silent = true, desc = "Increment selection to named node",
        })
      end
      vim.keymap.set("x", "<C-s>", selection.scope, {
        silent = true, desc = "Increment selection to surrounding scope",
      })
      for _, lhs in ipairs({ "<M-BS>", "<M-Del>", "<C-BS>", "<BS>" }) do
        vim.keymap.set("x", lhs, selection.shrink, {
          silent = true, desc = "Shrink selection to previous named node",
        })
      end
    end,
  },
  {
    "nvim-treesitter/nvim-treesitter-textobjects",
    branch = "main",
    dependencies = { "nvim-treesitter/nvim-treesitter" },
    config = function()
      require("nvim-treesitter-textobjects").setup({
        select = { lookahead = true },
        move = { set_jumps = true },
      })

      local select = require("nvim-treesitter-textobjects.select")
      for lhs, capture in pairs({
        af = "@function.outer", ["if"] = "@function.inner",
        ac = "@class.outer", ic = "@class.inner",
        aa = "@parameter.outer", ia = "@parameter.inner",
        ab = "@block.outer", ib = "@block.inner",
      }) do
        vim.keymap.set({ "x", "o" }, lhs, function()
          select.select_textobject(capture, "textobjects")
        end, { silent = true, desc = "Select " .. capture })
      end

      local move = require("nvim-treesitter-textobjects.move")
      for method, mappings in pairs({
        goto_next_start = { ["]m"] = "@function.outer", ["]]"] = "@class.outer" },
        goto_next_end = { ["]M"] = "@function.outer", ["]["] = "@class.outer" },
        goto_previous_start = { ["[m"] = "@function.outer", ["[["] = "@class.outer" },
        goto_previous_end = { ["[M"] = "@function.outer", ["[]"] = "@class.outer" },
      }) do
        for lhs, capture in pairs(mappings) do
          vim.keymap.set({ "n", "x", "o" }, lhs, function()
            move[method](capture, "textobjects")
          end, { silent = true, desc = method:gsub("_", " ") .. " " .. capture })
        end
      end

      local swap = require("nvim-treesitter-textobjects.swap")
      vim.keymap.set("n", "<leader>a", function() swap.swap_next("@parameter.inner") end, {
        silent = true, desc = "Swap with next parameter",
      })
      vim.keymap.set("n", "<leader>A", function() swap.swap_previous("@parameter.inner") end, {
        silent = true, desc = "Swap with previous parameter",
      })
    end,
  },
  {
    "windwp/nvim-ts-autotag",
    opts = {},
  },
}
