local M = {}
function M.start()
  local util = require("config.debug.util")
  local java = util.tools("jdk-21/bin/java")
  if vim.fn.executable(java) ~= 1 or vim.fn.executable(util.mason("bin/jdtls")) ~= 1 then
    vim.notify("Java debugging needs :DapInstall and scripts/install-debug-runtimes.py; see DEBUGGING.md", vim.log.levels.WARN)
    return
  end
  local root = util.root({ "gradlew", "mvnw", "pom.xml", "build.gradle", "build.gradle.kts", ".git" })
  local bundles = vim.fn.glob(util.mason("share/java-debug-adapter/com.microsoft.java.debug.plugin*.jar"), false, true)
  -- The fixed-name link and versioned JAR may refer to the same file.
  local resolved, seen = {}, {}
  vim.list_extend(bundles, vim.fn.glob(util.mason("share/java-test/*.jar"), false, true))
  for _, bundle in ipairs(bundles) do
    local name = vim.fs.basename(bundle)
    local real = vim.uv.fs_realpath(bundle)
    if real and not seen[real] and vim.fn.filereadable(util.mason("packages/jdtls/plugins/" .. name)) == 0 and not name:match("^com%.microsoft%.java%.test%.runner") and not name:match("^jacocoagent") then
      seen[real] = true
      table.insert(resolved, real)
    end
  end
  local runtime = util.tools("jdk-21")
  local runtimes = { { name = "JavaSE-21", path = runtime, default = true } }
  if vim.fn.isdirectory("/usr/lib/jvm/java-17-openjdk") == 1 then
    runtimes = { { name = "JavaSE-17", path = "/usr/lib/jvm/java-17-openjdk", default = true }, { name = "JavaSE-21", path = runtime } }
  end
  local capabilities = vim.lsp.protocol.make_client_capabilities()
  local ok, cmp = pcall(require, "cmp_nvim_lsp")
  if ok then capabilities = cmp.default_capabilities(capabilities) end
  require("jdtls").start_or_attach({
    cmd = { util.mason("bin/jdtls"), "--java-executable", java, "-data", vim.fn.stdpath("cache") .. "/jdtls/" .. vim.fn.sha256(root):sub(1, 16) },
    root_dir = root, capabilities = capabilities,
    settings = {
      java = {
        configuration = { runtimes = runtimes },
        autobuild = { enabled = true },
        inlayHints = {
          parameterNames = { enabled = "all" },
          variableTypes = { enabled = true },
          parameterTypes = { enabled = true },
        },
      },
    },
    init_options = { bundles = resolved },
  }, { dap = { hotcodereplace = "auto" } })
end
return M
