-- Game-thread identity bridge for the authenticated shared-cache relay helper.
local M={counter=0}
local function valid(o)local ok,v=pcall(function()return o and o:IsValid()end);return ok and v end
local function prop(o,key)if not valid(o)then return nil end;local ok,v=pcall(function()return o:GetPropertyValue(key)end);if ok then return v end end
function M.init(config,log)M.config=config;M.log=log;log('multiplayer_backend=authenticated-shared-cache-v1; relay setup required')end
function M.tick()
 M.counter=M.counter+1;if M.counter%30~=1 then return end
 local own=nil;local lines={}
 for _,controller in ipairs(FindAllOf('PlayerController')or{})do
  if valid(controller)then
   local ok,local_only=pcall(function()return controller:IsLocalController()end)
   if ok and local_only then own=prop(prop(prop(controller,'Pawn'),'PlayerState'),'PlayerId');break end
  end
 end
 for _,state in ipairs(FindAllOf('PalPlayerState')or{})do
  local id=prop(state,'PlayerId')
  if type(id)=='number' and id>=0 and id<=2147483647 then
   local name='Player';pcall(function()name=state:GetPlayerName():ToString()end)
   lines[#lines+1]=tostring(math.floor(id))..'\t'..tostring(name):gsub('[\r\n\t]',' ')
  end
 end
 local f=io.open(M.config.RuntimeRoot..'/network-roster.tsv','w');if f then f:write(table.concat(lines,'\n'),'\n');f:close()end
 local path=M.config.RuntimeRoot..'/local-player.txt'
 if type(own)=='number' and own>=0 and own<=2147483647 then
  f=io.open(path,'w');if f then f:write(tostring(math.floor(own)),'\n');f:close()end
 else os.remove(path)end
end
return M
