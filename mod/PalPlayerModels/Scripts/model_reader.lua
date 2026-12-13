-- Data-only runtime reader. Never evaluates avatar data as Lua code.
local M={}
local function check(ok,message) if not ok then error(message,0) end end
local function finite(x) return type(x)=="number" and x==x and math.abs(x)<1e8 end
function M.load(root,id)
    check(type(id)=="string" and #id==64 and not id:find("[^0-9a-f]"),"Invalid avatar identifier")
    local base=root.."/avatars/"..id
    local file=assert(io.open(base.."/model.pmr","rb"));local data=file:read(16*1024*1024+1);file:close()
    check(#data<=16*1024*1024 and (data:sub(1,8)=="PPMRT001" or data:sub(1,8)=="PPMRT002" or data:sub(1,8)=="PPMRT003" or data:sub(1,8)=="PPMRT004" or data:sub(1,8)=="PPMRT005"),"Unsupported or oversized runtime model")
    local cursor=9
    local function read(fmt)
        local values=table.pack(string.unpack(fmt,data,cursor));cursor=values[values.n];values[values.n]=nil;values.n=values.n-1
        for i=1,values.n do check(finite(values[i]),"Nonfinite model value") end
        return table.unpack(values,1,values.n)
    end
    local function label()
        local size=read("<I2");check(size<=512 and cursor+size-1<=#data,"Invalid runtime string")
        local value=data:sub(cursor,cursor+size-1);cursor=cursor+size;return value
    end
    local bones,sections,images,total=read("<I4I4I4I4")
    check(bones>0 and bones<=256 and sections>0 and sections<=32 and images<=32 and total<=20000,"Model limits exceeded")
    local model={id=id,base=base,palette={},sections={},images={}}
    if data:sub(1,8)=="PPMRT003" or data:sub(1,8)=="PPMRT004" or data:sub(1,8)=="PPMRT005" then model.side={read("<fff")} end
    model.faces={}
    if data:sub(1,8)=="PPMRT004" or data:sub(1,8)=="PPMRT005" then
        local count=read("<I4");check(count<=4,"Too many face profiles")
        for i=1,count do
            local section,variants=read("<I4I4");check(section<sections and variants<=24,"Invalid face profile")
            local face={section=section+1,variants={}}
            for j=1,variants do
                local context=label();local image=read("<I4")
                check(({neutral=true,blink=true,happy=true,angry=true,sad=true,sleep=true,pain=true,talk=true,talk2=true,blink_happy=true,blink_angry=true,blink_sad=true,blink_pain=true,blink_talk=true,talk_happy=true,talk_angry=true,talk_sad=true,talk_pain=true,blink_talk_happy=true,blink_talk_angry=true,blink_talk_sad=true,blink_talk_pain=true,halfclose=true,talk_halfclose=true,blink_talk_halfclose=true})[context] and image<images and face.variants[context]==nil,"Invalid expression image")
                face.variants[context]=image
            end
            check(face.variants.neutral~=nil,"Missing neutral expression")
            model.faces[i]=face
        end
    end
    model.poseProfile="humanoid"
    if data:sub(1,8)=="PPMRT005" then model.poseProfile=label();check(({humanoid=true,mechanical=true,carton=true})[model.poseProfile],"Unknown pose profile") end
    for i=1,bones do
        local bone={semantic=label(),source=label()}
        if data:sub(1,8)~="PPMRT001" then bone.child=label();bone.direction={read("<fff")} end
        if data:sub(1,8)=="PPMRT005" then
            bone.parent=read("<I2");bone.origin={read("<fff")}
            check((bone.parent==65535 or bone.parent<bones) and bone.parent~=i-1,"Invalid source parent")
        end
        model.palette[i]=bone
    end
    for i=1,images do
        local path=label();check(path:match("^images/%d+%.png$") or path:match("^images/%d+%.jpg$"),"Unsafe texture path")
        model.images[i]=base.."/"..path
    end
    local counted=0;triangles=0
    for si=1,sections do
        local count,indices,texture,red,green,blue,alpha=read("<I4I4i4ffff")
        counted=counted+count;triangles=triangles+indices
        check(count>0 and counted<=total and indices%3==0 and triangles<=600000 and texture>=-1 and texture<images,"Invalid section")
        local section={count=count,vertices={},indices={},texture=texture,color={R=red,G=green,B=blue,A=alpha},uv={},positions={},normals={}}
        for vi=1,count do
            local bi={read("<I2I2I2I2")};local weights={read("<ffff")};local offsets={};local normals={};local sum=0
            for j=1,4 do check(bi[j]<bones and weights[j]>=0 and weights[j]<=1.001,"Invalid skin influence");sum=sum+weights[j] end
            check(math.abs(sum-1)<.01,"Unnormalized skin weights")
            for j=1,4 do offsets[j]={read("<fff")} end
            for j=1,4 do normals[j]={read("<fff")} end
            local u,v=read("<ff");section.uv[vi]={X=u,Y=v}
            section.vertices[vi]={bones=bi,weights=weights,offsets=offsets,normals=normals}
            section.positions[vi]={X=0,Y=0,Z=0};section.normals[vi]={X=0,Y=0,Z=1}
        end
        for i=1,indices do local index=read("<I4");check(index<count,"Invalid triangle index");section.indices[i]=index end
        model.sections[si]=section
    end
    check(counted==total and cursor==#data+1,"Runtime model count/length mismatch")
    return model
end
return M
