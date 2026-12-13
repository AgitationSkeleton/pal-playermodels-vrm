package.path='mod/PalPlayerModels/Scripts/?.lua;'..package.path
local Rig=require('rig_profile');local Math=require('pose_math')
local model={poseProfile='humanoid',palette={{origin={0,0,0},parent=65535},{origin={1,0,0},parent=0},{origin={2,0,0},parent=1}}}
local binding={}
for i=1,3 do binding[i]={align={0,0,0,1},global={0,0,0,1},ratio=5,rest={p={i-1,0,0}}}end
Rig.prepare(model,binding);for _,b in ipairs(binding)do assert(b.ratio==1,'Bone fitting introduced anisotropic scale')end
local p=Rig.apply(model,binding,{{p={0,0,0},q={0,0,0,1}},{p={100,200,0},q={0,0,1.003,0}},{p={300,400,0},q={0,0,0,1}}})
local function distance(a,b)return math.sqrt((a[1]-b[1])^2+(a[2]-b[2])^2+(a[3]-b[3])^2)end
assert(math.abs(distance(p[1].p,p[2].p)-1)<1e-9 and math.abs(distance(p[2].p,p[3].p)-1)<1e-9,'Animated bone lengths changed')
local v={bind_position={1,0,0},bind_normal={1,0,0},dq_influences={{1,.5},{2,.5}}}
local dq={proportional=true,bind_origins={{0,0,0},{0,0,0}},sections={{vertices={v},positions={{}},normals={{}}}}}
Math.skin(dq,{{p={0,0,0},q={0,0,0,1}},{p={0,0,0},q={0,0,1,0}}},1)
local result=dq.sections[1].positions[1]
assert(math.abs(math.sqrt(result.X^2+result.Y^2+result.Z^2)-1)<1e-9,'Blended joint flattened under a 180 degree rotation')
local previous={result.X,result.Y,result.Z}
Math.skin(dq,{{p={0,0,0},q={0,0,0,-1}},{p={0,0,0},q={0,0,-1,0}}},1)
result=dq.sections[1].positions[1];assert(distance(previous,{result.X,result.Y,result.Z})<1e-9,'Antipodal quaternions changed deformation')
print('Source bone lengths, no axial scaling, joint volume and quaternion hemisphere checks passed.')

-- A single rigid influence must match an independently specified axis-angle
-- transform and translation, even when its input quaternion is not normalized.
for angle=-3,3,.3 do
 local q={0,0,math.sin(angle/2)*1.002,math.cos(angle/2)*1.002}
 dq.bind_origins={{.2,.3,.4}};v.bind_position={1,.7,.2};v.bind_normal={1,0,0};v.dq_influences={{1,1}}
 Math.skin(dq,{{p={2,3,4},q=q}},1)
 local p=dq.sections[1].positions[1];local c,s=math.cos(angle),math.sin(angle)
 assert(math.abs(p.X-(2+c*.8-s*.4))<1e-9 and math.abs(p.Y-(3+s*.8+c*.4))<1e-9 and math.abs(p.Z-3.8)<1e-9,'Rigid transform differs from analytic axis-angle result')
end
print('Analytic rigid-transform equivalence passed for non-unit input rotations.')
