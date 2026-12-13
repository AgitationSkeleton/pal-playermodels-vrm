from pathlib import Path
import shutil
R=Path(__file__).resolve().parents[1];out=R/'dist/PalPlayerModels'
shutil.copytree(R/'mod/PalPlayerModels',out,dirs_exist_ok=True)
for path in [*(R/'palmodels').glob('*.py'),*(R/'tools').glob('model_catalog.py'),*(R/'tools').glob('thumbnail.py'),*(R/'tools').glob('multiplayer.py'),*(R/'tools').glob('start-catalog.ps1')]:
 target=out/'Service'/path.relative_to(R);target.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(path,target)
if (R/'.cache/portable-python').exists():shutil.copytree(R/'.cache/portable-python',out/'Service/Python',dirs_exist_ok=True,ignore=shutil.ignore_patterns('__pycache__','*.pyc'))
for name in ['LICENSE','THIRD_PARTY_NOTICES.md']:shutil.copy2(R/name,out/name)
print('Built',out.name)
