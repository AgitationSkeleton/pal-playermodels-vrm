"""Build a data-only Steam Workshop model pack folder; does not publish."""
import argparse,json,re,shutil,sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from palmodels.importer import convert,require
from palmodels.runtime_export import MAX_RUNTIME_VERTICES
from thumbnail import render
p=argparse.ArgumentParser();p.add_argument('source',type=Path);p.add_argument('output',type=Path);p.add_argument('--id',required=True);p.add_argument('--name',required=True);a=p.parse_args()
require(re.fullmatch('[a-z0-9][a-z0-9_-]{0,63}',a.id),'Invalid model ID');require(0<len(a.name)<=80 and all(ord(c)>=32 for c in a.name),'Invalid model name')
require(a.source.suffix.lower() in ('.glb','.vrm'),'Expected self-contained GLB/VRM')
_,avatar=convert(a.source.read_bytes());require(avatar['counts']['vertices']<=MAX_RUNTIME_VERTICES,'Model exceeds procedural vertex budget')
a.output.mkdir(parents=True,exist_ok=False);filename='model'+a.source.suffix.lower();shutil.copyfile(a.source,a.output/filename)
(a.output/'pal-playermodels.json').write_text(json.dumps({'schemaVersion':1,'models':[{'id':a.id,'name':a.name,'file':filename}]},indent=2)+'\n',encoding='utf-8')
render(a.source,a.output/'profile.png');print(a.output)
