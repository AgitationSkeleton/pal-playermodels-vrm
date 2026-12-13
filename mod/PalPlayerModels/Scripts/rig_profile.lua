-- Source-proportion FK: preserve segment lengths for every current avatar.
local Math=require('pose_math')
local M={}
function M.prepare(model,binding)
 -- Legacy revisions have no source origins; retain their older adapter explicitly.
 if not model.palette[1].origin then return false end
 local special=model.poseProfile=='mechanical' or model.poseProfile=='carton'
 model.proportional=true;model.bind_origins={}
 local source,target,count=0,0,0
 for i,bone in ipairs(model.palette)do
  local b=binding[i]
  if bone.semantic=='leftUpperLeg' or bone.semantic=='leftLowerLeg' or bone.semantic=='rightUpperLeg' or bone.semantic=='rightLowerLeg'then
   local d=bone.direction
   if d and b.targetLength and b.targetLength>.1 then local n=math.sqrt(d[1]^2+d[2]^2+d[3]^2);if n>.1 then source=source+n;target=target+b.targetLength;count=count+1 end end
  end
  if special then b.align=b.global or {0,0,0,1}end
  b.ratio=1 -- Rotation calibration is allowed; axial shape stretching is not.
 end
 model.sourceSizeRatio=count>=2 and math.max(.1,math.min(4,source/math.max(target,.1)))or 1
 local solved,visiting={},{}
 local function solve(i)
  if solved[i]then return binding[i].source end
  assert(not visiting[i],'Cyclic source rig');visiting[i]=true
  local bone=model.palette[i];local b=binding[i];local parent=bone.parent;local p
  if parent and parent~=65535 then
   local j=parent+1;local pp=solve(j);local origin=model.palette[j].origin;local d={bone.origin[1]-origin[1],bone.origin[2]-origin[2],bone.origin[3]-origin[3]}
   local x,y,z=Math.rotate(binding[j].align,d);p={pp[1]+x,pp[2]+y,pp[3]+z}
  else p={Math.rotate(b.global or {0,0,0,1},bone.origin)}end
  b.source=p;model.bind_origins[i]=p;solved[i]=true;visiting[i]=nil;return p
 end
 for i=1,#binding do solve(i)end
 return true
end
function M.apply(model,binding,palette)
 if not model.proportional then return palette end
 for _,pose in ipairs(palette)do local q=pose.q;local n=math.sqrt(q[1]^2+q[2]^2+q[3]^2+q[4]^2);assert(n>1e-12,"Invalid pose rotation");pose.q={q[1]/n,q[2]/n,q[3]/n,q[4]/n}end
 local output,visiting={},{}
 local function solve(i)
  if output[i]then return output[i]end
  assert(not visiting[i],'Cyclic source rig');visiting[i]=true
  local b=binding[i];local parent=model.palette[i].parent;local p={}
  if parent and parent~=65535 then
   local j=parent+1;local pp=solve(j);local a=binding[j].source
   local d={b.source[1]-a[1],b.source[2]-a[2],b.source[3]-a[3]};local x,y,z=Math.rotate(palette[j].q,d)
   p={pp.p[1]+x,pp.p[2]+y,pp.p[3]+z}
  else
   local ratio=model.poseProfile=='humanoid' and model.sourceSizeRatio or math.max(.1,math.min(1,math.abs(b.source[3])/math.max(1,math.abs(b.rest.p[3]))))
   local grounded=model.poseProfile=='mechanical'
   for k=1,3 do local delta=(palette[i].p[k]-b.rest.p[k])*ratio;if grounded and k==3 then delta=0 end;p[k]=b.source[k]+delta end
  end
  output[i]={p=p,q=palette[i].q};visiting[i]=nil;return output[i]
 end
 for i=1,#binding do solve(i)end
 return output
end
function M.scale(model,binding,enabled)
 if model.proportional then
  if enabled or model.poseProfile~='humanoid'then return 1 end
  return math.max(.25,math.min(4,1/model.sourceSizeRatio))
 end
 if not enabled or model.poseProfile=='mechanical' or model.poseProfile=='carton' then return 1 end
 local source,target=0,0;local count=0
 for i,bone in ipairs(model.palette)do
  if bone.semantic=='leftUpperLeg' or bone.semantic=='leftLowerLeg' or bone.semantic=='rightUpperLeg' or bone.semantic=='rightLowerLeg' then
   local d=bone.direction;local b=binding[i]
   if d and b.targetLength and b.targetLength>.1 then local n=math.sqrt(d[1]^2+d[2]^2+d[3]^2);if n>.1 then source=source+n;target=target+b.targetLength;count=count+1 end end
  end
 end
 if count<2 or target<1 then return 1 end
 return math.max(.25,math.min(1,source/target))
end
return M
