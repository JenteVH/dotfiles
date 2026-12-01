local M = {}

local functions = { formieInclude = true, formieSiteInclude = true, formiePluginInclude = true }
local extension = "/vendor/verbb/formie/src/web/twig/Extension.php"
local defaults = "/vendor/verbb/formie/src/templates/_special/form-template"

-- Tokenize Twig tags only, keeping byte positions for the cursor. Quoted strings
-- and Twig comments cannot be mistaken for function calls. Handles multiline tags.
local function tokens_at_cursor(text, cursor)
  local offset = 1
  while offset <= #text do
    local first, last, opener = text:find("({[{%%#])", offset)
    if not first or first > cursor then return {} end
    local closer = ({ ["{{"] = "}}", ["{%"] = "%}", ["{#"] = "#}" })[opener]
    local tokens = {}
    offset = last + 1
    if opener == "{#" then
      offset = (text:find(closer, offset, true) or #text) + 2
    else
      while offset <= #text and text:sub(offset, offset + 1) ~= closer do
        local start = offset
        local char = text:sub(offset, offset)
        local word = text:match("^[%a_][%w_]*", offset)
        if char == "'" or char == '"' then
          offset = offset + 1
          while offset <= #text and text:sub(offset, offset) ~= char do
            offset = offset + (text:sub(offset, offset) == "\\" and 2 or 1)
          end
          table.insert(tokens, { kind = "string", value = text:sub(start + 1, offset - 1), first = start, last = offset })
          offset = offset + 1
        elseif word then
          offset = offset + #word
          table.insert(tokens, { kind = "word", value = word, first = start, last = offset - 1 })
        else
          offset = offset + 1
          if not char:match("%s") then
            table.insert(tokens, { value = char, first = start, last = start })
          end
        end
      end
      offset = offset + 2
      if cursor < offset then return tokens end
    end
    if cursor < offset then return {} end
  end
  return {}
end

local function template_file(directory, name)
  for _, suffix in ipairs({ "", ".twig", ".html", "/index.twig", "/index.html" }) do
    local path = directory .. "/" .. name .. suffix
    if vim.fn.filereadable(path) == 1 then return path end
  end
end

local function template_target(root, filename, name, method)
  -- Dynamic expressions, escaped paths, and Twig namespaces stay with the LSP.
  if name == "" or name:find("\\", 1, true) or name:find("#{", 1, true) or name:sub(1, 1) == "@" then return end
  local templates = root .. "/templates"
  if method == "formieSiteInclude" then return template_file(templates, name) end
  if method == "formieInclude" then
    -- Infer the custom template root from the current override's ancestors.
    -- Runtime form/notification settings are unavailable to the editor.
    for directory in vim.fs.parents(filename) do
      if directory:sub(1, #templates + 1) ~= templates .. "/" then break end
      local target = template_file(directory, name)
      if target then return target end
    end
  end
  return template_file(root .. defaults, name)
end

function M.resolve(bufnr, position)
  local filename = vim.api.nvim_buf_get_name(bufnr)
  local root
  -- Find the consuming Composer project, even when viewing a vendor template.
  for directory in vim.fs.parents(filename) do
    if vim.fn.filereadable(directory .. extension) == 1 then root = directory; break end
  end
  if not root then return end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local cursor = position[2] + 1
  for i = 1, position[1] - 1 do cursor = cursor + #lines[i] + 1 end
  local tokens = tokens_at_cursor(table.concat(lines, "\n"), cursor)
  for i, token in ipairs(tokens) do
    if token.kind == "word" and functions[token.value] and tokens[i + 1] and tokens[i + 1].value == "(" then
      if cursor >= token.first and cursor <= token.last then
        for row, line in ipairs(vim.fn.readfile(root .. extension)) do
          local column = line:find("function%s+" .. token.value .. "%s*%(")
          if column then return { path = root .. extension, row = row, col = column - 1 } end
        end
      end
      local argument, after = tokens[i + 2], tokens[i + 3]
      if argument and argument.kind == "string" and after and (after.value == ")" or after.value == ",")
        and cursor >= argument.first and cursor <= argument.last then
        local path = template_target(root, filename, argument.value, token.value)
        if path then return { path = path, row = 1, col = 0 } end
      end
    end
  end
end

function M.definition()
  local target = M.resolve(vim.api.nvim_get_current_buf(), vim.api.nvim_win_get_cursor(0))
  if not target then return vim.lsp.buf.definition() end
  local position = { line = target.row - 1, character = target.col }
  vim.lsp.util.show_document({
    uri = vim.uri_from_fname(target.path),
    range = { start = position, ["end"] = position },
  }, "utf-8", { focus = true })
end

return M
