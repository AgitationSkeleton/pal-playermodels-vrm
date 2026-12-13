package.path='mod/PalPlayerModels/Scripts/?.lua;'..package.path
local Renderer=require('renderer');local root='build/tests/net-adapter';os.execute('mkdir "'..root..'/players" 2>nul')
local function object(name,props)
 if props and props.PlayerState and not props.Mesh then props.Mesh=object(name..'Mesh')end
 return {IsValid=function()return true end,GetFullName=function()return name end,GetPropertyValue=function(_,key)return props and props[key]end}
end
local local_pawn=object('Local',{PlayerState=object('LocalState',{PlayerId=1})});local remote=object('Remote',{PlayerState=object('RemoteState',{PlayerId=2})})
local controller=object('Controller',{Pawn=local_pawn});controller.IsLocalController=function()return true end
FindAllOf=function(class)if class=='PlayerController'then return {controller}elseif class=='PalPlayerCharacter'then return {remote,local_pawn}else return {}end end
local function write(path,id)local f=assert(io.open(root..path,'w'));f:write(id,'\n');f:close()end
local a,b=string.rep('a',64),string.rep('b',64);write('/local.txt',a);write('/players/2.txt',b)
Renderer.config={RuntimeRoot=root,RuntimeEnabled=true,MaxAvatars=1,HideOriginal=false};Renderer.log=function()end
Renderer.spawn=function(pawn,id)local key=pawn:GetFullName();Renderer.active[key]={id=id,pawn=pawn,mesh=pawn:GetPropertyValue('Mesh'),component=object('component'),binding={},model={sections={}},originals={}}end
Renderer.clear=function(key)Renderer.active[key]=nil end
Renderer.tick();assert(Renderer.active.Local and not Renderer.active.Remote,'Local player must take priority at the avatar cap')
Renderer.config.MaxAvatars=2;Renderer.counter=0;Renderer.tick();assert(Renderer.active.Remote and Renderer.active.Remote.id==b,'Remote registry mapping must attach')
write('/players/2.txt','');Renderer.counter=0;Renderer.tick();assert(not Renderer.active.Remote,'Withdrawn registry mapping must restore remote default')
print('Multiplayer local priority, remote mapping and withdrawal checks passed.')
local real_time=os.time;local now=real_time();os.time=function()return now end
Renderer.active={};Renderer.failed={};local spawn=Renderer.spawn;local attempts=0
Renderer.spawn=function(...)
 attempts=attempts+1;if attempts==1 then error('fixture: component not ready')end;return spawn(...)
end
Renderer.counter=0;Renderer.tick();assert(attempts==1 and not Renderer.active.Local)
Renderer.counter=0;Renderer.tick();assert(attempts==1,'Transient failure must have a cooldown')
now=now+6;Renderer.counter=0;Renderer.tick();assert(Renderer.active.Local and attempts==2,'Transient failure must retry after cooldown')
os.time=real_time
print('Renderer transient attachment retry checks passed.')
Renderer.spawn=spawn;Renderer.active={};Renderer.failed={}
controller.GetDefaultPlayerCharacter=function()return local_pawn end
controller.GetPropertyValue=function(_,key)if key=='Pawn'then return object('Mount')end end
Renderer.counter=0;Renderer.tick();assert(Renderer.active.Local,'Mount possession must retain the real local player character')
print('Mounted controller local-player discovery passed.')
write('/players/2.txt',b);Renderer.active={};Renderer.failed={}
local candidates={local_pawn,remote}
FindAllOf=function(class)if class=='PlayerController'then return {controller}elseif class=='PalPlayerCharacter'then return candidates else return {}end end
Renderer.counter=0;Renderer.tick();assert(Renderer.active.Remote,'Relevant remote pawn must attach')
candidates={local_pawn};Renderer.counter=0;Renderer.tick();assert(not Renderer.active.Remote,'Removed remote actors must release their renderer')
local respawn=object('RemoteRespawn',{PlayerState=object('RespawnState',{PlayerId=2})})
candidates={local_pawn,respawn};Renderer.counter=0;Renderer.tick();assert(Renderer.active.RemoteRespawn,'Recreated remote pawn must reattach its model')
print('Remote actor relevance removal and respawn reattachment passed.')
local previous=Renderer.active.RemoteRespawn;local replacement_mesh=object('NewMesh')
local state=respawn:GetPropertyValue('PlayerState')
respawn.GetPropertyValue=function(_,key)if key=='Mesh'then return replacement_mesh elseif key=='PlayerState'then return state end end
Renderer.counter=0;Renderer.tick();assert(Renderer.active.RemoteRespawn~=previous and Renderer.active.RemoteRespawn.mesh==replacement_mesh,'Mesh replacement must rebuild binding')
local same_name=object('RemoteRespawn',{PlayerState=state})
candidates={local_pawn,same_name};Renderer.counter=0;Renderer.tick();assert(Renderer.active.RemoteRespawn.pawn==same_name,'Reused actor names must not retain an old pawn')
local world=object('CurrentWorld');local old_world=object('OldWorld')
controller.GetWorld=function()return world end;local_pawn.GetWorld=function()return world end;same_name.GetWorld=function()return world end
local stale=object('PreviewOrOldWorld',{PlayerState=state});stale.GetWorld=function()return old_world end
candidates={stale,local_pawn,same_name};Renderer.counter=0;Renderer.tick();assert(not Renderer.active.PreviewOrOldWorld and Renderer.active.RemoteRespawn,'Other worlds must not consume remote rendering slots')
print('Replaced meshes, reused pawn names and world-scoped remote discovery passed.')
local old_controller=object('RetiredController',{Player=object('LocalPlayerOwner',{PlayerController=controller})})
old_controller.IsLocalController=function()return true end;old_controller.GetWorld=function()return old_world end
FindAllOf=function(class)if class=='PlayerController'then return {old_controller,controller}elseif class=='PalPlayerCharacter'then return candidates else return {}end end
Renderer.counter=0;Renderer.tick();assert(Renderer.active.Local and Renderer.active.RemoteRespawn,'Retired local controllers must not select the old world')
print('Renderer current local controller ownership check passed.')
