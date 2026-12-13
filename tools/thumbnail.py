"""Offline textured three-quarter character portrait; no engine/editor required."""
from pathlib import Path
import io,math,struct,sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import numpy as np
from PIL import Image
from palmodels.importer import convert
from palmodels.transforms import globals_for,mul,point,direction,IDENTITY

def render(source,output,*,width=240,height=320,transparent=False,relaxed_pose=False,face_context=None):
    assets,a=convert(source.read_bytes());geometry=assets['geometry.bin'];world,parents=globals_for(a['nodes']);humanoid=a['humanoid']
    if face_context:
        profiles=a.get('sourceProfile',{}).get('faceOverlays') or []
        if isinstance(profiles,dict):profiles=[profiles]
        for profile in profiles:
            image=profile['variants'].get(face_context,profile['variants']['neutral']);a['textures'].append({'source':image});a['materials'][profile['material']]['pbrMetallicRoughness']['baseColorTexture']={'index':len(a['textures'])-1}
    arm_nodes={humanoid[k]:(-1 if k.startswith('left') else 1) for k in ('leftUpperArm','rightUpperArm') if k in humanoid}
    arm_angles={node:sign*math.radians(60) for node,sign in arm_nodes.items()}
    if relaxed_pose:
        for side in ('left','right'):
            upper=humanoid.get(side+'UpperArm');lower=humanoid.get(side+'LowerArm')
            if upper is None or lower is None:continue
            start=point(world[upper],[0,0,0]);end=point(world[lower],[0,0,0]);dx,dy=end[0]-start[0],end[1]-start[1]
            if dx*dx+dy*dy>1e-8:
                desired=math.radians(-65 if dx>=0 else -115)
                arm_angles[upper]=desired-math.atan2(dy,dx)
    def pose(joint,v):
        node=joint
        while node not in arm_nodes and node in parents:node=parents[node]
        if node not in arm_nodes:return v
        pivot=point(world[node],[0,0,0]);angle=arm_angles[node];c,s=math.cos(angle),math.sin(angle)
        x,y=v[0]-pivot[0],v[1]-pivot[1]
        return [pivot[0]+c*x-s*y,pivot[1]+s*x+c*y,v[2]]
    def rows(d):
        kind={'float32':'f','uint16':'H','uint32':'I'}[d['component']];w=d['width'];stride=struct.calcsize('<'+kind*w)
        return np.array([struct.unpack_from('<'+kind*w,geometry,d['offset']+i*stride) for i in range(d['count'])])
    parts=[]
    for instance in a['instances']:
        prim=a['primitives'][instance['primitive']];attrs=prim['attributes'];p=rows(attrs['POSITION']);skin=a['skins'][instance['skin']]
        js=rows(attrs['JOINTS_0']).astype(int);ws=rows(attrs['WEIGHTS_0']);ib=rows(skin['inverseBindMatrices']) if 'inverseBindMatrices' in skin else [IDENTITY]*len(skin['joints'])
        transforms=[mul(world[j],list(ib[i])) for i,j in enumerate(skin['joints'])];positions=[];normals=[]
        for v,joints,weights in zip(p,js,ws):positions.append([sum(pose(skin['joints'][j],point(transforms[j],v))[k]*w for j,w in zip(joints,weights) if w>0) for k in range(3)])
        if 'NORMAL'in attrs:
            for n,joints,weights in zip(rows(attrs['NORMAL']),js,ws):
                total=np.zeros(3)
                for j,w in zip(joints,weights):
                    if w>0:
                        v=np.array(direction(transforms[j],n));total+=w*(np.array(pose(skin['joints'][j],v))-np.array(pose(skin['joints'][j],[0,0,0])))
                normals.append(total/max(np.linalg.norm(total),1e-12))
        material=a['materials'][prim['material']] if 'material' in prim else {};pbr=material.get('pbrMetallicRoughness',{});color=np.array(pbr.get('baseColorFactor',[1,1,1,1])[:3],dtype=float);texture=None
        if 'baseColorTexture' in pbr:
            image=a['images'][a['textures'][pbr['baseColorTexture']['index']]['source']];texture=np.array(Image.open(io.BytesIO(assets[image['path']])).convert('RGB'))/255
        parts.append((np.array(positions),rows(prim['indices']).astype(int).reshape(-1,3),rows(attrs['TEXCOORD_0']) if 'TEXCOORD_0' in attrs else np.zeros((len(p),2)),color,texture,np.array(normals) if normals else None))
    return render_parts(parts,output,width=width,height=height,transparent=transparent,flip=a['sourceType']=='vrm0')

def render_parts(parts,output,*,width=240,height=320,transparent=False,flip=False,viewport=None):
    angle=math.radians(22);c,s=math.cos(angle),math.sin(angle)
    rotation=np.array([[c,0,-s],[0,1,0],[s,0,c]])
    if flip:rotation=np.diag([-1,1,-1])@rotation
    allp=np.concatenate([p@rotation for p,*_ in parts]);lo=allp.min(axis=0);hi=allp.max(axis=0)
    if viewport is not None:lo,hi=viewport
    scale=min(width*.875/max(hi[0]-lo[0],.01),height*.90625/max(hi[1]-lo[1],.01));center=(lo+hi)/2
    canvas=np.zeros((height,width,3),dtype=float);canvas[:]=[.055,.075,.11];depth=np.full((height,width),-np.inf)
    for part in parts:
        p,tri,uv,color,texture=part[:5];normals=part[5]if len(part)>5 else None
        if normals is None:
            normals=np.zeros_like(p);unique=tri[np.unique(np.sort(tri,axis=1),axis=0,return_index=True)[1]];ns=np.cross(p[unique[:,1]]-p[unique[:,0]],p[unique[:,2]]-p[unique[:,0]])
            for k in range(3):np.add.at(normals,unique[:,k],ns)
            normals/=np.maximum(np.linalg.norm(normals,axis=1,keepdims=True),1e-12)
        normals=normals@rotation
        p=p@rotation;screen=np.stack([(p[:,0]-center[0])*scale+width/2,height/2-(p[:,1]-center[1])*scale],axis=1)
        for face in tri:
            xy=screen[face];v=p[face];minimum=np.maximum(np.floor(xy.min(axis=0)).astype(int),[0,0]);maximum=np.minimum(np.ceil(xy.max(axis=0)).astype(int),[width-1,height-1])
            if np.any(maximum<minimum):continue
            x,y=np.meshgrid(np.arange(minimum[0],maximum[0]+1)+.5,np.arange(minimum[1],maximum[1]+1)+.5);den=(xy[1,1]-xy[2,1])*(xy[0,0]-xy[2,0])+(xy[2,0]-xy[1,0])*(xy[0,1]-xy[2,1])
            if abs(den)<1e-10:continue
            b0=((xy[1,1]-xy[2,1])*(x-xy[2,0])+(xy[2,0]-xy[1,0])*(y-xy[2,1]))/den;b1=((xy[2,1]-xy[0,1])*(x-xy[2,0])+(xy[0,0]-xy[2,0])*(y-xy[2,1]))/den;b2=1-b0-b1;z=b0*v[0,2]+b1*v[1,2]+b2*v[2,2]
            ys=slice(minimum[1],maximum[1]+1);xs=slice(minimum[0],maximum[0]+1);visible=(b0>=0)&(b1>=0)&(b2>=0)&(z>depth[ys,xs])
            if not visible.any():continue
            shade=np.broadcast_to(color,(*x.shape,3)).copy()
            if texture is not None:
                t=b0[...,None]*uv[face[0]]+b1[...,None]*uv[face[1]]+b2[...,None]*uv[face[2]];h,w=texture.shape[:2];tx=np.clip(t[...,0]*w-.5,0,w-1);ty=np.clip(t[...,1]*h-.5,0,h-1);x0=np.floor(tx).astype(int);y0=np.floor(ty).astype(int);x1=np.minimum(x0+1,w-1);y1=np.minimum(y0+1,h-1);fx=(tx-x0)[...,None];fy=(ty-y0)[...,None];shade*=((texture[y0,x0]*(1-fx)+texture[y0,x1]*fx)*(1-fy)+(texture[y1,x0]*(1-fx)+texture[y1,x1]*fx)*fy)
            normal=b0[...,None]*normals[face[0]]+b1[...,None]*normals[face[1]]+b2[...,None]*normals[face[2]];normal/=np.maximum(np.linalg.norm(normal,axis=-1,keepdims=True),1e-12);light=.65+.35*np.abs(normal@np.array([-.3,.5,.8124]));shade=np.clip(shade*light[...,None],0,1)
            canvas[ys,xs][visible]=shade[visible];depth[ys,xs][visible]=z[visible]
    output.parent.mkdir(parents=True,exist_ok=True);temporary=output.with_suffix('.tmp')
    pixels=(canvas*255).astype('uint8')
    if transparent:pixels=np.dstack((pixels,np.isfinite(depth).astype('uint8')*255))
    Image.fromarray(pixels).save(temporary,format='PNG');temporary.replace(output)
