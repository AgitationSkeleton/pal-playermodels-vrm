import tempfile,unittest
from pathlib import Path
from palmodels.installation import find_workshop,workshop_from_settings
class InstallationTests(unittest.TestCase):
 def test_custom_workshop_root_from_utf16_mod_settings(self):
  with tempfile.TemporaryDirectory()as folder:
   root=Path(folder);mods=root/'Mods';service=mods/'NativeMods/UE4SS/Mods/PalPlayerModels/Service';service.mkdir(parents=True);expected=root/'my-workshop';(mods/'PalModSettings.ini').write_text('[PalModSettings]\nWorkshopRootDir='+str(expected)+'\n',encoding='utf-16');self.assertEqual(find_workshop(service),expected)
 def test_relative_workshop_setting_is_ignored(self):
  with tempfile.TemporaryDirectory()as folder:
   file=Path(folder)/'settings.ini';file.write_text('WorkshopRootDir=../../escape\n');self.assertIsNone(workshop_from_settings(file))
