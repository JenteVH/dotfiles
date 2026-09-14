local M = {}
local select = require("vim.treesitter._select")

local function selection_range()
  local first, last = vim.fn.getpos("v"), vim.fn.getpos(".")
  if first[2] > last[2] or (first[2] == last[2] and first[3] > last[3]) then
    first, last = last, first
  end
  if last[3] == #vim.fn.getline(last[2]) + 1 then
    last[2], last[3] = last[2] + 1, 0
  else
    -- Include all bytes of the final character, including multibyte characters.
    local regions = vim.fn.getregionpos(last, last, { exclusive = false })
    last = regions[#regions][2]
  end
  return { first[2] - 1, first[3] - 1, last[2] - 1, last[3] }
end

function M.grow()
  if not vim.treesitter.get_parser() then
    return
  end
  if vim.fn.mode() == "n" then
    vim.cmd.normal({ "v", bang = true })
  end
  select.select_parent(vim.v.count1)
end

function M.shrink()
  if vim.treesitter.get_parser() then
    select.select_child(vim.v.count1)
  end
end

function M.scope()
  local parser = vim.treesitter.get_parser()
  if not parser then
    return
  end
  parser:parse(true)

  local scopes = {}
  parser:for_each_tree(function(tree, language_tree)
    local query = vim.treesitter.query.get(language_tree:lang(), "locals")
    if query then
      for id, node in query:iter_captures(tree:root(), 0) do
        if query.captures[id] == "local.scope" then
          scopes[table.concat({ node:range() }, ":")] = true
        end
      end
    end
  end)

  -- Grow through native selections so shrinking retains the selection history.
  local previous = selection_range()
  while true do
    select.select_parent(1)
    local current = selection_range()
    if vim.deep_equal(previous, current) or scopes[table.concat(current, ":")] then
      return
    end
    previous = current
  end
end

return M
