package.path='mod/PalPlayerModels/Scripts/?.lua;'..package.path
local root='build/tests/network-lifecycle';os.execute('mkdir "'..root..'/players" 2>nul')
local Network=require('network');local Renderer=require('renderer')
local now=1000;os.time=function()return now end
local function obj(name,props)return {IsValid=function()return true end,GetFullName=function()return name end,GetPropertyValue=function(_,key)return props[key]end}end
local uid=string.rep('f',8)..string.rep('0',8)..string.rep('0',8)..'00000001'
local state=obj('LocalState',{PlayerId=101,PlayerUId={A=-1,B=0,C=0,D=1}})
local other=obj('PeerState',{PlayerId=202,PlayerUId={A=-1,B=0,C=0,D=1}})
local inactive=obj('Inactive',{PlayerId=303,bIsInactive=true})
local props={PlayerState=state};local controller=obj('Controller',props);controller.IsLocalController=function()return true end
local controllers={controller}
FindAllOf=function(class)if class=='PlayerController'then return controllers elseif class=='PalPlayerState'then return {state,inactive}end;return {}end
local function read(name)local f=io.open(root..'/'..name,'r');if not f then return nil end;local s=f:read('*a');f:close();return s end
local function write(name,value)local f=assert(io.open(root..'/'..name,'w'));f:write(value);f:close()end
Network.init({RuntimeRoot=root},function()end);Network.tick()
assert(Network.uid(state)==uid,'Signed FGuid words must be canonical')
assert(read('local-player.txt'):match('101'),'PlayerState must remain available without a pawn')
assert(not read('network-roster.tsv'):find('303'),'Inactive states must not enter the roster')
local context=read('network-context.txt'):match('^%s*(.-)%s*$');local hash=string.rep('a',64)
write('players/202.txt',hash..'\t'..uid..'\n')
local function lease(expiry,ctx,ids)write('network-lease.txt',expiry..'\t'..ctx..'\tuid\t'..(ids or ',202,')..'\n')end
lease(now+10,context);assert(Renderer.remote_selection(root,202,other)==hash)
lease(now-1,context);assert(not Renderer.remote_selection(root,202,other),'Expired lease must restore default appearance')
lease(now+10,'wrong-context');assert(not Renderer.remote_selection(root,202,other),'Old contexts must be rejected')
lease(now+10,context,',303,');assert(not Renderer.remote_selection(root,202,other),'Only leased IDs may render')
lease(now+10,context);assert(not Renderer.remote_selection(root,202,obj('Different',{PlayerUId={A=1,B=2,C=3,D=4}})),'Reused numeric ID must not inherit a model')
controllers={};now=now+1;Network.tick();assert(not read('local-player.txt'));assert(not read('network-lease.txt'));assert(read('network-context.txt'):match('^%s*(.-)%s*$')~=context)
print('Network bridge identity, death, disconnect, roster, lease and ID-reuse checks passed.')
local world_a=obj('WorldA',{});world_a.GetAddress=function()return 100 end
local world_b=obj('WorldB',{});world_b.GetAddress=function()return 200 end
local active_world=world_a
controller.GetWorld=function()return active_world end;state.GetWorld=function()return active_world end
local old_state=obj('OldWorldState',{PlayerId=404});old_state.GetWorld=function()return world_a end
controllers={controller}
FindAllOf=function(class)if class=='PlayerController'then return controllers elseif class=='PalPlayerState'then return {state,old_state}end;return {}end
now=now+1;Network.tick();local before=read('network-context.txt');assert(read('network-roster.tsv'):find('404'))
write('network-lease.txt','fixture-old-lease');active_world=world_b;now=now+1;Network.tick()
assert(read('network-context.txt')~=before,'Persisted PlayerState must rotate context when the world changes')
assert(not read('network-lease.txt'),'Travel must invalidate the previous appearance lease')
assert(not read('network-roster.tsv'):find('404'),'Old-world PlayerStates must not enter the current roster')
controller.GetWorld=function()return world_a end;now=now+1;Network.tick();assert(not read('local-player.txt'),'Cross-world controller/state mismatch must suppress the heartbeat')
print('Seamless travel, world-scoped roster and transitional world mismatch checks passed.')
local stale_controller=obj('RetiredController',{Player=obj('LocalPlayerOwner',{PlayerController=controller}),PlayerState=old_state})
stale_controller.IsLocalController=function()return true end;stale_controller.GetWorld=function()return world_a end
assert(not Network.is_local_controller(stale_controller),'A replaced controller must not pass local ownership checks')
controller.GetWorld=function()return active_world end;controllers={stale_controller,controller};now=now+1;Network.tick()
assert(read('local-player.txt'):match('101'),'Discovery must skip retired controllers before the current local controller')
print('Retired controller ownership filtering passed.')
