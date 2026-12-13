"""Discover data-only workshop model packs and publish a bounded menu catalog."""
from pathlib import Path
import argparse,hashlib,json,re,sys,time,traceback
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
sys.path.insert(0,str(Path(__file__).resolve().parent))
# Extended Windows paths keep the isolated helper independent of the OS long-path policy.
def native_path(value):
    import os
    text=os.path.abspath(str(value))
    if os.name=='nt':
        separator=chr(92);prefix=separator*2+'?'+separator
        if not text.startswith(prefix):text=prefix+'UNC'+separator+text[2:]if text.startswith(separator*2)else prefix+text
    return text
if sys.platform=='win32'and __name__=='__main__':sys.path[:]=[native_path(value)for value in sys.path if value]
from palmodels.runtime_export import export_runtime
from palmodels.importer import require,MAX_SOURCE
R=Path(__file__).resolve().parents[1]
from palmodels.installation import find_workshop
WORKSHOP=find_workshop(R)
MANIFEST='pal-playermodels.json'
PIPELINE_VERSION=4
_SOURCE_DIGESTS={}
def source_digest(path):
    stat=path.stat();key=str(path.resolve());stamp=(stat.st_size,stat.st_mtime_ns)
    cached=_SOURCE_DIGESTS.get(key)
    if cached and cached[0]==stamp:return cached[1]
    digest=hashlib.sha256(path.read_bytes()).hexdigest();_SOURCE_DIGESTS[key]=(stamp,digest);return digest


def contained(root,value):
    require(isinstance(value,str) and value and not Path(value).is_absolute() and ':' not in value,'Expected relative model path')
    p=(root/value).resolve();require(p.is_relative_to(root.resolve()) and p.is_file(),'Model path escapes pack or is missing');return p

def read_pack(path):
    require(path.stat().st_size<=65536,'Manifest too large')
    data=json.loads(path.read_text(encoding='utf-8'));require(isinstance(data,dict) and data.get('schemaVersion')==1,'Unsupported pack schema')
    models=data.get('models');require(isinstance(models,list) and 0<len(models)<=32,'Expected 1?32 models')
    rows=[];seen=set()
    for m in models:
        require(isinstance(m,dict),'Invalid model entry');key=m.get('id');name=m.get('name')
        require(isinstance(key,str) and re.fullmatch('[a-z0-9][a-z0-9_-]{0,63}',key) and key not in seen,'Invalid or duplicate model ID')
        require(isinstance(name,str) and 0<len(name)<=80 and all(ord(c)>=32 for c in name),'Invalid display name')
        source=contained(path.parent,m.get('file'));require(source.suffix.lower() in ('.glb','.vrm'),'Expected GLB/VRM');require(source.stat().st_size<=MAX_SOURCE,'Source exceeds importer size limit')
        seen.add(key);rows.append((key,name,source))
    return rows

def atomic(path,text):
    if path.is_file() and path.read_text(encoding='utf-8')==text:return
    temp=path.with_suffix(path.suffix+'.tmp');temp.write_text(text,encoding='utf-8');temp.replace(path)

def refresh(root=R,workshop=WORKSHOP):
    runtime=root/'runtime';runtime.mkdir(exist_ok=True);catalog=json.loads((runtime/'library.json').read_text()) if (runtime/'library.json').is_file() else {}
    local_sources={'demo':root/'build/fixtures/demo-humanoid.glb'}
    names={'demo':'Test Humanoid'}
    rows=[];errors=[]
    local_changed=False
    for alias,id in sorted(catalog.items()):
        source=local_sources.get(alias)
        refresh_local=False
        if source and source.is_file():
            metadata=runtime/'avatars'/id/'metadata.json';binary=runtime/'avatars'/id/'model.pmr'
            stored=json.loads(metadata.read_text()) if metadata.is_file() else {}
            revision=binary.open('rb').read(8) if binary.is_file() else b''
            refresh_local=stored.get('sourceSha256')!=source_digest(source) or revision!=b'PPMRT005'
        if refresh_local:
            report=export_runtime(source,runtime);new_id=report['id']
            if new_id!=id:
                selected=runtime/'local.txt'
                if selected.is_file() and selected.read_text().strip()==id:atomic(selected,new_id+'\n')
                catalog[alias]=new_id;id=new_id;local_changed=True
        if re.fullmatch('[0-9a-f]{64}',id) and (runtime/'avatars'/id/'model.pmr').is_file():rows.append((id,names.get(alias,alias),'Local',local_sources.get(alias)))
    if local_changed:atomic(runtime/'library.json',json.dumps(catalog,indent=2)+'\n')
    packs=[(item,'Workshop '+item.name) for item in sorted(workshop.iterdir()) if item.is_dir() and item.name.isdecimal()] if workshop.is_dir() else []
    local_packs=root/'models/packs'
    if local_packs.is_dir():packs.extend((item,item.name.replace('-',' ').title()) for item in sorted(local_packs.iterdir()) if item.is_dir())
    for item,origin in packs:
        candidates=[item/MANIFEST]+[d/MANIFEST for d in item.iterdir() if d.is_dir() and origin.startswith('Workshop ')]
        for manifest in candidates:
            if not manifest.is_file():continue
            try:
                for key,name,source in read_pack(manifest):
                    digest=source_digest(source);cache=runtime/'workshop-cache.json'
                    state=json.loads(cache.read_text()) if cache.exists() else {};cachekey=str(manifest)+':'+key
                    entry=state.get(cachekey,{})
                    if entry.get('sourceSha256')!=digest or entry.get('pipelineVersion')!=PIPELINE_VERSION or not (runtime/'avatars'/entry.get('id','missing')/'model.pmr').is_file():
                        previous=entry.get('id');report=export_runtime(source,runtime,allow_sharing=False);entry={'sourceSha256':digest,'id':report['id'],'pipelineVersion':PIPELINE_VERSION};state[cachekey]=entry;atomic(cache,json.dumps(state))
                        selected=runtime/'local.txt'
                        if previous and previous!=entry['id'] and selected.exists() and selected.read_text().strip()==previous:atomic(selected,entry['id']+'\n')
                    label=json.loads(manifest.read_text(encoding='utf-8')).get('name',origin)
                    require(isinstance(label,str) and len(label)<=80 and all(ord(c)>=32 for c in label),'Invalid pack name')
                    rows.insert(0,(entry['id'],name,label,source))
            except Exception as e:errors.append({'manifest':str(manifest),'error':str(e)})
    output=[];seen=set()
    for id,name,origin,source in rows[:128]:
        if id in seen:continue
        seen.add(id)
        if source and source.is_file():
            thumb=runtime/'thumbnails'/(id+'.png')
            if not thumb.exists():
                try:
                    from thumbnail import render
                    render(source,thumb)
                except Exception as e:errors.append({'thumbnail':id,'error':str(e)})
        output.append('\t'.join([id,name.replace('\t',' ').replace('\n',' '),origin]))
    output.sort(key=lambda line:(line.split('\t')[2].casefold(),line.split('\t')[1].casefold()))
    atomic(runtime/'menu-catalog.tsv','\n'.join(output)+'\n');atomic(runtime/'catalog-errors.json',json.dumps(errors,indent=2));return len(output)
if __name__=='__main__':
    parser=argparse.ArgumentParser();parser.add_argument('--watch',action='store_true');parser.add_argument('--root',type=Path,default=R);parser.add_argument('--workshop',type=Path,default=WORKSHOP);args=parser.parse_args()
    if sys.platform=='win32':args.root=Path(native_path(args.root));args.workshop=Path(native_path(args.workshop))
    if args.watch:
        import msvcrt
        lock_path=args.root/'runtime/catalog-worker.lock';lock_path.parent.mkdir(exist_ok=True)
        worker_lock=lock_path.open('a+b');worker_lock.seek(0);worker_lock.write(b'0');worker_lock.flush();worker_lock.seek(0)
        try:msvcrt.locking(worker_lock.fileno(),msvcrt.LK_NBLCK,1)
        except OSError:raise SystemExit('Catalog watcher already running')
    from palmodels.network_client import Client
    network=Client(args.root/'runtime')
    def network_poll():
        while True:
            try:network.tick()
            except Exception as e:
                network.clear()
                atomic(args.root/'runtime/network-status.json',json.dumps({'state':'disconnected','error':str(e)}))
            if not args.watch:return
            time.sleep(2)
    if args.watch:
        import threading
        threading.Thread(target=network_poll,daemon=True).start()
    while True:
        try:print('Catalog models:',refresh(root=args.root,workshop=args.workshop),flush=True)
        except Exception:traceback.print_exc()
        if not args.watch:network_poll();break
        time.sleep(5)
