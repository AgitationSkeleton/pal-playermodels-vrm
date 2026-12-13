"""Catalog-worker client: synchronize selections for already-installed avatar packs."""
from pathlib import Path
import json,ssl,time,urllib.request,urllib.parse
from .multiplayer import PROTOCOL,ProtocolError,avatar_id,player_id
class Client:
 def __init__(self,root):
  self.root=Path(root);self.last_selection=None;self.session=None;self.managed=set();self.last_error=None;self.generation=-1
  managed=self.root/'network-managed.json'
  if managed.exists():
   try:self.managed={player_id(v) for v in json.loads(managed.read_text())}
   except (ValueError,TypeError):self.managed=set()
 def request(self,config,path,data=None):
  parsed=urllib.parse.urlsplit(config['endpoint'])
  if parsed.scheme!='https' or parsed.username or parsed.password or parsed.query or parsed.fragment:raise ProtocolError('Expected a trusted HTTPS relay endpoint')
  ca=Path(config['caFile']);ca=ca if ca.is_absolute() else self.root/ca
  context=ssl.create_default_context(cafile=str(ca));raw=json.dumps(data).encode() if data is not None else None
  request=urllib.request.Request(config['endpoint'].rstrip('/')+path,raw,{'Authorization':'Bearer '+config['token'],'Content-Type':'application/json'})
  # Do not forward the credential to redirects.
  class NoRedirect(urllib.request.HTTPRedirectHandler):
   def redirect_request(self,*args):raise ProtocolError('Relay redirects are disabled')
  opener=urllib.request.build_opener(urllib.request.HTTPSHandler(context=context),NoRedirect)
  with opener.open(request,timeout=3) as response:
   raw=response.read(65537)
   if len(raw)>65536:raise ProtocolError('Registry size limit')
   return json.loads(raw)
 def validate(self,data,config):
  if data.get('protocol')!=PROTOCOL or data.get('session')!=config['session'] or type(data.get('generation')) is not int or data.get('generation',-1)<0:raise ProtocolError('Wrong registry protocol/session')
  rows=data.get('players');seen=set()
  if not isinstance(rows,list) or len(rows)>128:raise ProtocolError('Registry player limit')
  for row in rows:
   pid=player_id(row['playerId']);avatar_id(row['avatar'])
   if pid in seen or type(row['revision']) is not int or row['revision']<1:raise ProtocolError('Invalid registry revision/duplicate player')
   seen.add(pid)
  if self.session==config['session'] and data['generation']<self.generation:raise ProtocolError('Stale registry generation')
  return rows
 def tick(self):
  path=self.root/'network.json'
  if not path.exists():
   self.clear();return
  config=json.loads(path.read_text());own=player_id(config['playerId'])
  heartbeat=self.root/'local-player.txt'
  if not heartbeat.exists() or time.time()-heartbeat.stat().st_mtime>15:raise ProtocolError('No active Palworld player heartbeat')
  local=(self.root/'local.txt').read_text().strip() if (self.root/'local.txt').exists() else '';avatar_id(local)
  actual=(self.root/'local-player.txt').read_text().strip() if (self.root/'local-player.txt').exists() else ''
  if actual!=str(own):raise ProtocolError('Host-approved player ID does not match the local Palworld player')
  data=self.request(config,'/v1/registry');rows=self.validate(data,config)
  server_choice=next((r['avatar'] for r in rows if r['playerId']==own),None)
  if server_choice!=local:
   data=self.request(config,'/v1/select',{'protocol':PROTOCOL,'session':config['session'],'avatar':local,'revision':data['nextRevision']});rows=self.validate(data,config)
  folder=self.root/'players';folder.mkdir(exist_ok=True);new=set();missing=[]
  for row in rows:
   pid=row['playerId'];identifier=row['avatar']
   if pid==own or not identifier:continue
   if not (self.root/'avatars'/identifier/'model.pmr').is_file():missing.append({'playerId':pid,'avatar':identifier});continue
   target=folder/(str(pid)+'.txt');new.add(pid)
   if not target.exists() or target.read_text().strip()!=identifier:
    temporary=target.with_suffix('.tmp');temporary.write_text(identifier+'\n');temporary.replace(target)
  for pid in self.managed-new:
   target=folder/(str(pid)+'.txt')
   if target.exists():target.unlink()
  self.managed=new;self.last_selection=local;self.session=config['session'];self.generation=data['generation']
  (self.root/'network-managed.json').write_text(json.dumps(sorted(new)))
  status={'state':'connected','session':self.session,'generation':data['generation'],'peers':len(new),'missingModels':missing}
  (self.root/'network-status.json').write_text(json.dumps(status,indent=2))
 def clear(self):
  for pid in self.managed:
   target=self.root/'players'/(str(pid)+'.txt')
   if target.exists():target.unlink()
  self.managed=set()
  managed=self.root/'network-managed.json'
  if managed.exists():managed.unlink()
