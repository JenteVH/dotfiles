local augroup = vim.api.nvim_create_augroup
local autocmd = vim.api.nvim_create_autocmd
local autosave_timer

-- Neovim requests hints only from supporting clients, including ones that
-- register the capability after attaching (such as Java's language server).
autocmd("LspAttach", {
  group = augroup("lsp_inlay_hints", { clear = true }),
  callback = function(args)
    vim.lsp.inlay_hint.enable(vim.b[args.buf].inlay_hints_enabled ~= false, { bufnr = args.buf })
  end,
})

-- Close the location list after jumping to the selected item.
autocmd("FileType", {
  group = augroup("location_list_enter", { clear = true }),
  pattern = "qf",
  callback = function(args)
    if vim.fn.getwininfo(vim.api.nvim_get_current_win())[1].loclist == 1 then
      vim.keymap.set("n", "<CR>", "<CR><Cmd>lclose<CR>", {
        buffer = args.buf,
        silent = true,
        desc = "Jump to location and close list",
      })
    end
  end,
})

-- Highlight on yank
autocmd("TextYankPost", {
  group = augroup("highlight_yank", { clear = true }),
  callback = function()
    vim.highlight.on_yank()
  end,
})

-- Auto save normal file buffers after insert-mode and normal-mode edits.
autocmd({ "InsertLeave", "TextChanged" }, {
  group = augroup("autosave_insert_leave", { clear = true }),
  callback = function()
    if autosave_timer then
      autosave_timer:stop()
    end

    autosave_timer = vim.defer_fn(function()
      if vim.bo.buftype == "" and vim.bo.modified and vim.bo.modifiable and not vim.bo.readonly and vim.api.nvim_buf_get_name(0) ~= "" then
        vim.cmd("silent write")
      end
    end, 1000)
  end,
})

-- Python specific settings
autocmd("FileType", {
  pattern = "python",
  callback = function()
    vim.opt_local.colorcolumn = "88"
    vim.opt_local.textwidth = 88
    vim.opt_local.formatoptions:remove("t")
  end,
})

autocmd("FileType", {
  pattern = { "javascript", "javascriptreact", "typescript", "typescriptreact" },
  callback = function()
    vim.opt_local.expandtab = true
    vim.opt_local.shiftwidth = 2
    vim.opt_local.tabstop = 2
    vim.opt_local.softtabstop = 2
  end,
})

-- Auto format on save for Python files (black via conform, from the project venv)
autocmd("BufWritePre", {
  pattern = "*.py",
  callback = function(args)
    local ok, conform = pcall(require, "conform")
    if ok then
      conform.format({ bufnr = args.buf, timeout_ms = 3000 })
    end
  end,
})

-- Auto format on save for Go files
autocmd("BufWritePre", {
  pattern = "*.go",
  callback = function()
    if vim.lsp.get_clients({ bufnr = 0 })[1] then
      vim.lsp.buf.format()
    end
  end,
})

-- Set correct filetype for Python files
autocmd({ "BufRead", "BufNewFile" }, {
  pattern = { "*.py", "*.pyw" },
  callback = function()
    vim.bo.filetype = "python"
  end,
})

-- Detect JSON content in text files
autocmd({ "BufRead", "BufNewFile" }, {
  pattern = "*.txt",
  group = augroup("json_detect", { clear = true }),
  callback = function()
    local line = vim.fn.getline(1)
    if line:match("^%s*[%[%{]") then
      vim.bo.filetype = "json"
    end
  end,
})

-- Format JSON via python when jsonls isn't active
autocmd("BufWritePre", {
  pattern = "*.json",
  callback = function()
    if not vim.lsp.get_clients({ bufnr = 0, name = "jsonls" })[1] then
      local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
      local result = vim.fn.system("python3 -m json.tool", lines)
      if vim.v.shell_error == 0 then
        local formatted = vim.split(result, "\n", { trimempty = true })
        vim.api.nvim_buf_set_lines(0, 0, -1, false, formatted)
      end
    end
  end,
})
