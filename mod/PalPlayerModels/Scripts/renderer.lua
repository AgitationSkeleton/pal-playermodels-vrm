local Reader=require("model_reader")
local Math=require("pose_math")
local Rig=require("rig_profile")
local each_object
local M={active={},models={},failed={},paused=false,counter=0}
local aliases={
 hips={"pelvis","hips","hip"},spine={"spine_01","spine","spine1"},chest={"spine_02","chest","spine2"},upperChest={"spine_03","upperchest","spine3"},
 neck={"neck_01","neck"},head={"head"},leftShoulder={"clavicle_l","shoulder_l","leftshoulder"},rightShoulder={"clavicle_r","shoulder_r","rightshoulder"},
 leftUpperArm={"upperarm_l","leftupperarm","l_upperarm"},leftLowerArm={"lowerarm_l","leftlowerarm","l_forearm"},leftHand={"hand_l","lefthand","l_hand"},
 rightUpperArm={"upperarm_r","rightupperarm","r_upperarm"},rightLowerArm={"lowerarm_r","rightlowerarm","r_forearm"},rightHand={"hand_r","righthand","r_hand"},
 leftUpperLeg={"thigh_l","leftupperleg","l_thigh"},leftLowerLeg={"calf_l","leftlowerleg","l_calf"},leftFoot={"foot_l","leftfoot","l_foot"},leftToes={"ball_l","lefttoes"},
 rightUpperLeg={"thigh_r","rightupperleg","r_thigh"},rightLowerLeg={"calf_r","rightlowerleg","r_calf"},rightFoot={"foot_r","rightfoot","r_foot"},rightToes={"ball_r","righttoes"},
}
for _,side in ipairs({"left","right"}) do
    local suffix=side=="left" and "_l" or "_r"
    for semantic,bone in pairs({Index="index",Middle="middle",Ring="ring",Little="pinky"}) do
        for part,n in pairs({Proximal=1,Intermediate=2,Distal=3}) do aliases[side..semantic..part]={bone.."_0"..n..suffix} end
    end
    aliases[side.."ThumbMetacarpal"]={"thumb_01"..suffix}
    aliases[side.."ThumbProximal"]={"thumb_02"..suffix}
    aliases[side.."ThumbIntermediate"]={"thumb_02"..suffix}
    aliases[side.."ThumbDistal"]={"thumb_03"..suffix}
end
local function valid(o) if not o then return false end;local ok,v=pcall(function()return o:IsValid()end);return ok and v end
local function property(o,k) if not valid(o) then return nil end;local ok,v=pcall(function()return o:GetPropertyValue(k)end);if ok then return v end end
local function label(o) if not valid(o) then return "<invalid>" end;return o:GetFullName() end
local function local_player_pawn(controller)
    local ok,pawn=pcall(function()return controller:GetDefaultPlayerCharacter()end)
    if ok and valid(pawn)then return pawn end
    return property(controller,"Pawn")
end
local function plain(name) return name:lower():gsub("[^a-z0-9]","") end
local function read_text(path)
    local f=io.open(path,"rb");if not f then return nil end;local s=f:read(128);f:close();return s and s:match("^%s*([0-9a-f]+)%s*$")
end
function M.remote_selection(root,pid,state)
    if type(pid)~='number'or pid%1~=0 or pid<0 or pid>2147483647 then return nil end
    local function read(path,limit)local f=io.open(path,'rb');if not f then return nil end;local v=f:read(limit+1);f:close();if v and #v<=limit then return v end end
    local function exists(path)local f=io.open(path,'rb');if not f then return false end;f:close();return true end
    local lease=read(root..'/network-lease.txt',4096)
    local required=lease or exists(root..'/network.json')or exists(root..'/network-managed.json')or exists(root..'/network-context.txt')
    local mode=nil
    if required then
        if not lease then return nil end
        local expiry,context,kind,ids=lease:match('^(%d+)\t([%w%-]*)\t(%a+)\t([,%d]+)%s*$')
        local now=os.time();expiry=tonumber(expiry)
        if (kind~='uid'and kind~='numeric')or not expiry or expiry<=now or expiry>now+30 or not ids:find(','..tostring(math.floor(pid))..',',1,true)then return nil end
        local current=read(root..'/network-context.txt',128)or '';current=current:match('^%s*(.-)%s*$')
        if context~=current then return nil end;mode=kind
    end
    local value=read(root..'/players/'..tostring(math.floor(pid))..'.txt',128)
    if not value then return nil end
    local id,uid=value:match('^([0-9a-f]+)%s*([0-9a-f]*)%s*$')
    if not id or #id~=64 then return nil end
    if uid~='' or mode=='uid'then
        local ok,network=pcall(require,'network')
        if #uid~=32 or not ok or network.uid(state)~=uid then return nil end
    end
    return id
end
local function copy_pose(mesh,bone,space) return Math.transform(mesh:GetSocketTransform(FName(bone),space or 2)) end
local identity={Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=0},Scale3D={X=1,Y=1,Z=1}}
function M.init(config,logger)
    M.config=config;M.log=logger;
    local options=io.open(config.RuntimeRoot..'/display-options.tsv','r')
    if options then for line in options:lines()do local k,v=line:match('^(%w+)\t([01])$');if k=='ShowClothing' or k=='UseSourceSize'then config[k]=v=='1'end end;options:close()end
    logger("renderer_build=0.2-rig5-source-profiles")
    if _G.PPM_MENU and _G.PPM_MENU.shutdown then pcall(_G.PPM_MENU.shutdown) end
    package.loaded.menu=nil
    if type(ue4ss_loaded_modules)=='table' then for path in pairs(ue4ss_loaded_modules) do if path:match('/menu%.lua$') then ue4ss_loaded_modules[path]=nil end end end
    local menu_ok,menu=pcall(require,'menu')
    if menu_ok then _G.PPM_MENU=menu;local ok,err=pcall(menu.init,config,M,logger);if not ok then logger('menu_init_failed='..tostring(err)) end end
    package.loaded.network=nil
    if type(ue4ss_loaded_modules)=='table' then for path in pairs(ue4ss_loaded_modules)do if path:match('/network%.lua$')then ue4ss_loaded_modules[path]=nil end end end
    local net_ok,network=pcall(require,'network');if net_ok then local ok,e=pcall(network.init,config,logger);if ok then _G.PPM_NETWORK=network else logger('network_init_failed='..tostring(e))end end
    M.install_face_hooks()
    M.face_enums={}
    for _,enum_name in ipairs({"EPalFacialEyeType","EPalFacialMouthType","EPalFacialEyeTarget"}) do
        local enum=StaticFindObject("/Script/Pal."..enum_name);M.face_enums[enum_name]={}
        if valid(enum) then
            for index=0,40 do
                local ok,name=pcall(function()return enum:GetNameByValue(index)end)
                if ok then
                    if type(name)~="string" then local converted,value=pcall(function()return name:ToString()end);name=converted and value or tostring(name) end
                    if name~="None" and name~="" then M.face_enums[enum_name][index]=name;logger("facial_enum="..enum_name.." value="..index.." name="..name) end
                end
            end
        end
    end
    for _,pawn in ipairs(FindAllOf("PalPlayerCharacter") or {}) do
        local facial=property(pawn,"PalFacial")
        if valid(facial) then
            local lines={"facial_component="..label(facial)}
            local function describe(class)
                class:ForEachFunction(function(fn)
                    local args={}
                    fn:ForEachProperty(function(p)args[#args+1]=p:GetFName():ToString()end)
                    lines[#lines+1]="function="..fn:GetFullName().." args="..table.concat(args,",")
                end)
                class:ForEachProperty(function(p)
                    local key=p:GetFName():ToString();local value=property(facial,key)
                    lines[#lines+1]="property="..key.." value="..tostring(value)
                end)
            end
            local ok,message=pcall(describe,facial:GetClass())
            if not ok then lines[#lines+1]="inspection_error="..tostring(message) end
            local f=io.open(config.RuntimeRoot.."/facial-api.txt","w")
            for _,line in ipairs(lines) do logger(line);if f then f:write(line,"\n") end end
            if f then f:close() end
            break
        end
    end
end

function M.install_face_hooks()
    _G.PPM_FACE_EVENTS=_G.PPM_FACE_EVENTS or {};_G.PPM_FACE_HOOKS=_G.PPM_FACE_HOOKS or {};_G.PPM_FACE_WATCH={}
    _G.PPM_FACE_DISPATCH=function(context,kind,value)
        local ok,message=pcall(function()
            local component=context:get();local key=label(component:GetOwner())
            if not _G.PPM_FACE_WATCH[key] then return end
            local event=_G.PPM_FACE_EVENTS[key] or {};_G.PPM_FACE_EVENTS[key]=event
            local raw=value
            if value~=nil then pcall(function()raw=value:get()end) end
            if kind=="blink" then event.blink_until=os.clock()+.14
            elseif kind=="eye" and type(raw)=="number" then event.eye=raw
            elseif kind=="mouth" and type(raw)=="number" then event.mouth=raw
            elseif kind=="default" then event.eye=1;event.mouth=1
            elseif kind=="talk" then event.talking=true
            elseif kind=="stop_talk" then event.talking=false end
            if kind~="blink" then M.log("facial_event="..kind.." value="..tostring(raw)) end
        end)
        if not ok then M.log("facial_event_failed="..tostring(message)) end
    end
    local hooks={Blink="blink",ChangeEye_ForMontageNotify="eye",ChangeEyeAndMouthMesh="eye",ChangeMouth_ForMontageNotify="mouth",ChangeDefaultFacial="default",StartNPCTalkMouth="talk",StopNPCTalkMouth="stop_talk"}
    for name,kind in pairs(hooks) do
        if not _G.PPM_FACE_HOOKS[name] then
            local ok,first,second=pcall(RegisterHook,"/Script/Pal.PalFacialComponent:"..name,function(context,value)
                if _G.PPM_FACE_DISPATCH then _G.PPM_FACE_DISPATCH(context,kind,value) end
            end)
            if ok then _G.PPM_FACE_HOOKS[name]={first,second} else M.log("facial_hook_unavailable="..name.." "..tostring(first)) end
        end
    end
end
function M.face_context(state)
    local event=_G.PPM_FACE_EVENTS and _G.PPM_FACE_EVENTS[label(state.pawn)] or {}
    local eye=({[2]='sleep',[3]='halfclose',[4]='pain',[5]='happy',[6]='angry',[7]='sad',[8]='pain'})[event.eye]
    local mouth=({[2]='pain',[3]='happy',[4]='angry'})[event.mouth]
    local context=eye or mouth or 'neutral';local talking=event.talking==true
    local now=os.clock();local blink=event.blink_until and now<event.blink_until
    if state.can_blink and context~='sleep' and context~='blink'then
        state.next_blink=state.next_blink or now+3.2
        if now>=state.next_blink then state.blink_until=now+.12;state.next_blink=now+3.5 end
        blink=blink or (state.blink_until and now<state.blink_until)
    end
    if talking and context~='sleep' and context~='blink' and math.floor(now*8)%2==0 then context=context=='neutral' and 'talk' or ('talk_'..context)end
    if blink then
        if context~='neutral' and context~='blink' and context~='sleep'then return 'blink_'..context end
        return 'blink'
    end
    return context
end
function M.update_face(state)
    if not state.face_materials or #state.face_materials==0 then return end
    local context=M.face_context(state)
    if context==state.face_context then return end;state.face_context=context
    for _,face in ipairs(state.face_materials)do
        local fallback=context:match('^blink_') and 'blink' or 'neutral'
        if context:match('^blink_talk_')then fallback='blink_'..context:sub(12)elseif context:match('^talk_')then fallback=context:sub(6)end
        if context=='halfclose'then fallback='sad'end
        local material=face.variants[context] or face.variants[fallback] or (context:match('^blink') and face.variants.blink) or face.variants.neutral
        if valid(material)then state.component:SetMaterial(face.section-1,material)end
    end
end
function M.clear(key)
    local state=M.active[key];if not state then return end;M.active[key]=nil
    if _G.PPM_FACE_WATCH then _G.PPM_FACE_WATCH[key]=nil end
    if _G.PPM_FACE_EVENTS then _G.PPM_FACE_EVENTS[key]=nil end
    for _,original in ipairs(state.originals or {}) do
        if valid(original.mesh) then
            pcall(function()original.mesh:SetVisibility(original.visible,false)end)
            if original.tick~=nil then pcall(function()original.mesh:SetPropertyValue("VisibilityBasedAnimTickOption",original.tick)end) end
        end
    end
    if state.original_scale and valid(state.mesh) then pcall(function()state.mesh:SetRelativeScale3D(state.original_scale)end) end
    for _,record in pairs(state.attachments or {})do if valid(record.component)then pcall(function()record.component:K2_SetRelativeLocation(record.location,false,{},true);record.component:SetRelativeScale3D(record.scale)end)end end
    if valid(state.component) then pcall(function()state.component:K2_DestroyComponent(state.pawn)end) end
    M.log("avatar_removed player="..key)
end
function M.clear_all() local keys={};for key in pairs(M.active) do keys[#keys+1]=key end;for _,key in ipairs(keys) do M.clear(key) end end
each_object=function(array,callback)
    local ok=pcall(function()array:ForEach(function(_,entry)
        local object=entry;pcall(function()object=entry:get()end);if valid(object) then callback(object) end
    end)end)
    if not ok and type(array)=="table" then
        for _,entry in ipairs(array) do
            local o=entry;pcall(function()o=entry:get()end)
            if valid(o) then callback(o) end
        end
    end
end
function M.bind_palette(mesh,model)
    local count=mesh:GetNumBones();assert(count>0 and count<=1024,"Invalid source skeleton bone count")
    local names,indices={},{}
    for i=0,count-1 do local name=mesh:GetBoneName(i):ToString();names[plain(name)]=name;indices[name]=i end
    local reference={};local visiting={}
    local function rest(name)
        if reference[name] then return reference[name] end
        assert(not visiting[name],"Cyclic target skeleton");visiting[name]=true
        local local_pose=Math.transform(mesh:GetRefPoseTransform(indices[name]))
        local parent=mesh:GetParentBone(FName(name)):ToString()
        local pose=indices[parent] and Math.compose(rest(parent),local_pose) or local_pose
        visiting[name]=nil;reference[name]=pose;return pose
    end
    local global_rotation={0,0,0,1}
    if model.side then
        local left=names[plain("upperarm_l")];local right=names[plain("upperarm_r")]
        if left and right then
            local a,b=rest(left).p,rest(right).p
            global_rotation=Math.align({model.side[1],model.side[2],0},{a[1]-b[1],a[2]-b[2],0})
        end
    end
    local binding={};local unresolved={}
    for i,bone in ipairs(model.palette) do
        local target=names[plain(bone.source)]
        for _,candidate in ipairs(aliases[bone.semantic] or {}) do if names[plain(candidate)] then target=names[plain(candidate)];break end end
        if not target then
            target=names.pelvis or names.hips
            unresolved[#unresolved+1]=bone.semantic.."/"..bone.source
        end
        assert(target,"No compatible source bone for "..bone.semantic.."/"..bone.source)
        binding[i]={name=target,inverse=Math.inverse(rest(target).q),align=global_rotation,global=global_rotation,rest=rest(target),ratio=1,axis={0,0,1}}
        if bone.direction and bone.child and bone.child~="" then
            local child_target=nil
            for _,candidate in ipairs(aliases[bone.child] or {}) do if names[plain(candidate)] then child_target=names[plain(candidate)];break end end
            if child_target then
                local a,b=rest(target).p,rest(child_target).p
                local rotated={Math.rotate(global_rotation,bone.direction)}
                local correction,ratio=Math.align(rotated,{b[1]-a[1],b[2]-a[2],b[3]-a[3]})
                binding[i].align=Math.mul(correction,global_rotation);binding[i].ratio=ratio;binding[i].targetLength=math.sqrt((b[1]-a[1])^2+(b[2]-a[2])^2+(b[3]-a[3])^2)
                local d=bone.direction;local length=math.sqrt(d[1]^2+d[2]^2+d[3]^2)
                if length>1e-6 then binding[i].axis={d[1]/length,d[2]/length,d[3]/length} end
            end
        end
    end
    if not M.reference_saved then
        local f=io.open(M.config.RuntimeRoot.."/bone-reference.tsv","w")
        if f then
            for bone in pairs(indices) do
                local pose=rest(bone)
                f:write(bone,"\t",table.concat(pose.p,"\t"),"\t",table.concat(pose.q,"\t"),"\n")
            end
            f:close();M.reference_saved=true
        end
    end
    if #unresolved>0 then M.log("fallback_bones="..table.concat(unresolved,",")) end
    return binding
end
local function poses(state)
    local output={}
    for i,binding in ipairs(state.binding) do
        local current=copy_pose(state.mesh,binding.name,2)
        output[i]={q=Math.mul(current.q,binding.inverse),p=current.p}
    end
    return Rig.apply(state.model,state.binding,output)
end
local function setup_material(state,index,section)
    local base=LoadAsset("/Game/Pal/Material/Character/Common/MI_PalLit.MI_PalLit")
    local pal=valid(base)
    if not pal then base=LoadAsset("/Interchange/gltf/M_Unlit.M_Unlit") end
    local textured=valid(base)
    if not textured then base=LoadAsset("/Engine/BasicShapes/BasicShapeMaterial.BasicShapeMaterial") end
    assert(valid(base),"No usable material template")
    M.log("material_template="..label(base))
    state.material_templates=state.material_templates or {};state.material_templates[index+1]={base=base,pal=pal,textured=textured}
    local material=state.component:CreateDynamicMaterialInstance(index,base,FName("None"))
    assert(valid(material),"Could not create avatar material")
    state.materials=state.materials or {};state.materials[index+1]=material
    material:SetVectorParameterValue(FName(pal and "BaseColor" or (textured and "BaseColorFactor" or "Color")),section.color)
    if pal then
        material:SetScalarParameterValue(FName("Base Color Intensity"),1)
        material:SetScalarParameterValue(FName("Normal Map Intensity"),0)
        material:SetScalarParameterValue(FName("Metallic"),0)
        material:SetScalarParameterValue(FName("Roughness"),.8)
    elseif textured then
        material:SetVectorParameterValue(FName("BaseColorTexture_OffsetScale"),{R=0,G=0,B=1,A=1})
        material:SetScalarParameterValue(FName("BaseColorTexture_Rotation"),0)
    end
    if textured and section.texture>=0 then
        local library=StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
        assert(valid(library),"Texture import library missing")
        local path=state.model.images[section.texture+1]
        local texture=library:ImportFileAsTexture2D(state.pawn,path)
        if valid(texture) then
            local parameter=pal and "Base Texture" or "BaseColorTexture"
            state.texture_cache=state.texture_cache or {};state.texture_cache[section.texture]=texture
            material:SetTextureParameterValue(FName(parameter),texture)
            M.log("texture_loaded="..path.." object="..label(texture))
            local ok,result=pcall(function()return material:K2_GetTextureParameterValue(FName(parameter))end)
            if ok then M.log("texture_parameter="..label(result)) end
        else error("Texture import failed: "..path) end
    end
end

function M.prepare_faces(state)
    state.face_materials={};local spare=#state.model.sections
    local library=StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
    for _,profile in ipairs(state.model.faces or {}) do
        local spec=state.material_templates[profile.section];local original=state.materials[profile.section]
        local output={section=profile.section,variants={neutral=original}}
        local by_image={[profile.variants.neutral]=original};state.texture_cache=state.texture_cache or {}
        state.component:SetMaterial(spare,original);spare=spare+1 -- Keep neutral rooted while another expression is displayed.
        for context,image_index in pairs(profile.variants) do
            if context~="neutral" and by_image[image_index] then output.variants[context]=by_image[image_index]
            elseif context~="neutral" then
                local texture=state.texture_cache[image_index]
                if not valid(texture) then texture=library:ImportFileAsTexture2D(state.pawn,state.model.images[image_index+1]);state.texture_cache[image_index]=texture end
                assert(valid(texture),"Face texture import failed: "..context)
                local material=state.component:CreateDynamicMaterialInstance(spare,spec.base,FName("None"));spare=spare+1
                assert(valid(material),"Face material creation failed")
                material:SetVectorParameterValue(FName(spec.pal and "BaseColor" or "BaseColorFactor"),state.model.sections[profile.section].color)
                material:SetTextureParameterValue(FName(spec.pal and "Base Texture" or "BaseColorTexture"),texture)
                if spec.pal then material:SetScalarParameterValue(FName("Normal Map Intensity"),0);material:SetScalarParameterValue(FName("Base Color Intensity"),1);material:SetScalarParameterValue(FName("Metallic"),0);material:SetScalarParameterValue(FName("Roughness"),.8)
                else material:SetVectorParameterValue(FName("BaseColorTexture_OffsetScale"),{R=0,G=0,B=1,A=1}) end
                output.variants[context]=material;by_image[image_index]=material
            end
        end
        state.face_materials[#state.face_materials+1]=output
        state.component:SetMaterial(profile.section-1,original)
    end
    local facial=property(state.pawn,"PalFacial")
    state.can_blink=property(facial,"bIsEnableEyeBlink")==true
end
function M.set_option(name,value)
    assert(name=='ShowClothing' or name=='UseSourceSize','Unknown display option')
    M.config[name]=value==true
    local f=assert(io.open(M.config.RuntimeRoot..'/display-options.tsv','w'))
    for _,k in ipairs({'ShowClothing','UseSourceSize'})do f:write(k,'\t',M.config[k]==true and '1' or '0','\n')end;f:close()
    if name=='UseSourceSize'then M.clear_all();M.failed={};M.counter=0
    else for _,state in pairs(M.active)do M.reconcile_visibility(state)end end
end
function M.reconcile_visibility(state)
    state.original_lookup=state.original_lookup or {}
    local function consider(original,descendant)
        if not valid(original) or label(original)==label(state.component) then return end
        if not original:IsA('/Script/Engine.MeshComponent') then return end
        local owner=nil;pcall(function()owner=original:GetOwner()end)
        local description=label(original):lower();local owner_name=label(owner):lower()
        local attached=descendant==true;local owned=label(owner)==label(state.pawn)
        -- Held actors are presentation attachments, not clothing. Never hide them with the body.
        if description:find('weapon') or owner_name:find('weapon') or description:find('shield') or description:find('glider') then return end
        local clothing=false
        for _,word in ipairs({'armor','armour','cloth','costume','outfit','hatmesh','helmet','accessory','equipment'})do
            if description:find(word) or (attached and owner_name:find(word))then clothing=true end
        end
        local body=label(original)==label(state.mesh)
        local face=description:find('head') or description:find('hair') or description:find('face')
        if not owned and not (attached and (clothing or face))then return end
        local key=label(original);local record=state.original_lookup[key]
        if not record then
            local visible=true;pcall(function()visible=original:IsVisible()end)
            record={mesh=original,visible=visible,tick=property(original,'VisibilityBasedAnimTickOption'),clothing=clothing and not body}
            state.originals[#state.originals+1]=record;state.original_lookup[key]=record
            M.log('original_visual='..key..' clothing='..tostring(record.clothing))
        end
        record.hidden=not (record.clothing and M.config.ShowClothing==true)
        if original:IsA('/Script/Engine.SkinnedMeshComponent')then original:SetPropertyValue('VisibilityBasedAnimTickOption',0)end
        if record.hidden then original:SetVisibility(false,false)else original:SetVisibility(record.visible,false)end
    end
    consider(state.mesh)
    local ok,message=pcall(function()
        each_object(state.pawn:K2_GetComponentsByClass(StaticFindObject('/Script/Engine.MeshComponent')),consider)
        local descendants={};state.mesh:GetChildrenComponents(true,descendants)
        each_object(descendants,function(child)consider(child,true)end)
    end)
    if not ok and not state.visibility_warned then state.visibility_warned=true;M.log('visibility_discovery_failed='..tostring(message))end
end
function M.update_attachments(state,palette)
    if not state.attachments then state.attachments={}end
    if not state.attachment_scanned or M.counter%30==1 then
        state.attachment_scanned=true
        local children={};state.mesh:GetChildrenComponents(true,children)
        each_object(children,function(child)
            local ok,err=pcall(function()
                if child==state.component or label(child:GetAttachParent())~=label(state.mesh) or property(child,'bAbsoluteLocation')==true then return end
                local socket=child:GetAttachSocketName():ToString();local lower=socket:lower()
                local side=(lower:find('left') or lower:find('_l'))and 'left' or ((lower:find('right')or lower:find('_r'))and 'right' or nil)
                if not side or not (lower:find('hand') or lower:find('weapon') or lower:find('item'))then return end
                local owner=child:GetOwner();local name=label(child):lower()..label(owner):lower()
                if not (name:find('weapon') or name:find('held') or name:find('shield') or name:find('item'))then return end
                local key=label(child);if state.attachments[key]then return end
                local p=property(child,'RelativeLocation');local scale=property(child,'RelativeScale3D')
                if p and scale then state.attachments[key]={component=child,socket=socket,side=side,location={X=p.X,Y=p.Y,Z=p.Z},scale={X=scale.X,Y=scale.Y,Z=scale.Z},absolute=property(child,'bAbsoluteScale')==true}end
            end)
            if not ok and not state.attachment_warning then state.attachment_warning=true;M.log('attachment_discovery_failed='..tostring(err))end
        end)
    end
    for _,record in pairs(state.attachments)do
        if valid(record.component)then
            local index=nil
            for i,bone in ipairs(state.model.palette)do if bone.semantic==record.side..'Hand'then index=i;break end end
            if index then
                local ok,err=pcall(function()
                    -- Relative location lives in socket space. Adjust the held visual to our retargeted hand.
                    local target=copy_pose(state.mesh,state.binding[index].name,2);local socket=copy_pose(state.mesh,record.socket,2)
                    local p=palette[index].p;local delta={p[1]-target.p[1],p[2]-target.p[2],p[3]-target.p[3]}
                    local x,y,z=Math.rotate(Math.inverse(socket.q),delta)
                    record.component:K2_SetRelativeLocation({X=record.location.X+x,Y=record.location.Y+y,Z=record.location.Z+z},false,{},true)
                    local factor=record.absolute and state.visualScale or 1
                    if state.model.poseProfile=='mechanical' or state.model.poseProfile=='carton'then
                        local source,total=0,0
                        for i,b in ipairs(state.model.palette)do
                            if b.semantic==record.side..'UpperArm' or b.semantic==record.side..'LowerArm'then
                                local d=b.direction;if d and state.binding[i].targetLength then source=source+math.sqrt(d[1]^2+d[2]^2+d[3]^2);total=total+state.binding[i].targetLength end
                            end
                        end
                        if total>1 then factor=factor*math.max(.25,math.min(1.5,source/total))end
                    end
                    record.component:SetRelativeScale3D({X=record.scale.X*factor,Y=record.scale.Y*factor,Z=record.scale.Z*factor})
                end)
                if not ok and not state.attachment_warning then state.attachment_warning=true;M.log('attachment_update_failed='..tostring(err))end
            end
        end
    end
end
function M.spawn(pawn,id)
    local key=label(pawn);M.clear(key)
    local mesh=property(pawn,"Mesh");assert(valid(mesh),"Player has no Mesh component")
    -- Mutable output buffers belong to each presentation, not to a shared cached avatar.
    local model=Reader.load(M.config.RuntimeRoot,id)
    local binding=M.bind_palette(mesh,model)
    Rig.prepare(model,binding)
    Math.prepare(model,binding)
    local class=StaticFindObject("/Script/ProceduralMeshComponent.ProceduralMeshComponent")
    assert(valid(class),"ProceduralMeshComponent is not available in this build")
    local component=pawn:AddComponentByClass(class,true,identity,false)
    assert(valid(component),"Procedural mesh component creation failed")
    local state={pawn=pawn,mesh=mesh,component=component,model=model,binding=binding,id=id,originals={},attachments={}}
    M.active[key]=state
    state.visualScale=Rig.scale(model,binding,M.config.UseSourceSize~=false)
    local original_scale=property(mesh,"RelativeScale3D")
    if original_scale then
        state.original_scale={X=original_scale.X,Y=original_scale.Y,Z=original_scale.Z}
        mesh:SetRelativeScale3D({X=original_scale.X*state.visualScale,Y=original_scale.Y*state.visualScale,Z=original_scale.Z*state.visualScale})
    end
    M.active[key]=state -- Clear this state on any error, including material/section creation.
    assert(component:K2_AttachToComponent(mesh,FName("None"),2,2,2,false),"Could not attach visual to player mesh")
    component:SetCollisionEnabled(0)
    Math.skin(model,poses(state),M.config.AvatarScale or 1)
    for index,section in ipairs(model.sections) do
        component:CreateMeshSection(index-1,section.positions,section.indices,section.normals,section.uv,{}, {},false)
        setup_material(state,index-1,section)
    end
    assert(component:GetNumSections()==#model.sections,"Procedural mesh sections were not created")
    M.prepare_faces(state)
    _G.PPM_FACE_WATCH[key]=true
    if M.config.HideOriginal~=false then M.reconcile_visibility(state) end
    M.log("avatar_loaded id="..id.." player="..key.." sections="..#model.sections)
end
function M.tick()
    if _G.PPM_NETWORK then local ok,e=pcall(_G.PPM_NETWORK.tick);if not ok then if not M.network_error_at or os.time()>=M.network_error_at then M.log('network_tick_failed='..tostring(e));M.network_error_at=os.time()+5 end end end
    if _G.PPM_MENU then local ok,err=pcall(_G.PPM_MENU.tick);if not ok then M.log("menu_tick_failed="..tostring(err));pcall(_G.PPM_MENU.shutdown);_G.PPM_MENU=nil end end
    local frame_start=os.clock()
    if M.paused or not M.config.RuntimeEnabled then return end
    M.counter=M.counter+1
    if M.counter%30==1 or M.discovery_at~=os.time() then
        M.discovery_at=os.time()
        for k,v in pairs(M.failed)do if type(v)~='number'or v<=os.time()then M.failed[k]=nil end end
        local bridge_ok,bridge=pcall(require,'network')
        local local_pawn=nil;local local_controller=nil
        for _,c in ipairs(FindAllOf("PlayerController") or {}) do
            if valid(c) then local ok,v=pcall(function()if bridge_ok then return bridge.is_local_controller(c)end;return c:IsLocalController()end);if ok and v then local_controller=c;local_pawn=local_player_pawn(c);break end end
        end
        local current_world=bridge_ok and bridge.world_key(local_controller or local_pawn)or nil
        local alive={};local active_count=0
        local pawns={};local candidates=FindAllOf("PalPlayerCharacter") or {}
        for _,candidate in ipairs(candidates)do
            if valid(local_pawn) and label(candidate)==label(local_pawn)then pawns[#pawns+1]=candidate end
        end
        for _,candidate in ipairs(candidates)do
            if not valid(local_pawn) or label(candidate)~=label(local_pawn)then pawns[#pawns+1]=candidate end
        end
        for _,pawn in ipairs(pawns) do
            if valid(pawn)and (not current_world or bridge.world_key(pawn)==current_world)then
                local key=label(pawn);alive[key]=true
                local player=property(pawn,"PlayerState");local player_id=property(player,"PlayerId")
                local is_local=valid(local_pawn) and key==label(local_pawn)
                local id=is_local and read_text(M.config.RuntimeRoot.."/local.txt") or nil
                if not is_local and type(player_id)=="number" and player_id>=0 and player_id<=2147483647 then
                    id=M.remote_selection(M.config.RuntimeRoot,player_id,player)
                end
                if id and #id~=64 then id=nil end
                if not id then M.clear(key)
                elseif active_count<(M.config.MaxAvatars or 4) then
                    active_count=active_count+1
                    local existing=M.active[key]
                    if existing and (existing.pawn~=pawn or existing.mesh~=property(pawn,"Mesh"))then M.clear(key);existing=nil end
                    if existing and M.config.HideOriginal~=false then M.reconcile_visibility(existing) end
                    if not existing or existing.id~=id then
                        local failure_key=key..":"..id
                        if not M.failed[failure_key] then
                            local ok,message=pcall(M.spawn,pawn,id)
                            if not ok then M.clear(key);M.failed[failure_key]=os.time()+5;M.log("avatar_failed: "..tostring(message)) end
                        end
                    end
                else M.clear(key) end
            end
        end
        local expired={};for key in pairs(M.active) do if not alive[key] then expired[#expired+1]=key end end
        for _,key in ipairs(expired) do M.clear(key) end
    end
    for key,state in pairs(M.active) do
        if not valid(state.pawn) or not valid(state.mesh) or not valid(state.component) then M.clear(key)
        else
            local ok,message=pcall(function()
                local phase_start=os.clock()
                local palette=poses(state)
                if not state.attachments_disabled then
                    local attached,err=pcall(M.update_attachments,state,palette)
                    if not attached then state.attachments_disabled=true;M.log('attachment_adjustment_unavailable='..tostring(err))end
                end
                local pose_end=os.clock()
                Math.skin(state.model,palette,M.config.AvatarScale or 1)
                local skin_end=os.clock()
                M.profile_pose=(M.profile_pose or 0)+(pose_end-phase_start)
                M.profile_skin=(M.profile_skin or 0)+(skin_end-pose_end)
                M.update_face(state)
                if M.config.HideOriginal~=false then
                    for _,original in ipairs(state.originals) do
                        if original.hidden and valid(original.mesh) and original.mesh:IsVisible() then original.mesh:SetVisibility(false,false) end
                    end
                end
                local submit_start=os.clock()
                for index,section in ipairs(state.model.sections) do state.component:UpdateMeshSection(index-1,section.positions,section.normals,{}, {}, {}) end
                M.profile_submit=(M.profile_submit or 0)+(os.clock()-submit_start)
            end)
            if not ok then M.clear(key);M.failed[key..":"..state.id]=os.time()+5;M.log("avatar_update_failed: "..tostring(message)) end
        end
    end
    if next(M.active) then
        M.profile_frames=(M.profile_frames or 0)+1
        M.profile_time=(M.profile_time or 0)+(os.clock()-frame_start)
        if M.profile_frames>=300 then
            M.log(string.format("renderer_frame_ms=%.3f",M.profile_time/M.profile_frames*1000))
            M.log(string.format("renderer_phase_ms pose=%.3f skin=%.3f submit=%.3f",(M.profile_pose or 0)/M.profile_frames*1000,(M.profile_skin or 0)/M.profile_frames*1000,(M.profile_submit or 0)/M.profile_frames*1000))
            M.profile_frames=0;M.profile_time=0;M.profile_pose=0;M.profile_skin=0;M.profile_submit=0
        end
    end
end
function M.toggle()
    local now=os.time();if M.last_toggle and now-M.last_toggle<1 then return end;M.last_toggle=now
    M.paused=not M.paused;if M.paused then M.clear_all() else M.failed={} end;M.log("avatars_paused="..tostring(M.paused)) end
return M
