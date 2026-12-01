-- Run: nvim --headless -u NONE -i NONE -n -l tests/codex/terminal_fallback.lua
vim.opt.rtp:prepend(vim.fn.stdpath('data') .. '/lazy/codex.nvim')
local errors, sends, broadcasts = {}, {}, {}
local connected, send_success = false, true
package.loaded['codex.logger'] = setmetatable({
  error = function(...) errors[#errors+1] = table.concat({...}, ' ') end,
}, {__index=function() return function() end end})
package.loaded['codex.terminal'] = {
  open=function() end,
  ensure_visible=function() end,
  send=function(payload, opts)
    sends[#sends+1]={payload=payload,submit=opts.submit}
    return send_success
  end,
}
package.loaded['codex.terminal.buffer'] = {is_codex_terminal_buffer=function() return false end}
package.loaded['codex.server.init'] = {get_status=function()
  return {running=true,client_count=connected and 1 or 0}
end}
local codex = require('codex')
local selection = require('codex.selection')
local path = vim.fn.tempname() .. '.lua'
vim.fn.writefile({'local example = true','return example'},path)
vim.cmd.edit(path)
codex.state.server = {broadcast=function(method,params)
  broadcasts[#broadcasts+1]={method=method,params=params}; return true
end}
codex.state.config = {fallback_to_terminal_send=true,connection_timeout=30,queue_timeout=1000,connection_wait_delay=0}
selection.state.tracking_enabled=true
selection.server=codex.state.server
local function reset()
  for _,name in ipairs({'mention_timer','connection_timer'}) do
    local timer=codex.state[name]
    if timer then timer:stop();timer:close();codex.state[name]=nil end
  end
  codex.state.mention_queue={}
  selection.state.pending_selection=nil
  errors,sends,broadcasts={},{},{}
  send_success=true;connected=false
  codex.state.config.fallback_to_terminal_send=true
end
local failures={}
local function check(label,fn)
  reset()
  local ok,err=pcall(fn)
  if not ok then failures[#failures+1]=label..': '..tostring(err) else print('PASS '..label) end
end
check('file fallback does not also queue or time out',function()
  assert(codex.send_at_mention(path,nil,nil,'CodexAdd'))
  assert(#sends==1 and sends[1].payload=='@'..path..' ' and sends[1].submit==false,'expected one file insertion')
  vim.wait(80,function() return #errors>0 end,5)
  assert(#errors==0,table.concat(errors,'; '))
  assert(#codex.state.mention_queue==0 and codex.state.connection_timer==nil,'redundant queue/timer')
end)
check('selection fallback sends once without pending connection work',function()
  assert(selection.send_at_mention_for_visual_selection(1,2))
  assert(#sends==1 and sends[1].payload:find('local example = true',1,true),'expected selection payload once')
  vim.wait(80,function() return #errors>0 end,5)
  assert(#errors==0,table.concat(errors,'; '))
  assert(#codex.state.mention_queue==0 and codex.state.connection_timer==nil,'redundant queue/timer')
  assert(selection.state.pending_selection==nil,'selection left pending after delivery')
end)
check('fallback disabled retains connection queue',function()
  codex.state.config.fallback_to_terminal_send=false
  assert(codex.send_at_mention(path,nil,nil,'CodexAdd'))
  assert(#sends==0 and #codex.state.mention_queue==1 and codex.state.connection_timer~=nil)
end)
check('connected file uses websocket only',function()
  connected=true
  assert(codex.send_at_mention(path,nil,nil,'CodexAdd'))
  vim.wait(100,function() return #broadcasts>0 end,5)
  assert(#sends==0 and #broadcasts==1 and broadcasts[1].method=='at_mentioned')
end)
check('failed file insertion is not reported successful',function()
  send_success=false
  local ok=codex.send_at_mention(path,nil,nil,'CodexAdd')
  assert(ok==false,'terminal delivery failure reported as success')
  assert(#codex.state.mention_queue==0)
end)
check('failed selection insertion is not reported successful',function()
  send_success=false
  assert(selection.send_at_mention_for_visual_selection(1,2)==false,'terminal delivery failure reported as success')
  assert(#codex.state.mention_queue==0)
end)
reset()
vim.fn.delete(path)
if #failures>0 then print(table.concat(failures,'\n'));vim.cmd('cquit 1') else vim.cmd('qa!') end
