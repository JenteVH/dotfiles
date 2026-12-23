-- nvim --headless -u NONE -i NONE -l tests/debug/docker_python.lua
local config = vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(vim.fn.fnamemodify(arg[0], ":p"))))
vim.opt.rtp:prepend(config)
for _, plugin in ipairs({ "nvim-dap", "nvim-dap-python" }) do
  vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/" .. plugin)
end

local dap = require("dap")
require("config.debug.python").setup()
local docker = dap.configurations.python[#dap.configurations.python]
assert(docker.name == "Attach to Docker debugpy")
local root = vim.fn.tempname() .. " project"
vim.fn.mkdir(root .. "/src", "p")
vim.fn.writefile({}, root .. "/docker-compose.dev.yml")
vim.api.nvim_buf_set_name(0, root .. "/src/main.py")

local output, prompts = "", 0
vim.fn.executable = function(name) return name == "docker" and 1 or 0 end
vim.system = function(args)
  assert(args[1] == "docker")
  local stdout = output
  if args[2] == "ps" then
    assert(args[#args] == "label=com.docker.compose.project.working_dir=" .. root)
    stdout = "web\nworker\n"
  else
    assert(args[2] == "inspect" and args[#args - 1] == "web" and args[#args] == "worker")
  end
  return { wait = function() return { code = 0, stdout = stdout } end }
end
vim.fn.input = function(_, default)
  prompts = prompts + 1
  return default
end

local web = vim.json.encode({
  ports = { { HostIp = "127.0.0.1", HostPort = "5681" } },
  mounts = { { Type = "bind", Source = root, Destination = "/code" } },
})
output = web .. '\n{"ports":null,"mounts":[]}\n'
local automatic = docker()
assert(automatic.connect.port == 5681 and automatic.connect.host == "127.0.0.1")
assert(automatic.pathMappings[1].localRoot == root and automatic.pathMappings[1].remoteRoot == "/code")
assert(prompts == 0)
local volume = web:gsub('"bind"', '"volume"')
for _, data in ipairs({ "", web .. "\n" .. web, volume }) do
  output = data
  local manual = docker()
  assert(manual.connect.port == 5678 and manual.pathMappings[1].remoteRoot == "/app")
end
assert(prompts == 6)
vim.fn.input = function() return "" end
assert(docker().connect == dap.ABORT)

local stopped = {}
local function session(id, parent)
  local s = { config = automatic, parent = parent, children = {}, on_close = {} }
  if parent then parent.children[id] = s end
  function s:disconnect(options)
    assert(options.terminateDebuggee == false and not next(self.children))
    table.insert(stopped, id)
    if parent then parent.children[id] = nil end
    for _, handler in pairs(self.on_close) do handler(self) end
  end
  return s
end
local parent = session(1)
local child = session(2, parent)
dap.session = function() return child end
local python = require("config.debug.python")
assert(python.detach_docker())
assert(vim.wait(1000, function() return #stopped == 2 end))
assert(stopped[1] == 2 and stopped[2] == 1)
parent.config = { name = "Launch file", type = "python", request = "launch" }
assert(not python.detach_docker())
vim.fn.delete(root, "rf")
print("PASS Docker Python discovery, manual fallback, cancellation and child-first detach")
