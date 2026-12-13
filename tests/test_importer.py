import copy,hashlib,json,math,struct,tempfile,unittest,zipfile
from pathlib import Path
from palmodels.importer import Document,ImportFailure,convert,write_package
from tools.fixture import model,pack

ROOT=Path(__file__).resolve().parents[1]

class ImporterTests(unittest.TestCase):
    def setUp(self):self.g,self.b=model()
    def raw(self):return pack(self.g,self.b)
    def reject(self):
        with self.assertRaises(ImportFailure):convert(self.raw())
    def test_geometry_and_weights(self):
        assets,a=convert(self.raw());self.assertEqual(a['counts'],{'vertices':3,'triangles':1,'bones':1})
        desc=a['primitives'][0]['attributes']['WEIGHTS_0']
        self.assertEqual(struct.unpack_from('<4f',assets['geometry.bin'],desc['offset']),(1,0,0,0))
    def test_interleaved_vertices(self):
        # Repack only positions with 16-byte stride; offsets of remaining views move by 12.
        rows=[[-.3,0,0],[.3,0,0],[0,1,0]]
        data=b''.join(struct.pack('<4f',*row,123) for row in rows)
        self.b=data+self.b[36:]
        self.g['bufferViews'][0]['byteLength']=48;self.g['bufferViews'][0]['byteStride']=16
        for view in self.g['bufferViews'][1:]:view['byteOffset']+=12
        self.g['buffers'][0]['byteLength']=len(self.b)
        assets,a=convert(self.raw());desc=a['primitives'][0]['attributes']['POSITION']
        actual=struct.unpack_from('<9f',assets['geometry.bin'],desc['offset'])
        self.assertAlmostEqual(actual[0],-.3,places=6);self.assertEqual(actual[7],1)
    def test_normalized_byte_weights(self):
        offset=self.g['bufferViews'][2]['byteOffset']
        b=bytearray(self.b);b[offset:offset+12]=bytes([255,0,0,0]*3);self.b=bytes(b)
        self.g['bufferViews'][2]['byteLength']=12
        self.g['accessors'][2].update(componentType=5121,normalized=True)
        assets,a=convert(self.raw());desc=a['primitives'][0]['attributes']['WEIGHTS_0']
        self.assertEqual(struct.unpack_from('<4f',assets['geometry.bin'],desc['offset']),(1,0,0,0))
    def test_malformed_metadata_cli_error(self):
        self.g['skins']=[{'joints':[[]]}]
        parent=ROOT/'build/tests';parent.mkdir(parents=True,exist_ok=True)
        with tempfile.TemporaryDirectory(dir=parent) as folder:
            source=Path(folder)/'malformed.glb';source.write_bytes(self.raw())
            with self.assertRaises(ImportFailure):write_package(source,Path(folder)/'out.ppm')
    def test_uri_image_not_fetched(self):
        self.g['images']=[{'uri':'../../secret.png'}];self.reject()
    def test_wrong_magic(self):
        with self.assertRaises(ImportFailure):Document(b'nope'+self.raw()[4:])
    def test_truncated_file(self):
        with self.assertRaises(ImportFailure):Document(self.raw()[:-1])
    def test_chunk_exceeds_file(self):
        data=bytearray(self.raw());struct.pack_into('<I',data,12,0xfffffff0)
        with self.assertRaises(ImportFailure):Document(data)
    def test_external_buffer(self):self.g['buffers'][0]['uri']='file:///secrets';self.reject()
    def test_external_image(self):self.g['images']=[{'uri':'http://127.0.0.1/'}];self.reject()
    def test_accessor_overrun(self):self.g['accessors'][0]['count']=100;self.reject()
    def test_negative_accessor_index(self):self.g['meshes'][0]['primitives'][0]['attributes']['POSITION']=-1;self.reject()
    def test_bool_accessor_index(self):self.g['meshes'][0]['primitives'][0]['attributes']['POSITION']=True;self.reject()
    def test_sparse_accessor(self):self.g['accessors'][0]['sparse']={};self.reject()
    def test_bad_stride(self):self.g['bufferViews'][0]['byteStride']=8;self.reject()
    def test_node_cycle(self):self.g['nodes'][1]['children']=[0];self.reject()
    def test_multiple_parents(self):self.g['nodes'].append({'children':[1]});self.reject()
    def test_joint_out_of_range(self):
        offset=self.g['bufferViews'][1]['byteOffset'];b=bytearray(self.b);b[offset]=2;self.b=bytes(b);self.reject()
    def test_invalid_triangle_index(self):
        offset=self.g['bufferViews'][3]['byteOffset'];b=bytearray(self.b);struct.pack_into('<H',b,offset,65535);self.b=bytes(b);self.reject()
    def test_zero_weights(self):
        offset=self.g['bufferViews'][2]['byteOffset'];b=bytearray(self.b);struct.pack_into('<4f',b,offset,0,0,0,0);self.b=bytes(b);self.reject()
    def test_nan_vertex(self):
        b=bytearray(self.b);struct.pack_into('<f',b,0,float('nan'));self.b=bytes(b);self.reject()
    def test_morph_target_import(self):
        self.g['meshes'][0]['primitives'][0]['targets']=[{'POSITION':0}]
        _,a=convert(self.raw());self.assertTrue(a['features']['morphTargets']);self.assertEqual(len(a['primitives'][0]['morphTargets']),1)
    def test_morph_count_mismatch(self):
        self.g['meshes'][0]['primitives'][0]['targets']=[{'POSITION':0}]
        self.g['meshes'][0]['weights']=[0,1];self.reject()
    def test_required_compression_rejected(self):self.g['extensionsRequired']=['KHR_draco_mesh_compression'];self.reject()
    def test_vrm0_bone_mapping(self):
        self.g['extensions']={'VRM':{'humanoid':{'humanBones':[{'bone':'hips','node':0}]}}}
        _,a=convert(self.raw());self.assertEqual(a['sourceType'],'vrm0');self.assertEqual(a['humanoid'],{'hips':0})
    def test_vrm1_bone_mapping(self):
        self.g['extensions']={'VRMC_vrm':{'specVersion':'1.0','humanoid':{'humanBones':{'hips':{'node':0}}}}}
        _,a=convert(self.raw());self.assertEqual(a['sourceType'],'vrm1');self.assertEqual(a['humanoid'],{'hips':0})
    def test_texture_budget(self):
        png=b'\x89PNG\r\n\x1a\n'+struct.pack('>I',13)+b'IHDR'+struct.pack('>II',8192,8192)+b'\x08\x06\0\0\0'+b'\0'*4
        offset=len(self.b);self.b+=png
        self.g['buffers'][0]['byteLength']=len(self.b)
        self.g['bufferViews'].append({'buffer':0,'byteOffset':offset,'byteLength':len(png)})
        self.g['images']=[{'bufferView':len(self.g['bufferViews'])-1,'mimeType':'image/png'}];self.reject()
    def test_duplicate_json_keys(self):
        from palmodels.importer import strict_json
        with self.assertRaises(ImportFailure):strict_json(b'{"asset":{},"asset":{}}')
    def test_deterministic_package_and_manifest(self):
        parent=ROOT/'build/tests';parent.mkdir(parents=True,exist_ok=True)
        with tempfile.TemporaryDirectory(dir=parent) as folder:
            d=Path(folder);source=d/'triangle.glb';source.write_bytes(self.raw())
            first=write_package(source,d/'first.ppm');second=write_package(source,d/'second.ppm')
            self.assertEqual(first['sha256'],second['sha256'])
            with zipfile.ZipFile(d/'first.ppm') as z:
                manifest=json.loads(z.read('manifest.json'));self.assertFalse(manifest['allowSharing'])
                for name,entry in manifest['files'].items():
                    raw=z.read(name);self.assertEqual(len(raw),entry['bytes']);self.assertEqual(hashlib.sha256(raw).hexdigest(),entry['sha256'])
            with self.assertRaises(FileExistsError):write_package(source,d/'first.ppm')
    def test_sharing_requires_explicit_flag(self):
        parent=ROOT/'build/tests';parent.mkdir(parents=True,exist_ok=True)
        with tempfile.TemporaryDirectory(dir=parent) as folder:
            d=Path(folder);source=d/'triangle.glb';source.write_bytes(self.raw());write_package(source,d/'shared.ppm',allow_sharing=True)
            with zipfile.ZipFile(d/'shared.ppm') as z:self.assertTrue(json.loads(z.read('manifest.json'))['allowSharing'])
if __name__=='__main__':unittest.main()
