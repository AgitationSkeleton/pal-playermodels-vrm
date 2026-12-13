import json,tempfile,unittest,sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'tools'))
from model_catalog import read_pack,refresh,MANIFEST
from fixture import model,pack
from palmodels.importer import ImportFailure
R=Path(__file__).resolve().parents[1]
class CatalogTests(unittest.TestCase):
 def setUp(self):
  parent=R/'build/tests';parent.mkdir(parents=True,exist_ok=True)
  self.folder=tempfile.TemporaryDirectory(dir=parent);self.addCleanup(self.folder.cleanup);self.root=Path(self.folder.name);self.item=self.root/'workshop/123';self.item.mkdir(parents=True)
  (self.item/'model.glb').write_bytes(pack(*model()))
 def manifest(self,**entry):
  data={'id':'example','name':'Example','file':'model.glb'};data.update(entry)
  path=self.item/MANIFEST;path.write_text(json.dumps({'schemaVersion':1,'models':[data]}));return path
 def test_manifest_and_import(self):
  self.manifest();self.assertEqual(refresh(self.root,self.root/'workshop'),1)
  rows=(self.root/'runtime/menu-catalog.tsv').read_text();self.assertIn('Example\tWorkshop 123',rows)
  first=rows;self.assertEqual(refresh(self.root,self.root/'workshop'),1);self.assertEqual(first,(self.root/'runtime/menu-catalog.tsv').read_text())
 def test_path_escape_rejected(self):
  (self.item.parent/'outside.glb').write_bytes(b'x')
  for path in ('../outside.glb','C:/secret.glb'):
   with self.assertRaises(ImportFailure):read_pack(self.manifest(file=path))
 def test_control_characters_rejected(self):
  with self.assertRaises(ImportFailure):read_pack(self.manifest(name='Name\nInjected'))
 def test_unknown_version_isolated(self):
  path=self.manifest();data=json.loads(path.read_text());data['schemaVersion']=999;path.write_text(json.dumps(data))
  self.assertEqual(refresh(self.root,self.root/'workshop'),0)
  self.assertTrue(json.loads((self.root/'runtime/catalog-errors.json').read_text()))
if __name__=='__main__':unittest.main()
