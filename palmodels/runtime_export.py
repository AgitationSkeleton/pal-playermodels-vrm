"""Prepare a bounded binary avatar for the reflected procedural-mesh renderer."""
from pathlib import Path
import hashlib,json,math,struct
from .importer import convert,require,MAX_SOURCE
from .transforms import IDENTITY,mul,point,direction,globals_for,unreal
MAX_RUNTIME_VERTICES=20_000
MAX_RUNTIME_SECTIONS=32
MAX_RUNTIME_BYTES=16*1024*1024
CHILDREN={'hips':['spine','chest','neck'],'spine':['chest'],'chest':['upperChest','neck'],'upperChest':['neck'],'neck':['head']}
for side in ('left','right'):
    for finger in ('Thumb','Index','Middle','Ring','Little'):
        parts=['Metacarpal','Proximal','Distal'] if finger=='Thumb' else ['Proximal','Intermediate','Distal']
        for first,second in zip(parts,parts[1:]):CHILDREN[side+finger+first]=[side+finger+second]
    for parent,child in [('Shoulder','UpperArm'),('UpperArm','LowerArm'),('LowerArm','Hand'),('UpperLeg','LowerLeg'),('LowerLeg','Foot'),('Foot','Toes'),('Hand','MiddleProximal')]:CHILDREN[side+parent]=[side+child]


def export_runtime(source:Path,root:Path,*,select=False,allow_sharing=False):
    require(source.suffix.lower() in ('.glb','.vrm'),'Runtime export accepts self-contained GLB/VRM')
    require(source.stat().st_size<=MAX_SOURCE,'Source too large')
    raw=source.read_bytes();assets,a=convert(raw)
    require(a['counts']['vertices']<=MAX_RUNTIME_VERTICES,'Procedural preview is capped at 20k vertices; decimate first')
    require(len(a['instances'])<=512,'Too many source mesh instances')
    geometry=assets['geometry.bin'];globals_,parents=globals_for(a['nodes'])
    vrm0=a['sourceType']=='vrm0';semantic={n:label for label,n in a['humanoid'].items() if label not in ('leftEye','rightEye','jaw')}
    if vrm0:
        semantic={node:label.replace('ThumbProximal','ThumbMetacarpal').replace('ThumbIntermediate','ThumbProximal') for node,label in semantic.items()}
    palette=[];palette_index={}
    rigid_bones=a.get('sourceProfile',{}).get('rigidBones',{})
    require(isinstance(rigid_bones,dict),'Invalid rigid-bone profile')
    thickness=a.get('sourceProfile',{}).get('boneThickness',{})
    require(isinstance(thickness,dict),'Invalid bone thickness profile')
    for name,value in thickness.items():require(isinstance(name,str) and type(value) in (int,float) and math.isfinite(value) and .1<=value<=3,'Invalid bone thickness scale')
    for name,value in rigid_bones.items():require(isinstance(name,str) and type(value) in (int,float) and math.isfinite(value) and .1<=value<=3,'Invalid rigid-bone shape scale')
    semantic_nodes={label:node for node,label in semantic.items()}
    origins=a.get('sourceProfile',{}).get('boneOrigins',{})
    require(isinstance(origins,dict) and len(origins)<=64,'Invalid source bone origins')
    for label,value in origins.items():
        require(label in semantic_nodes and isinstance(value,list) and len(value)==3 and all(type(v) in (int,float) and math.isfinite(v) and abs(v)<=100 for v in value),'Invalid source bone origin')
    def origin_for(node):
        if semantic.get(node) in origins:return origins[semantic[node]]
        if semantic.get(node)=='hips' and a.get('sourceProfile',{}).get('hipsOrigin')=='upperLegMidpoint' and all(k in semantic_nodes for k in ('leftUpperLeg','rightUpperLeg')):
            left=point(globals_[semantic_nodes['leftUpperLeg']],[0,0,0]);right=point(globals_[semantic_nodes['rightUpperLeg']],[0,0,0])
            return [(left[k]+right[k])/2 for k in range(3)]
        return point(globals_[node],[0,0,0])
    remap=a.get("sourceProfile",{}).get("influenceRemap",{})
    require(isinstance(remap,dict) and all(k in semantic_nodes and v in semantic_nodes for k,v in remap.items()),"Invalid influence remapping")
    regions=a.get("sourceProfile",{}).get("rigidRegions",[])
    require(isinstance(regions,list) and len(regions)<=32,"Invalid rigid regions")
    for region in regions:
        require(isinstance(region,dict) and region.get("anchor") in semantic_nodes and isinstance(region.get("material"),str),"Invalid rigid region anchor/material")
        for key in ("min","max"):
            v=region.get(key);require(isinstance(v,list) and len(v)==3 and all(type(x) in (int,float) and math.isfinite(x) and abs(x)<=1000 for x in v),"Invalid rigid region bounds")
        require(all(region["min"][k]<=region["max"][k]for k in range(3)),"Reversed rigid region bounds")
    def anchor(joint):
        node=joint
        while node not in semantic and node in parents:node=parents[node]
        if node not in semantic:node=joint
        if semantic.get(node) in remap:node=semantic_nodes[remap[semantic[node]]]
        if node not in palette_index:
            palette_index[node]=len(palette);palette.append((semantic.get(node,''),a['nodes'][node].get('name',''),node))
        return palette_index[node],node
    def rows(desc):
        kind={'float32':'f','uint16':'H','uint32':'I'}[desc['component']];width=desc['width'];stride=struct.calcsize('<'+kind*width)
        return [struct.unpack_from('<'+kind*width,geometry,desc['offset']+i*stride) for i in range(desc['count'])]
    records=[];total=0
    for inst in a['instances']:
        primitive=a['primitives'][inst['primitive']];attrs=primitive['attributes'];skin=a['skins'][inst['skin']]
        positions=rows(attrs['POSITION']);joints=rows(attrs['JOINTS_0']);weights=rows(attrs['WEIGHTS_0'])
        normals=rows(attrs['NORMAL']) if 'NORMAL' in attrs else None
        uv=rows(attrs['TEXCOORD_0']) if 'TEXCOORD_0' in attrs else [(0,0)]*len(positions)
        indices=[x[0] for x in rows(primitive['indices'])]
        if normals is None:
            ns=[[0.,0.,0.] for _ in positions]
            for i in range(0,len(indices),3):
                ia,ib,ic=indices[i:i+3];p,q,t=[positions[j] for j in (ia,ib,ic)]
                u=[q[k]-p[k] for k in range(3)];v=[t[k]-p[k] for k in range(3)]
                n=[u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0]]
                for j in (ia,ib,ic):ns[j]=[ns[j][k]+n[k] for k in range(3)]
            normals=[]
            for n in ns:
                size=math.sqrt(sum(x*x for x in n));normals.append([x/size for x in n] if size>1e-12 else [0,0,1])
        binds=rows(skin['inverseBindMatrices']) if 'inverseBindMatrices' in skin else [IDENTITY]*len(skin['joints'])
        transforms=[mul(globals_[j],list(binds[i])) for i,j in enumerate(skin['joints'])]
        material_name=a['materials'][primitive['material']].get('name','') if 'material' in primitive else ''
        rules=[r for r in regions if r['material']==material_name]
        blob=bytearray()
        for vi,p in enumerate(positions):
            bone_indices=[];offsets=[];ns=[]
            for influence,ji in enumerate(joints[vi]):
                if weights[vi][influence]<=1e-8:
                    bone_indices.append(0);offsets.extend([0,0,0]);ns.extend([0,0,1]);continue
                node=skin['joints'][ji];bind=point(transforms[ji],p)
                for rule in rules:
                    if all(rule['min'][k]<=bind[k]<=rule['max'][k]for k in range(3)):
                        node=semantic_nodes[rule['anchor']];break
                pi,an=anchor(node)
                bone_indices.append(pi)
                bind=point(transforms[ji],p);origin=origin_for(an)
                shape_scale=rigid_bones.get(semantic.get(an),1)
                vector=[(bind[k]-origin[k])*shape_scale for k in range(3)]
                normal=direction(transforms[ji],normals[vi]);width=thickness.get(semantic.get(an),1)
                if width!=1:
                    children=a['nodes'][an].get('children',[])
                    child=next((c for c in children if sum((point(globals_[c],[0,0,0])[k]-origin[k])**2 for k in range(3))>1e-6),None)
                    endpoint=point(globals_[child],[0,0,0]) if child is not None else origin
                    axis=[endpoint[k]-origin[k] for k in range(3)];length=math.sqrt(sum(x*x for x in axis))
                    if length>.001:
                        axis=[x/length for x in axis];dot=sum(vector[k]*axis[k] for k in range(3));ndot=sum(normal[k]*axis[k] for k in range(3))
                        vector=[axis[k]*dot+(vector[k]-axis[k]*dot)*width for k in range(3)]
                        normal=[axis[k]*ndot+(normal[k]-axis[k]*ndot)/width for k in range(3)]
                offsets.extend(unreal(vector,vrm0))
                ns.extend(unreal(normal,vrm0,1))
            blob.extend(struct.pack('<4H4f12f12f2f',*bone_indices,*weights[vi],*offsets,*ns,*uv[vi]))
        total+=len(positions);require(total<=MAX_RUNTIME_VERTICES,'Instanced vertex count exceeds runtime budget')
        # glTF CCW + mirrored basis becomes Unreal clockwise front faces. Keep index order.
        # Duplicate back faces only for explicitly double-sided imported materials.
        triangles=[]
        for i in range(0,len(indices),3):triangles.extend([indices[i],indices[i+1],indices[i+2]])
        material=a['materials'][primitive['material']] if 'material' in primitive else {}
        pbr=material.get('pbrMetallicRoughness',{});factor=pbr.get('baseColorFactor',[1,1,1,1])
        texture=-1
        if 'baseColorTexture' in pbr:texture=a['textures'][pbr['baseColorTexture']['index']]['source']
        if material.get('doubleSided',False):
            triangles += [x for i in range(0,len(triangles),3) for x in (triangles[i],triangles[i+2],triangles[i+1])]
        require(len(triangles)<=600_000,'Runtime triangle budget exceeded')
        records.append((len(positions),triangles,texture,factor,bytes(blob)))
    # Each section incurs a reflected engine call; merge equal materials after skin preprocessing.
    merged={}
    for count,indices,texture,color,blob in records:
        key=(texture,tuple(color))
        if key not in merged:merged[key]=[0,[],texture,color,bytearray()]
        target=merged[key];base=target[0];target[0]+=count
        target[1].extend(i+base for i in indices);target[4].extend(blob)
    records=list(merged.values())
    require(len(records)<=MAX_RUNTIME_SECTIONS,'Too many merged runtime sections')
    require(0<len(palette)<=256,'Runtime bone palette too large')
    require(len(a['images'])<=32,'Too many runtime textures')
    side=[1,0,0]
    if 'leftUpperArm' in semantic_nodes and 'rightUpperArm' in semantic_nodes:
        left=point(globals_[semantic_nodes['leftUpperArm']],[0,0,0]);right=point(globals_[semantic_nodes['rightUpperArm']],[0,0,0])
        side=unreal([left[k]-right[k] for k in range(3)],vrm0)
    out=bytearray(b'PPMRT005'+struct.pack('<4I3f',len(palette),len(records),len(a['images']),total,*side))
    def string(s):
        b=s.encode('utf-8');require(len(b)<=512,'Runtime label too long');return struct.pack('<H',len(b))+b
    face=a.get('sourceProfile',{}).get('faceOverlays')
    profiles=(face if isinstance(face,list) else [face]) if face else []
    out.extend(struct.pack('<I',len(profiles)))
    for face in profiles:
        material=a['materials'][face['material']];texture_index=material.get('pbrMetallicRoughness',{}).get('baseColorTexture',{}).get('index')
        source_image=a['textures'][texture_index]['source'] if texture_index is not None else -1
        matching=[i for i,record in enumerate(records) if record[2]==source_image]
        require(len(matching)==1,'Face overlay section is ambiguous')
        out.extend(struct.pack('<II',matching[0],len(face['variants'])))
        for name,image in sorted(face['variants'].items()):out.extend(string(name)+struct.pack('<I',image))

    profile=a.get('sourceProfile',{}).get('poseProfile','humanoid')
    require(profile in ('humanoid','mechanical','carton'),'Unknown pose profile')
    out.extend(string(profile))
    for label,name,node in palette:
        origin=origin_for(node)
        child_label=''
        for candidate in ([] if label in rigid_bones else CHILDREN.get(label,[])):
            if candidate in semantic_nodes:
                endpoint=point(globals_[semantic_nodes[candidate]],[0,0,0])
                if sum((endpoint[k]-origin[k])**2 for k in range(3))>=1e-6:
                    child_label=candidate;break
        endpoint=point(globals_[semantic_nodes[child_label]],[0,0,0]) if child_label else origin
        vector=unreal([endpoint[k]-origin[k] for k in range(3)],vrm0)
        parent=parents.get(node)
        while parent is not None and parent not in palette_index:parent=parents.get(parent)
        out.extend(string(label)+string(name)+string(child_label)+struct.pack('<3f',*vector))
        out.extend(struct.pack('<H3f',palette_index[parent] if parent is not None else 65535,*unreal(origin,vrm0)))
    for image in a['images']:out.extend(string(image['path']))
    for count,indices,texture,color,blob in records:
        out.extend(struct.pack('<IIi4f',count,len(indices),texture,*color));out.extend(blob)
        out.extend(struct.pack('<'+'I'*len(indices),*indices))
    require(len(out)<=MAX_RUNTIME_BYTES,'Runtime avatar exceeds policy')
    identity=hashlib.sha256(out)
    for name,data in sorted(assets.items()):
        if name.startswith('images/'):identity.update(name.encode('utf-8')+b'\0'+hashlib.sha256(data).digest())
    identifier=identity.hexdigest();directory=root/'avatars'/identifier;directory.mkdir(parents=True,exist_ok=True)
    (directory/'model.pmr').write_bytes(out)
    for name,data in assets.items():
        if name.startswith('images/'):
            p=directory/name;p.parent.mkdir(exist_ok=True);p.write_bytes(data)
    report={'id':identifier,'sourceSha256':hashlib.sha256(raw).hexdigest(),'vertices':total,'sections':len(records),'palette':len(palette),
            'modelSha256':hashlib.sha256(out).hexdigest(),'bytes':len(out),'rendering':'experimental-cpu-procedural','sourceType':a['sourceType'],
            'allowSharing':bool(allow_sharing),
            'textureFiles':{name:hashlib.sha256(data).hexdigest() for name,data in assets.items() if name.startswith('images/')}}
    (directory/'metadata.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
    if select:(root/'local.txt').write_text(identifier+'\n',encoding='ascii')
    return report
