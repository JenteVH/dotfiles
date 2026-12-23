local dap = require('dap')
dap.set_log_level('DEBUG')
-- The UI is validated separately; callbacks here operate on their actual session,
-- including child sessions created by the JS adapter.
dap.listeners.after.event_initialized.debug_tab = nil
dap.listeners.after.event_exited.debug_tab = nil
dap.listeners.on_session.debug_tab = nil
local case = assert(vim.env.DEBUG_CASE)
local root = assert(vim.env.DEBUG_FIXTURES)
local spec = {
  c = {'main.c', 'c', 4}, cpp = {'main.cpp', 'cpp', 4},
  python = {'main.py', 'python', 2}, python_test = {'test_example.py', 'python', 5},
  javascript = {'main.js', 'javascript', 2}, typescript = {'typescript/main.ts', 'typescript', 2},
  lua = {'main.lua', 'lua', 2}, luajit = {'main.lua', 'lua', 2}, bash = {'main.sh', 'sh', 3}, php = {'main.php', 'php', 3},
  rust = {'rust/src/main.rs', 'rust', 3}, rust_test = {'rust/src/main.rs', 'rust', 9},
  go = {'go/main.go', 'go', 4}, go_test = {'go/main_test.go', 'go', 5}, java_discovery = {'java/src/Main.java','java',4}, nlua = {'main.lua','lua',2}, lua54 = {'main.lua','lua',2}, lua51 = {'main.lua','lua',2}, java = {'java/src/Main.java', 'java', 4},
}
local item = assert(spec[case], case)
local cwd = root
if case=='typescript' then cwd=root..'/typescript' elseif case:match('^rust') then cwd = root .. '/rust' elseif case:match('^go') then cwd = root .. '/go' elseif (case=='java' or case=='java_discovery') then cwd = root .. '/java' end
vim.cmd.cd(cwd)
vim.cmd.edit(root .. '/' .. item[1])
vim.bo.filetype = item[2]
local bufnr = vim.api.nvim_get_current_buf()
require('dap.breakpoints').set({}, bufnr, item[3])
local complete, phase, last_session = false, 0
local debuggee_job, debuggee_channel
local function fail(message)
  if complete then return end
  complete = true
  print('FAIL ' .. case .. ': ' .. tostring(message))
  if last_session then last_session:disconnect({terminateDebuggee=true}) end
  vim.defer_fn(function() vim.cmd('cquit') end, 300)
end
local function request(session, command, arguments, callback)
  session:request(command, arguments, function(err, body)
    if err then fail(command .. ': ' .. vim.inspect(err)); return end
    local ok, msg = pcall(callback, body)
    if not ok then fail(msg) end
  end)
end
local function finish(session)
  complete = true
  dap.terminate({ hierarchy=true })
  vim.defer_fn(function()
    if next(dap.sessions()) ~= nil then print('FAIL '..case..': session remains after termination'); vim.cmd('cquit'); return end
    if debuggee_job then vim.fn.jobstop(debuggee_job) end
    print('PASS ' .. case .. ': breakpoint, variable=41, step, variable=42, terminate')
    for _, client in ipairs(vim.lsp.get_clients()) do client:stop(true) end
    vim.cmd('qa!')
  end, 1500)
end

local function inspect_value(session, scopes, expected, callback)
  local remaining, found, results = #scopes, false, {}
  if remaining == 0 then fail('no scopes'); return end
  for _, scope in ipairs(scopes) do
    request(session, 'variables', {variablesReference=scope.variablesReference}, function(body)
      for _, var in ipairs(body.variables or {}) do
        if var.name == 'value' or var.name == '$value' then
          table.insert(results, var.value)
          if tostring(var.value):match(tostring(expected)) then found=true end
        end
      end
      remaining=remaining-1
      if remaining==0 then
        if found then callback() else fail('value '..expected..' not found: '..vim.inspect(results)) end
      end
    end)
  end
end
dap.listeners.after.event_stopped['smoke'] = function(session, event)
  if complete then return end
  last_session = session
  local stage=phase
  phase=phase+1
  if stage>1 then fail('unexpected extra stop'); return end
  request(session, 'stackTrace', {threadId=event.threadId, startFrame=0, levels=1}, function(body)
    local frame=assert(body.stackFrames[1], 'no stack frame')
    if case=='bash' and stage==0 and frame.line==2 then phase=0; vim.defer_fn(function() session:request('continue',{threadId=event.threadId}) end,200); return end
    if stage==0 and frame.line~=item[3] then fail('wrong breakpoint line: '..frame.line); return end
    if case=='bash' then
      request(session, 'evaluate', {frameId=frame.id,expression='$value',context='watch'}, function(body)
        if not body.result:match(tostring(stage==0 and 41 or 42)) then fail('Bash evaluation: '..body.result); return end
        if stage==0 then request(session,'next',{threadId=event.threadId},function() end) else finish(session) end
      end)
      return
    end
    request(session, 'scopes', {frameId=frame.id}, function(scopes)
      inspect_value(session, scopes.scopes, stage==0 and 41 or 42, function()
        if stage==0 then
          request(session, 'next', {threadId=event.threadId}, function() end)
        else finish(session) end
      end)
    end)
  end)
end
local function launch()
  local config
  if case == 'java' then
    config={name='Java smoke', type='java', request='launch', mainClass='Main', cwd=cwd, classPaths={cwd..'/bin'}, modulePaths={}, projectName='debugfixture', javaExec='/usr/lib/jvm/java-17-openjdk/bin/java', console='internalConsole'}
  else
    config=vim.deepcopy(dap.configurations[item[2]][1])
  end
  if case=='c' or case=='cpp' then config.program=root..'/'..case..'-example'
  elseif case=='python_test' then config.program=nil; config.module='unittest'; config.args={'test_example.Example.test_value'}
  elseif case=='typescript' then config.program=root..'/typescript/dist/main.js'
  elseif case=='luajit' then config=vim.deepcopy(dap.configurations.lua[2])
  elseif case=='lua54' then config=vim.deepcopy(dap.configurations.lua[3])
  elseif case=='lua51' then config=vim.deepcopy(dap.configurations.lua[4])
  elseif case=='rust_test' then config=vim.deepcopy(dap.configurations.rust[3])
  elseif case=='go_test' then config={name='Go test smoke',type='go',request='launch',mode='test',program=cwd,args={'-test.run','^TestValue$'}} end
  config.cwd=cwd
  if case:match('^python') or case=='javascript' or case=='typescript' or item[2]=='lua' then config.console='internalConsole' end
  local ok, msg = pcall(dap.run,config)
  if not ok then fail(msg) end
end
if (case=='java' or case=='java_discovery') then
  vim.defer_fn(function()
    if not vim.wait(90000, function() return dap.adapters.java~=nil end, 100) then fail('Java LSP/debug bundle did not become ready')
    elseif case=='java_discovery' then
      local attempts=0
      local function discover()
        attempts=attempts+1
        require('jdtls.dap').fetch_main_configs(nil, function(configs)
          if #configs>0 then
            local config=configs[1]
            config.console='internalConsole'
            dap.run(config)
          elseif attempts<15 then vim.defer_fn(discover,2000) else fail('No main class discovered') end
        end)
      end
      discover()
    else launch() end
  end, 100)
elseif case=='nlua' then
  local socket=root..'/nlua-target.sock'
  debuggee_job=vim.fn.jobstart({'nvim','--headless','-u',vim.env.DEBUG_TEST_INIT,'-i','NONE','--listen',socket,'-c',"lua require('osv').launch({port=8087})"})
  vim.defer_fn(function()
    debuggee_channel=vim.fn.sockconnect('pipe',socket,{rpc=true})
    if debuggee_channel==0 then fail('Could not reach target Neovim');return end
    dap.listeners.after.event_initialized['nlua-fixture']=function()
      vim.defer_fn(function() vim.rpcnotify(debuggee_channel,'nvim_exec_lua',string.format("dofile(%q)",root.."/main.lua"),{}) end,500)
    end
    dap.run({name='Neovim smoke',type='nlua',request='attach',host='127.0.0.1',port=8087})
  end,2000)
else launch() end
vim.defer_fn(function() fail('timed out in phase '..phase) end, 120000)
