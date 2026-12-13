import hashlib,json,struct,tempfile,unittest
from pathlib import Path
from palmodels.runtime_export import export_runtime
from palmodels.importer import ImportFailure
from palmodels.transforms import IDENTITY,mul,point,trs,direction,unreal,globals_for
from tools.fixture import model,pack
R=Path(__file__).resolve().parents[1]
class RuntimeExportTests(unittest.TestCase):
    def export_fixture(self,g,b):
        parent=R/'build/tests';parent.mkdir(parents=True,exist_ok=True)
        folder=tempfile.TemporaryDirectory(dir=parent);self.addCleanup(folder.cleanup)
        root=Path(folder.name);source=root/'fixture.glb';source.write_bytes(pack(g,b))
        result=export_runtime(source,root/'runtime')
        return (root/'runtime/avatars'/result['id']/'model.pmr').read_bytes()
    def first_palette(self,raw):
        offset=40+2+len('humanoid') # revision 005 header, zero faces and pose profile
        values=[]
        for _ in range(3):
            size=struct.unpack_from('<H',raw,offset)[0];offset+=2;values.append(raw[offset:offset+size].decode());offset+=size
        return values
    def test_missing_material_colour_defaults_to_white(self):
        g,b=model();raw=self.export_fixture(g,b);offset=40+2+len('humanoid')
        for _ in range(3):
            size=struct.unpack_from('<H',raw,offset)[0];offset+=2+size
        offset+=12+14
        self.assertEqual(struct.unpack_from('<4f',raw,offset+12),(1,1,1,1))
    def test_pose_profile_is_checked_and_serialized(self):
        g,b=model();g['extras']={'palPlayerModels':{'poseProfile':'mechanical'}}
        raw=self.export_fixture(g,b);size=struct.unpack_from('<H',raw,40)[0]
        self.assertEqual(raw[42:42+size],b'mechanical')
        g['extras']['palPlayerModels']['poseProfile']='unknown'
        with self.assertRaises(ImportFailure):self.export_fixture(g,b)
    def test_coincident_hips_child_is_skipped(self):
        g,b=model();g['nodes'].append({'name':'chest','translation':[0,1,0]})
        g['extras']={'palPlayerModels':{'humanoid':{'hips':0,'spine':1,'chest':2}}}
        self.assertEqual(self.first_palette(self.export_fixture(g,b))[2],'chest')
    def test_rigid_hip_profile_does_not_stretch(self):
        g,b=model();g['nodes'].append({'name':'chest','translation':[0,1,0]})
        g['extras']={'palPlayerModels':{'humanoid':{'hips':0,'chest':2},'rigidBones':{'hips':.85}}}
        self.assertEqual(self.first_palette(self.export_fixture(g,b))[2],'')
    def test_invalid_rigid_profile_is_rejected(self):
        g,b=model();g['extras']={'palPlayerModels':{'rigidBones':{'hips':1000}}}
        with self.assertRaises(ImportFailure):self.export_fixture(g,b)
    def test_invalid_source_origin_is_rejected(self):
        for origin in ([0,'invalid',0],[0,0], [1001,0,0]):
            g,b=model();g['extras']={'palPlayerModels':{'humanoid':{'hips':0},'boneOrigins':{'hips':origin}}}
            with self.assertRaises(ImportFailure):self.export_fixture(g,b)
    def test_source_origin_changes_offsets_not_source_geometry(self):
        g,b=model();g['extras']={'palPlayerModels':{'humanoid':{'hips':0}}};baseline=self.export_fixture(g,b)
        g['extras']['palPlayerModels']['boneOrigins']={'hips':[0,.1,0]}
        changed=self.export_fixture(g,b)
        self.assertNotEqual(baseline,changed)
        self.assertEqual(b,model()[1])
    def test_unknown_face_expression_is_rejected(self):
        g,b=model();g['materials']=[{}];g['meshes'][0]['primitives'][0]['material']=0
        g['extras']={'palPlayerModels':{'faceOverlays':{'material':0,'variants':{'neutral':0,'untrusted':0}}}}
        with self.assertRaises(ImportFailure):self.export_fixture(g,b)

    def test_rigid_attachment_region_selects_anchor_and_rejects_bad_bounds(self):
        g,b=model();g['nodes'].append({'name':'chest','translation':[0,1,0]});g['materials']=[{'name':'Prop'}];g['meshes'][0]['primitives'][0]['material']=0
        profile={'humanoid':{'hips':0,'chest':2},'rigidRegions':[{'material':'Prop','anchor':'chest','min':[-2,-2,-2],'max':[2,2,2]}]};g['extras']={'palPlayerModels':profile}
        self.assertEqual(self.first_palette(self.export_fixture(g,b))[0],'chest')
        profile['rigidRegions'][0]['max']=[-3,-3,-3]
        with self.assertRaises(ImportFailure):self.export_fixture(g,b)
    def test_influence_remap_rejects_unknown_semantics(self):
        g,b=model();g['extras']={'palPlayerModels':{'humanoid':{'hips':0},'influenceRemap':{'hips':'untrusted'}}}
        with self.assertRaises(ImportFailure):self.export_fixture(g,b)

    def test_hierarchy_and_quaternion(self):
        root=trs({'translation':[1,2,3]});child=trs({'translation':[0,1,0]})
        self.assertEqual(point(mul(root,child),[0,0,0]),[1,3,3])
        q=trs({'rotation':[0,0,2**-.5,2**-.5]})
        p=point(q,[1,0,0]);self.assertAlmostEqual(p[0],0,places=6);self.assertAlmostEqual(p[1],1,places=6)
    def test_nonuniform_normal(self):
        m=trs({'scale':[2,1,1]});n=direction(m,[1,1,0]);self.assertAlmostEqual(n[1]/n[0],2)
    def test_unreal_basis(self):
        self.assertEqual(unreal([1,2,3]),[-300,100,200]);self.assertEqual(unreal([1,2,3],True),[300,-100,200])
    def test_runtime_determinism_and_id(self):
        parent=R/'build/tests';parent.mkdir(parents=True,exist_ok=True)
        with tempfile.TemporaryDirectory(dir=parent) as folder:
            root=Path(folder);source=root/'triangle.glb';source.write_bytes(pack(*model()))
            a=export_runtime(source,root/'runtime',select=True);b=export_runtime(source,root/'runtime')
            self.assertEqual(a,b);self.assertEqual((root/'runtime/local.txt').read_text().strip(),a['id'])
            raw=(root/'runtime/avatars'/a['id']/'model.pmr').read_bytes()
            self.assertEqual(raw[:8],b'PPMRT005');self.assertEqual(struct.unpack_from('<4I',raw,8),(1,1,0,3))
            self.assertEqual(hashlib.sha256(raw).hexdigest(),a['modelSha256'])
    def test_duplicate_instances_count_toward_runtime_budget(self):
        g,b=model();g['nodes'] += [{'mesh':0,'skin':0} for _ in range(513)]
        parent=R/'build/tests';parent.mkdir(parents=True,exist_ok=True)
        with tempfile.TemporaryDirectory(dir=parent) as folder:
            root=Path(folder);source=root/'bad.glb';source.write_bytes(pack(g,b))
            with self.assertRaises(ImportFailure):export_runtime(source,root/'runtime')
    def test_texture_bytes_are_part_of_identity(self):
        # Bounded header-only images are copied; full decoding is performed by the game renderer.
        g,b=model();image=b'\x89PNG\r\n\x1a\n'+struct.pack('>I',13)+b'IHDR'+struct.pack('>II',1,1)+b'\x08\x06\0\0\0'+b'\0'*4
        g['bufferViews'].append({'buffer':0,'byteOffset':len(b),'byteLength':len(image)})
        g['images']=[{'bufferView':len(g['bufferViews'])-1,'mimeType':'image/png'}]
        g['buffers'][0]['byteLength']=len(b)+len(image)
        parent=R/'build/tests';parent.mkdir(parents=True,exist_ok=True)
        with tempfile.TemporaryDirectory(dir=parent) as folder:
            root=Path(folder);source=root/'a.glb';source.write_bytes(pack(g,b+image));a=export_runtime(source,root/'runtime')
            image=image[:-1]+b'1';source.write_bytes(pack(g,b+image));other=export_runtime(source,root/'runtime')
            self.assertNotEqual(a['id'],other['id']);self.assertEqual(a['modelSha256'],other['modelSha256'])
if __name__=='__main__':unittest.main()
