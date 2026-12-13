package.path='mod/PalPlayerModels/Scripts/?.lua;'..package.path
local Renderer=require('renderer');local root='build/tests/net-adapter';os.execute('mkdir "'..root..'/players" 2>nul')
local function object(name,props)return {IsValid=function()return true end,GetFullName=function()return name end,GetPropertyValue=function(_,key)return props and props[key]end}end
local local_pawn=object('Local',{PlayerState=object('LocalState',{PlayerId=1})});local remote=object('Remote',{PlayerState=object('RemoteState',{PlayerId=2})})
local controller=object('Controller',{Pawn=local_pawn});controller.IsLocalController=function()return true end
FindAllOf=function(class)if class=='PlayerController'then return {controller}elseif class=='PalPlayerCharacter'then return {remote,local_pawn}else return {}end end
local function write(path,id)local f=assert(io.open(root..path,'w'));f:write(id,'\n');f:close()end
local a,b=string.rep('a',64),string.rep('b',64);write('/local.txt',a);write('/players/2.txt',b)
Renderer.config={RuntimeRoot=root,RuntimeEnabled=true,MaxAvatars=1,HideOriginal=false};Renderer.log=function()end
Renderer.spawn=function(pawn,id)local key=pawn:GetFullName();Renderer.active[key]={id=id,pawn=pawn,mesh=object('mesh'),component=object('component'),binding={},model={sections={}},originals={}}end
Renderer.clear=function(key)Renderer.active[key]=nil end
Renderer.tick();assert(Renderer.active.Local and not Renderer.active.Remote,'Local player must take priority at the avatar cap')
Renderer.config.MaxAvatars=2;Renderer.counter=0;Renderer.tick();assert(Renderer.active.Remote and Renderer.active.Remote.id==b,'Remote registry mapping must attach')
write('/players/2.txt','');Renderer.counter=0;Renderer.tick();assert(not Renderer.active.Remote,'Withdrawn registry mapping must restore remote default')
print('Multiplayer local priority, remote mapping and withdrawal checks passed.')
