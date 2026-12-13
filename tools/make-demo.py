"""Create an original low-poly humanoid GLB for end-to-end development."""
from pathlib import Path
import struct,sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from tools.fixture import pack
R=Path(__file__).resolve().parents[1]
# Label, parent, global joint location, visual box center and half-size.
bones=[
 ('hips',None,(0,1,0),(0,1,0),(.16,.12,.10)),
 ('spine','hips',(0,1.12,0),(0,1.22,0),(.18,.14,.10)),
 ('chest','spine',(0,1.36,0),(0,1.38,0),(.23,.10,.11)),
 ('neck','chest',(0,1.52,0),(0,1.53,0),(.06,.06,.06)),
 ('head','neck',(0,1.62,0),(0,1.72,0),(.13,.16,.12)),
 ('leftUpperArm','chest',(.26,1.43,0),(.39,1.43,0),(.15,.07,.07)),
 ('leftLowerArm','leftUpperArm',(.55,1.43,0),(.69,1.43,0),(.14,.06,.06)),
 ('leftHand','leftLowerArm',(.83,1.43,0),(.90,1.43,0),(.07,.07,.055)),
 ('rightUpperArm','chest',(-.26,1.43,0),(-.39,1.43,0),(.15,.07,.07)),
 ('rightLowerArm','rightUpperArm',(-.55,1.43,0),(-.69,1.43,0),(.14,.06,.06)),
 ('rightHand','rightLowerArm',(-.83,1.43,0),(-.90,1.43,0),(.07,.07,.055)),
 ('leftUpperLeg','hips',(.10,.90,0),(.10,.70,0),(.075,.20,.08)),
 ('leftLowerLeg','leftUpperLeg',(.10,.49,0),(.10,.29,0),(.065,.20,.07)),
 ('leftFoot','leftLowerLeg',(.10,.09,0),(.10,.06,-.055),(.075,.06,.14)),
 ('rightUpperLeg','hips',(-.10,.90,0),(-.10,.70,0),(.075,.20,.08)),
 ('rightLowerLeg','rightUpperLeg',(-.10,.49,0),(-.10,.29,0),(.065,.20,.07)),
 ('rightFoot','rightLowerLeg',(-.10,.09,0),(-.10,.06,-.055),(.075,.06,.14)),
]
names={x[0]:i for i,x in enumerate(bones)};nodes=[]
for name,parent,joint,_,_ in bones:
    origin=bones[names[parent]][2] if parent else (0,0,0)
    nodes.append({'name':name,'translation':[joint[k]-origin[k] for k in range(3)],'children':[]})
    if parent:nodes[names[parent]]['children'].append(names[name])
binary=bytearray();views=[];accessors=[]
def accessor(rows,kind,shape,ctype):
    offset=len(binary);blob=b''.join(struct.pack('<'+kind*len(row),*row) for row in rows);binary.extend(blob);binary.extend(b'\0'*((-len(binary))%4))
    views.append({'buffer':0,'byteOffset':offset,'byteLength':len(blob)});accessors.append({'bufferView':len(views)-1,'componentType':ctype,'count':len(rows),'type':shape});return len(accessors)-1
# Flat-shaded cubes with deterministic outward faces.
faces=[((1,0,0),[(1,-1,-1),(1,1,-1),(1,1,1),(1,-1,1)]),((-1,0,0),[(-1,-1,1),(-1,1,1),(-1,1,-1),(-1,-1,-1)]),
       ((0,1,0),[(-1,1,-1),(-1,1,1),(1,1,1),(1,1,-1)]),((0,-1,0),[(-1,-1,1),(-1,-1,-1),(1,-1,-1),(1,-1,1)]),
       ((0,0,1),[(-1,-1,1),(1,-1,1),(1,1,1),(-1,1,1)]),((0,0,-1),[(1,-1,-1),(-1,-1,-1),(-1,1,-1),(1,1,-1)])]
primitives=[];materials=[]
for bone,(label,parent,joint,center,extent) in enumerate(bones):
    positions=[];normals=[];indices=[]
    for normal,corners in faces:
        start=len(positions);positions.extend([[center[k]+corner[k]*extent[k] for k in range(3)] for corner in corners]);normals.extend([normal]*4)
        indices.extend([[start+i] for i in (0,1,2,0,2,3)])
    attrs={'POSITION':accessor(positions,'f','VEC3',5126),'NORMAL':accessor(normals,'f','VEC3',5126),
           'JOINTS_0':accessor([[bone,0,0,0]]*len(positions),'H','VEC4',5123),'WEIGHTS_0':accessor([[1,0,0,0]]*len(positions),'f','VEC4',5126)}
    primitives.append({'attributes':attrs,'indices':accessor(indices,'H','SCALAR',5123),'material':bone})
    color=[.16,.62,.86,1] if bone%2 else [.95,.52,.16,1]
    if label=='head':color=[.92,.85,.64,1]
    materials.append({'name':'Demo_'+label,'pbrMetallicRoughness':{'baseColorFactor':color,'metallicFactor':0,'roughnessFactor':.8}})
binds=[]
for _,_,j,_,_ in bones:binds.append([1,0,0,0,0,1,0,0,0,0,1,0,-j[0],-j[1],-j[2],1])
ibm=accessor(binds,'f','MAT4',5126)
nodes.append({'name':'DemoMesh','mesh':0,'skin':0})
g={'asset':{'version':'2.0','generator':'PalPlayerModels original demo'},'buffers':[{'byteLength':len(binary)}],'bufferViews':views,'accessors':accessors,
   'nodes':nodes,'skins':[{'joints':list(range(len(bones))),'inverseBindMatrices':ibm}],'meshes':[{'primitives':primitives}],'materials':materials,
   'scenes':[{'nodes':[0,len(nodes)-1]}],'scene':0,
   'extensions':{'VRMC_vrm':{'specVersion':'1.0','meta':{'name':'PalPlayerModels Demo','authors':['AgitationSkeleton / PalPlayerModels']},
                           'humanoid':{'humanBones':{label:{'node':i} for i,(label,*_) in enumerate(bones)}}}}}
p=R/'build/fixtures/demo-humanoid.glb';p.parent.mkdir(parents=True,exist_ok=True);p.write_bytes(pack(g,bytes(binary)));print(p)
