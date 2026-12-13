import argparse,json,sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from palmodels.runtime_export import export_runtime
p=argparse.ArgumentParser(description='Prepare a local experimental procedural avatar')
p.add_argument('source',type=Path);p.add_argument('--select',action='store_true');p.add_argument('--allow-sharing',action='store_true');p.add_argument('--name');a=p.parse_args()
root=Path(__file__).resolve().parents[1]/'runtime'
report=export_runtime(a.source,root,select=a.select,allow_sharing=a.allow_sharing)
catalog_path=root/'library.json';catalog=json.loads(catalog_path.read_text()) if catalog_path.exists() else {}
catalog[a.name or a.source.stem]=report['id'];catalog_path.write_text(json.dumps(catalog,indent=2),encoding='utf-8')
print(json.dumps(report,indent=2))
