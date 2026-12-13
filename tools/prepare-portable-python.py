"""Bundle the known local Windows CPython runtime and installed model dependencies."""
from pathlib import Path
import hashlib,importlib.metadata,json,shutil,sys,zipfile
R=Path(__file__).resolve().parents[1]
def main():
    base=Path(sys.base_prefix);out=R/'.cache/portable-python';out.mkdir(parents=True,exist_ok=True)
    version=f'{sys.version_info.major}{sys.version_info.minor}'
    for name in ['python.exe',f'python{version}.dll','python3.dll','vcruntime140.dll','vcruntime140_1.dll']:
        shutil.copy2(base/name,out/name)
    shutil.copytree(base/'DLLs',out/'DLLs',dirs_exist_ok=True,ignore=shutil.ignore_patterns('__pycache__'))
    with zipfile.ZipFile(out/f'python{version}.zip','w',zipfile.ZIP_DEFLATED)as archive:
        for path in sorted((base/'Lib').rglob('*')):
            relative=path.relative_to(base/'Lib')
            if not path.is_file()or any(part in {'site-packages','__pycache__','test','tests','idlelib','tkinter','turtledemo','ensurepip'}for part in relative.parts):continue
            if path.suffix in {'.pyc','.pyo'}:continue
            entry=zipfile.ZipInfo(relative.as_posix(),(1980,1,1,0,0,0));entry.compress_type=zipfile.ZIP_DEFLATED;archive.writestr(entry,path.read_bytes())
    site=out/'Lib/site-packages';site.mkdir(parents=True,exist_ok=True);packages={}
    for distribution,package in [('numpy','numpy'),('Pillow','PIL')]:
        meta=importlib.metadata.distribution(distribution);origin=Path(meta.locate_file(''));packages[distribution]=meta.version
        shutil.copytree(origin/package,site/package,dirs_exist_ok=True,ignore=shutil.ignore_patterns('__pycache__'))
        for path in origin.iterdir():
            name=path.name.lower()
            if name.startswith(distribution.lower()+'-')and name.endswith('.dist-info')or name in {distribution.lower()+'.libs',package.lower()+'.libs'}:
                shutil.copytree(path,site/path.name,dirs_exist_ok=True)
    (out/f'python{version}._pth').write_text(f'python{version}.zip\n.\nDLLs\nLib/site-packages\n..\n',encoding='ascii')
    shutil.copy2(base/'LICENSE.txt',out/'PYTHON-LICENSE.txt')
    digest=hashlib.sha256();files=list(sorted(p for p in out.rglob('*')if p.is_file()and '__pycache__'not in p.parts and p.suffix!='.pyc'))
    for path in files:digest.update(path.relative_to(out).as_posix().encode()+b'\0'+hashlib.sha256(path.read_bytes()).digest())
    report={'python':sys.version,'platform':'Windows x64','packages':packages,'files':len(files),'bytes':sum(p.stat().st_size for p in files),'treeSha256':digest.hexdigest(),'source':'Locally installed runtime and packages; licenses retained; no system Python installation required.'}
    (R/'.cache/portable-python-lock.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2))
if __name__=='__main__':main()
