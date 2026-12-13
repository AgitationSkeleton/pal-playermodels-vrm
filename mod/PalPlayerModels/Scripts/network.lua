-- Game-thread identity bridge; the relay never controls gameplay replication.
local M={generation=0}
local function valid(o)local ok,v=pcall(function()return o and o:IsValid()end);return ok and v end
local function prop(o,key)if not valid(o)then return nil end;local ok,v=pcall(function()return o:GetPropertyValue(key)end);if ok then return v end end
local function label(o)local ok,v=pcall(function()return o:GetFullName()end);return ok and v or ''end
local function objects(class)local ok,v=pcall(FindAllOf,class);return ok and v or {}end
local function write(path,text)
 local f=io.open(path..'.tmp','w');if not f then return end;f:write(text);f:close()
 -- The Windows C runtime cannot replace an existing destination with rename.
 if os.rename(path..'.tmp',path)then return true end
 os.remove(path);return os.rename(path..'.tmp',path)
end
local function object_key(object)
 local key=label(object);local ok,address=pcall(function()return object:GetAddress()end)
 return key..(ok and ':'..tostring(address)or '')
end
function M.is_local_controller(controller)
 if not valid(controller)then return false end
 local ok,local_only=pcall(function()return controller:IsLocalController()end)
 if not ok or not local_only then return false end
 local current=prop(prop(controller,'Player'),'PlayerController')
 return not valid(current)or current==controller
end
function M.world_key(object)
 local ok,world=pcall(function()return object:GetWorld()end)
 if ok and valid(world)then return object_key(world)end
end
function M.uid(state)
 local value=prop(state,'PlayerUId');if not value then return nil end
 local ok,text=pcall(function()
  local words={value.A,value.B,value.C,value.D};local parts={}
  for _,n in ipairs(words)do if type(n)~='number'then return nil end;parts[#parts+1]=string.format('%08x',math.floor(n)&0xffffffff)end
  if #parts~=4 then return nil end;return table.concat(parts)
 end)
 if not ok or not text then
  ok,text=pcall(function()return value:ToString()end)
  if ok and type(text)=='string'then text=text:lower():gsub('[{}%-]','')else text=nil end
 end
 if type(text)=='string'and #text==32 and not text:find('[^0-9a-f]')and text~=string.rep('0',32)then return text end
end
function M.init(config,log)
 M.config=config;M.log=log;M.lastTime=nil;M.identity=nil;M.writtenContext=nil
 M.generation=M.generation+1;M.nonce=tostring(os.time())..'-'..tostring(math.floor(os.clock()*1000000))..'-'..M.generation
 os.remove(config.RuntimeRoot..'/network-lease.txt')
 log('multiplayer_backend=authenticated-shared-cache; stable identity optional; relay setup required')
end
function M.tick()
 local now=os.time();if M.lastTime==now then return end;M.lastTime=now
 local state=nil;local pawn=nil;local controller_world=nil
 for _,controller in ipairs(objects('PlayerController'))do
  if M.is_local_controller(controller)then controller_world=M.world_key(controller);pawn=prop(controller,'Pawn');state=prop(controller,'PlayerState')or prop(pawn,'PlayerState');break end
 end
 local state_world=M.world_key(state)
 if controller_world and state_world and controller_world~=state_world then state=nil end
 local current_world=controller_world or state_world
 local own=prop(state,'PlayerId');local uid=M.uid(state)
 local identity=valid(state)and (object_key(state)..':'..tostring(own)..':'..tostring(uid)..':'..tostring(current_world))or 'disconnected'
 if identity~=M.identity then M.identity=identity;M.generation=M.generation+1;os.remove(M.config.RuntimeRoot..'/network-lease.txt');os.remove(M.config.RuntimeRoot..'/local-player.txt')end
 local context=M.nonce..'-'..M.generation
 if context~=M.writtenContext then if not write(M.config.RuntimeRoot..'/network-context.txt',context..'\n')then return end;M.writtenContext=context end
 local rows={}
 for _,peer in ipairs(objects('PalPlayerState'))do
  local id=prop(peer,'PlayerId')
  if type(id)=='number'and id%1==0 and id>=0 and id<=2147483647 and not prop(peer,'bIsInactive')and (not current_world or M.world_key(peer)==current_world)then
   local name='Player';pcall(function()local v=peer:GetPlayerName();name=type(v)=='string'and v or v:ToString()end)
   rows[#rows+1]=tostring(id)..'\t'..tostring(name):gsub('[\r\n\t]',' ')..'\t'..(M.uid(peer)or '')
  end
 end
 write(M.config.RuntimeRoot..'/network-roster.tsv',table.concat(rows,'\n')..'\n')
 local path=M.config.RuntimeRoot..'/local-player.txt'
 if type(own)=='number'and own%1==0 and own>=0 and own<=2147483647 then
  write(M.config.RuntimeRoot..'/local-uid.txt',(uid or '')..'\n');write(path,tostring(own)..'\n')
 else os.remove(path);os.remove(M.config.RuntimeRoot..'/local-uid.txt')end
end
return M
