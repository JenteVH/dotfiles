local M = {}

-- Build through Cargo and use its reported artifact paths (including custom
-- target directories), never a guessed target/debug path or a shell command.
function M.build(options, callback)
  options = options or {}
  local args = vim.deepcopy(options.args or { "build", "--bins" })
  if args[1] ~= "build" and args[1] ~= "test" then
    vim.notify("Debug Cargo command must be build or test", vim.log.levels.ERROR)
    return
  end
  if args[1] == "test" and not vim.tbl_contains(args, "--no-run") then table.insert(args, "--no-run") end
  table.insert(args, "--message-format=json-render-diagnostics")
  table.insert(args, 1, "cargo")
  local cwd = options.cwd or vim.fs.root(0, { "Cargo.toml" }) or vim.fn.getcwd()
  vim.notify("Building debug target with Cargo…")
  vim.system(args, { cwd = cwd, text = true, env = options.env }, function(result)
    vim.schedule(function()
      if result.code ~= 0 then
        local errors = { result.stderr or "" }
        for line in (result.stdout or ""):gmatch("[^\n]+") do
          local ok, entry = pcall(vim.json.decode, line)
          if ok and entry.message and entry.message.rendered then table.insert(errors, entry.message.rendered) end
        end
        vim.notify("Cargo build failed:\n" .. table.concat(errors, "\n"), vim.log.levels.ERROR)
        return
      end
      local artifacts, seen = {}, {}
      for line in (result.stdout or ""):gmatch("[^\n]+") do
        local ok, entry = pcall(vim.json.decode, line)
        if ok and entry.reason == "compiler-artifact" and type(entry.executable) == "string" then
          local filter = options.filter or {}
          local matches = (not filter.name or entry.target.name == filter.name)
            and (not filter.kind or vim.tbl_contains(entry.target.kind, filter.kind))
          if args[2] == "test" then matches = matches and entry.profile.test end
          if matches and not seen[entry.executable] then
            seen[entry.executable] = true
            table.insert(artifacts, entry)
          end
        end
      end
      table.sort(artifacts, function(a, b) return a.executable < b.executable end)
      if #artifacts == 0 then
        vim.notify("Cargo produced no matching executable", vim.log.levels.ERROR)
      elseif #artifacts == 1 then
        callback(artifacts[1].executable)
      else
        vim.ui.select(artifacts, {
          prompt = "Debug Cargo target:",
          format_item = function(item) return item.target.name .. " (" .. table.concat(item.target.kind, ",") .. ") — " .. item.executable end,
        }, function(item) if item then callback(item.executable) end end)
      end
    end)
  end)
end

return M
