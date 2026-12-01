local script = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p")
local config = vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(script)))
vim.opt.rtp:prepend(config)
vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/nvim-dap")

local root = vim.fn.tempname()
vim.env.XDG_STATE_HOME = root .. "/state"
assert(vim.fn.stdpath("state"):find(root, 1, true) == 1)
vim.fn.mkdir(vim.fn.stdpath("state"), "p")
vim.fn.mkdir(root .. "/.nvim", "p")
vim.cmd.cd(root)

local project, dap = require("config.debug.project"), require("dap")
local defaults = dap.providers.configs["dap.global"]
project.setup()
project.setup()
assert(dap.providers.configs["dap.global"] == defaults)
assert(dap.providers.configs["dap.launch.json"] == nil)
assert(dap.providers.configs["dap.project.lua"] == project.configurations)
assert(#project.configurations() == 0)

local path = root .. "/.nvim/dap.lua"
local errors = {}
vim.notify = function(message) table.insert(errors, message) end
local function write(contents)
  vim.fn.writefile({ contents }, path)
  assert(vim.secure.trust({ action = "allow", path = path }))
end

write('return {{ name = "First", type = "lldb", request = "launch", args = {"a path"} }}')
assert(project.configurations()[1].args[1] == "a path")
write('return {{ name = "Updated", type = "go", request = "launch" }}')
assert(project.configurations()[1].name == "Updated", "saved edits must be reread")

write('return {{ name = "Dynamic", type = "lldb", request = "launch", program = function() return "example" end }}')
assert(project.configurations()[1].program() == "example")

for _, contents in ipairs({ 'return {', 'error("broken")', 'return "invalid"', 'return {{name="incomplete"}}' }) do
  local count = #errors
  write(contents)
  assert(#project.configurations() == 0)
  assert(#errors == count + 1, "invalid project config must report an error")
end

write('_G.untrusted_project_executed = true; return {}')
assert(vim.secure.trust({ action = "deny", path = path }))
assert(#project.configurations() == 0)
assert(_G.untrusted_project_executed == nil)

vim.fn.delete(root, "rf")
print("PASS project Lua: providers, reloads, dynamic values, validation, and file trust")
