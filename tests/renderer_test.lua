package.path="mod/PalPlayerModels/Scripts/?.lua;"..package.path
local R=require("renderer")
R.config={};R.log=function()end
local function object(name,properties)
    local o=properties or {};o.name=name;o.alive=true
    function o:IsValid() return self.alive end
    function o:GetFullName() return self.name end
    function o:GetPropertyValue(key) return self[key] end
    function o:SetPropertyValue(key,value) self[key]=value end
    return o
end
local pawn=object("Player")
local function mesh(name,visible)
    local m=object(name,{visible=visible,VisibilityBasedAnimTickOption=2})
    function m:IsA(kind) return kind=="/Script/Engine.MeshComponent" or kind=="/Script/Engine.SkinnedMeshComponent" end
    function m:GetOwner() return pawn end
    function m:IsVisible() return self.visible end
    function m:SetVisibility(value) self.visible=value end
    return m
end
local body,head,hair=mesh("Body",true),mesh("HeadMesh",true),mesh("HairMesh",true)
local armor=mesh("ArmorMesh",true);local weapon=mesh("WeaponMesh",true)
local custom=mesh("Procedural",true)
function custom:K2_DestroyComponent() self.destroyed=true end
local components={body,head,custom,armor,weapon}
function pawn:K2_GetComponentsByClass() return components end
function body:GetChildrenComponents(_,out) out[1]=head end
function StaticFindObject() return object("Class") end
local state={pawn=pawn,mesh=body,component=custom,originals={}}
R.reconcile_visibility(state)
assert(not body.visible and not head.visible and custom.visible,"Original visual hiding failed")
components[#components+1]=hair
R.reconcile_visibility(state)
assert(not hair.visible and #state.originals==4,"Late assembled hair was not captured")
assert(not armor.visible and weapon.visible,'Clothing must hide, held weapons must remain visible')
R.config.ShowClothing=true;R.reconcile_visibility(state)
assert(armor.visible and not body.visible and not head.visible,'Clothing toggle exposed original body or failed to restore clothing')
R.config.ShowClothing=false;R.reconcile_visibility(state);assert(not armor.visible)
function pawn:K2_GetComponentsByClass() error("Optional API unavailable") end
body.visible=true;R.reconcile_visibility(state)
assert(not body.visible,"Optional discovery failure undid body hiding")
R.active.Player=state;R.clear("Player")
assert(body.visible and head.visible and hair.visible and custom.destroyed,"Clear failed to restore originals")
assert(body.VisibilityBasedAnimTickOption==2,"Animation tick policy not restored")
_G.PPM_FACE_EVENTS={Player={eye=6}}
assert(R.face_context(state)=="angry")
_G.PPM_FACE_EVENTS.Player={mouth=2};assert(R.face_context(state)=="pain")
_G.PPM_FACE_EVENTS.Player={eye=5,blink_until=os.clock()+1};assert(R.face_context(state)=="blink_happy")
print("Renderer visibility ledger and facial context checks passed.")
