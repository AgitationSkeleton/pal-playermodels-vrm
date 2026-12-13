package.path='mod/PalPlayerModels/Scripts/?.lua;'..package.path
local R=require('renderer');R.counter=0;R.log=function()end
FName=function(name)return name end
local function object(name)
 local o={};function o:IsValid()return true end;function o:GetFullName()return name end;function o:GetPropertyValue(k)return self[k]end;return o
end
local pawn=object('Player');local mesh=object('Mesh');local component=object('Custom')
local owner=object('WeaponActor');local held=object('WeaponVisual');held.RelativeLocation={X=1,Y=2,Z=3};held.RelativeScale3D={X=1,Y=1,Z=1}
function held:GetAttachParent()return mesh end;function held:GetAttachSocketName()return {ToString=function()return 'hand_r' end}end;function held:GetOwner()return owner end
function held:K2_SetRelativeLocation(p)self.position=p end;function held:SetRelativeScale3D(s)self.scale=s end
function mesh:GetChildrenComponents(_,out)out[1]=held end
function mesh:GetSocketTransform()return {Translation={X=10,Y=0,Z=20},Rotation={X=0,Y=0,Z=0,W=1},Scale3D={X=1,Y=1,Z=1}}end
local state={pawn=pawn,mesh=mesh,component=component,visualScale=.5,model={poseProfile='carton',palette={{semantic='rightHand'},{semantic='rightUpperArm',direction={10,0,0}}}},binding={{name='hand_r'},{targetLength=20}},attachments={}}
R.update_attachments(state,{{p={4,0,10}}})
assert(held.position.X==-5 and held.position.Y==2 and held.position.Z==-7,'Held visual does not track the custom grip')
assert(held.scale.X==.5,'Held visual scale does not match source arm ratio')
R.update_attachments(state,{{p={4,0,10}}});assert(held.position.X==-5,'Attachment correction accumulated across frames')
held.bAbsoluteScale=true -- Newly discovered records capture this flag once.
state.attachments={};state.attachment_scanned=false;R.update_attachments(state,{{p={4,0,10}}});assert(held.scale.X==.25,'Absolute-scale attachment did not include mesh scale')
function component:K2_DestroyComponent()end
R.active.Player=state;R.clear('Player')
assert(held.position.X==1 and held.position.Y==2 and held.position.Z==3 and held.scale.X==1,'Attachment state was not restored')
print('Retargeted held visual position/scale, nonaccumulation and restoration passed.')
