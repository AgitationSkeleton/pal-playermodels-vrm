package.path='mod/PalPlayerModels/Scripts/?.lua;'..package.path
local Rig=require('rig_profile');local Math=require('pose_math')
local model={poseProfile='mechanical',palette={{origin={0,0,40},parent=65535},{origin={10,0,60},parent=0}}}
local binding={{align={0,0,0,1},global={0,0,0,1},ratio=3,rest={p={0,0,100}}},{align={0,0,0,1},global={0,0,0,1},ratio=3,rest={p={50,0,150}}}}
assert(Rig.prepare(model,binding) and binding[1].ratio==1)
local result=Rig.apply(model,binding,{{p={0,0,100},q={0,0,0,1}},{p={50,0,150},q={0,0,0,1}}})
assert(result[1].p[3]==40 and result[2].p[1]==10 and result[2].p[3]==60,'Source proportions were stretched')
result=Rig.apply(model,binding,{{p={0,0,110},q={0,0,1,0}},{p={50,0,150},q={0,0,0,1}}})
assert(math.abs(result[2].p[1]+10)<1e-6 and result[2].p[3]==60,'FK parent rotation/root displacement failed')
model.palette[1].parent=1
assert(not pcall(Rig.apply,model,binding,{{p={0,0,100},q={0,0,0,1}},{p={50,0,150},q={0,0,0,1}}}),'Cycles must fail')
local human={poseProfile='humanoid',palette={{semantic='leftUpperLeg',direction={0,0,20}},{semantic='leftLowerLeg',direction={0,0,20}}}}
assert(Rig.scale(human,{{targetLength=40},{targetLength=40}},true)==.5)
assert(Rig.scale(human,{{targetLength=40},{targetLength=40}},false)==1)
print('Mechanical/carton proportions, FK, cycle guard and source-size scaling passed.')
