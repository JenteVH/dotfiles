local M = {}
local docker_name = "Attach to Docker debugpy"

-- Query the running containers only when the Docker option is selected.
local function docker_target()
  if vim.fn.executable("docker") == 0 then return end
  local markers = { "docker-compose.dev.yml", "docker-compose.yml", "docker-compose.yaml", "compose.yaml", "compose.yml", ".git" }
  local root = vim.fs.root(0, markers) or vim.fn.getcwd()
  local label = "label=com.docker.compose.project.working_dir=" .. root
  local ps = vim.system({ "docker", "ps", "-q", "--filter", label }, { text = true }):wait(1500)
  if ps.code ~= 0 or ps.stdout == "" then return end

  local format = '{"ports":{{json (index .NetworkSettings.Ports "5678/tcp")}},"mounts":{{json .Mounts}}}'
  local args = { "docker", "inspect", "--type", "container", "--format", format }
  vim.list_extend(args, vim.split(ps.stdout, "\n", { trimempty = true }))
  local result = vim.system(args, { text = true }):wait(1500)
  if result.code ~= 0 then return end

  local port, mapping
  for line in result.stdout:gmatch("[^\n]+") do
    local info = vim.json.decode(line, { luanil = { object = true } })
    local mount = vim.iter(info.mounts or {}):find(function(item)
      return item.Type == "bind" and item.Source == root
    end)
    for _, binding in ipairs(info.ports or {}) do
      if mount and (binding.HostIp == "127.0.0.1" or binding.HostIp == "0.0.0.0") then
        if port then return end -- Ambiguous, so use the manual prompts.
        port = tonumber(binding.HostPort)
        mapping = { localRoot = root, remoteRoot = mount.Destination }
      end
    end
  end
  return port, mapping
end

local function docker_config(base)
  local port, mapping = docker_target()
  if not port then
    port = require("config.debug.util").port(5678)
    if port == require("dap").ABORT then return { connect = port } end
    mapping = { localRoot = vim.fn.getcwd(), remoteRoot = vim.fn.input("Container source root: ", "/app") }
  end
  return {
    name = base.name, type = base.type, request = base.request,
    connect = { host = "127.0.0.1", port = port },
    pathMappings = { mapping },
  }
end

-- Close each Uvicorn subprocess before its parent so debugpy can accept another attach.
local function detach(session)
  if session.closed then return end
  local _, child = next(session.children)
  if child then
    child.on_close["docker.debugpy"] = vim.schedule_wrap(function() detach(session) end)
    detach(child)
  else
    session:disconnect({ terminateDebuggee = false })
  end
end

function M.detach_docker()
  local root = require("dap").session()
  while root and root.parent do root = root.parent end
  if not root or root.config.name ~= docker_name or root.config.type ~= "python" then return false end
  detach(root)
  return true
end

function M.setup()
  local util, python, dap = require("config.debug.util"), require("dap-python"), require("dap")
  python.setup(util.mason("packages/debugpy/venv/bin/python"))
  -- Leave test-runner and project-venv discovery to dap-python.
  table.insert(dap.configurations.python, {
    name = "Attach to debugpy", type = "python", request = "attach",
    connect = function() return { host = "127.0.0.1", port = util.port(5678) } end,
  })
  table.insert(dap.configurations.python, setmetatable({
    name = docker_name, type = "python", request = "attach",
  }, { __call = docker_config }))
end
return M
