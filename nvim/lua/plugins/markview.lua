local function diff_line_hl(_, line)
  -- File headers must be checked before the +/- lines in a unified diff.
  if line:match("^diff%s") or line:match("^Index:%s")
      or line:match("^%-%-%-%s") or line:match("^%+%+%+%s") then
    return "MarkdownDiffFile"
  elseif line:match("^@@") then
    return "MarkdownDiffHunk"
  elseif line:match("^%+") then
    return "MarkdownDiffAdd"
  elseif line:match("^%-") then
    return "MarkdownDiffDelete"
  elseif line:match("^index%s") or line:match("^\\") then
    return "MarkdownDiffMeta"
  end
  return "MarkdownCode"
end

local function setup_highlights()
  local dark = vim.o.background == "dark"
  local normal = vim.api.nvim_get_hl(0, { name = "Normal", link = false })
  local bg = normal.bg or (dark and 0x161616 or 0xfafafa)
  local fg = normal.fg or (dark and 0xd6deeb or 0x303030)

  local function blend(accent, base, amount)
    local color = 0
    for _, shift in ipairs({ 16, 8, 0 }) do
      local a = bit.band(bit.rshift(accent, shift), 0xff)
      local b = bit.band(bit.rshift(base, shift), 0xff)
      color = color + bit.lshift(math.floor(a * amount + b * (1 - amount) + 0.5), shift)
    end
    return color
  end

  -- Mixing with the foreground keeps code blocks visible on Ashen's pure black.
  local code_bg = blend(fg, bg, 0.08)
  vim.api.nvim_set_hl(0, "MarkdownCode", { bg = code_bg })
  vim.api.nvim_set_hl(0, "MarkdownCodeHeader", { fg = fg, bg = blend(fg, bg, 0.14), bold = true })
  vim.api.nvim_set_hl(0, "MarkdownDiffMeta", { fg = blend(fg, code_bg, 0.7), bg = code_bg })

  -- Dedicated semantic colors: heading palettes and DiffAdd can be gray in Ashen.
  for name, colors in pairs({
    Add = { 0xa6da95, 0x216e39 },
    Delete = { 0xed8796, 0xb42336 },
    Hunk = { 0x8aadf4, 0x245e76 },
    File = { 0xeed49f, 0x795e26 },
  }) do
    local accent = colors[dark and 1 or 2]
    vim.api.nvim_set_hl(0, "MarkdownDiff" .. name, {
      fg = accent,
      bg = blend(accent, bg, 0.14),
      bold = name == "Hunk" or name == "File",
    })
  end
end

return {
  {
    "OXY2DEV/markview.nvim",
    -- Markview manages attachment itself; load after the priority-1000 theme.
    lazy = false,
    dependencies = {
      "nvim-treesitter/nvim-treesitter",
      "nvim-tree/nvim-web-devicons",
    },
    opts = {
      preview = { filetypes = { "markdown" } },
      markdown = {
        code_blocks = {
          label_direction = "left",
          label_hl = "MarkdownCodeHeader",
          border_hl = "MarkdownCodeHeader",
          info_hl = "MarkdownCodeHeader",
          min_width = 72,
          pad_amount = 1,
          default = { block_hl = "MarkdownCode", pad_hl = "MarkdownCode" },
          diff = { block_hl = diff_line_hl, pad_hl = diff_line_hl },
          patch = { block_hl = diff_line_hl, pad_hl = diff_line_hl },
        },
      },
    },
    config = function(_, opts)
      vim.treesitter.language.register("diff", "patch")
      require("markview").setup(opts)
      setup_highlights()
      vim.api.nvim_create_autocmd("ColorScheme", {
        group = vim.api.nvim_create_augroup("MarkdownCodeHighlights", { clear = true }),
        callback = setup_highlights,
        desc = "Keep Markdown code and diff blocks readable after theme changes",
      })
    end,
  },
}
