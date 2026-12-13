"""Synchronize authenticated model selections with bounded, world-scoped local leases."""
from pathlib import Path
import json,ssl,time,urllib.request,urllib.parse,urllib.error
from .multiplayer import PROTOCOL,ProtocolError,avatar_id,player_id,player_uid

def atomic(path,text):
 path.parent.mkdir(parents=True,exist_ok=True);temporary=path.with_name(path.name+'.tmp');temporary.write_text(text,encoding='utf-8');temporary.replace(path)
def text(path,limit=65536):
 try:
  with path.open('r',encoding='utf-8',errors='replace')as f:value=f.read(limit+1)
 except FileNotFoundError:return ''
 if len(value)>limit:raise ProtocolError('Local network data exceeds limit')
 return value.strip()

class Client:
 def __init__(self,root):
  self.root=Path(root);self.last_selection=None;self.session=None;self.managed=set();self.generation=-1;self.authority=None;self.context=None;self.last_success=None;self.live=None
  try:
   values=json.loads(text(self.root/'network-managed.json'))
   if not isinstance(values,list)or len(values)>128:raise ValueError()
   self.managed={player_id(v)for v in values}
  except (ValueError,TypeError):pass
 def request(self,config,path,data=None):
  endpoint=config['endpoint'];parsed=urllib.parse.urlsplit(endpoint)
  if parsed.scheme!='https'or not parsed.hostname or parsed.username or parsed.password or parsed.query or parsed.fragment:raise ProtocolError('Expected a trusted HTTPS relay endpoint')
  token=config['token']
  if not isinstance(token,str)or not 1<=len(token)<=256 or any(ord(c)<33 or ord(c)>126 for c in token):raise ProtocolError('Invalid relay credential format')
  ca=Path(config['caFile']);ca=ca if ca.is_absolute()else self.root/ca
  context=ssl.create_default_context(cafile=str(ca));raw=json.dumps(data).encode()if data is not None else None
  request=urllib.request.Request(endpoint.rstrip('/')+path,raw,{'Authorization':'Bearer '+token,'Content-Type':'application/json'})
  class NoRedirect(urllib.request.HTTPRedirectHandler):
   def redirect_request(self,*args):raise ProtocolError('Relay redirects are disabled')
  opener=urllib.request.build_opener(urllib.request.HTTPSHandler(context=context),NoRedirect)
  with opener.open(request,timeout=3)as response:
   raw=response.read(65537)
   if len(raw)>65536:raise ProtocolError('Registry size limit')
   return json.loads(raw)
 def validate(self,data,config):
  if not isinstance(data,dict)or type(data.get('protocol'))is not int or data['protocol']!=PROTOCOL or data.get('session')!=config['session']:raise ProtocolError('Wrong registry protocol/session')
  if type(data.get('generation'))is not int or data['generation']<0 or type(data.get('nextRevision'))is not int or not 1<=data['nextRevision']<2**63:raise ProtocolError('Invalid registry generation/revision')
  rows=data.get('players');seen=set();uids=set()
  if not isinstance(rows,list)or len(rows)>128:raise ProtocolError('Registry player limit')
  for row in rows:
   if not isinstance(row,dict)or not {'playerId','avatar','revision'}.issubset(row):raise ProtocolError('Malformed registry player')
   pid=player_id(row['playerId']);avatar_id(row['avatar'])
   if pid in seen or type(row['revision'])is not int or not 1<=row['revision']<2**63:raise ProtocolError('Invalid registry revision/duplicate player')
   seen.add(pid)
   if 'playerUid'in row:
    uid=player_uid(row['playerUid'])
    if uid!=row['playerUid']or uid in uids:raise ProtocolError('Duplicate or noncanonical stable identity')
    uids.add(uid)
  if self.session==config['session']and data['generation']<self.generation:raise ProtocolError('Stale registry generation')
  return rows
 def roster(self,required):
  path=self.root/'network-roster.tsv'
  if not path.exists():
   if required:raise ProtocolError('Waiting for the live game roster')
   return None
  if not -2<=time.time()-path.stat().st_mtime<=15:raise ProtocolError('Game roster heartbeat expired')
  rows={};uids=set();lines=text(path).splitlines()
  if len(lines)>128:raise ProtocolError('Game roster player limit')
  for line in lines:
   cells=line.split('\t')
   if len(cells)not in (2,3):raise ProtocolError('Malformed game roster')
   try:pid=player_id(int(cells[0]))
   except ValueError:raise ProtocolError('Invalid game roster player')
   uid=player_uid(cells[2])if len(cells)==3 and cells[2]else None
   if pid in rows or uid and uid in uids:raise ProtocolError('Ambiguous game roster')
   rows[pid]=uid
   if uid:uids.add(uid)
  return rows
 def tick(self):
  try:return self._tick()
  except Exception as error:
   trust_error=isinstance(error,ssl.SSLError)or isinstance(getattr(error,'reason',None),ssl.SSLError)
   transient=isinstance(error,(urllib.error.URLError,TimeoutError,ConnectionError))and not isinstance(error,urllib.error.HTTPError)and not trust_error
   safe=False
   if transient:
    try:
     context=text(self.root/'network-context.txt',128);heartbeat=self.root/'local-player.txt'
     fresh=heartbeat.exists()and -2<=time.time()-heartbeat.stat().st_mtime<=15
     live=(text(heartbeat,32),text(self.root/'local-uid.txt',64),self.roster(bool(context)),text(self.root/'network.json'))
     safe=fresh and context==self.context and live==self.live
    except Exception:pass
   if transient and self.last_success is not None and time.monotonic()-self.last_success<8 and safe:
    atomic(self.root/'network-status.json',json.dumps({'state':'degraded','reason':'Relay temporarily unavailable; existing lease is not extended'}))
   else:
    self.clear()
    reason='tls-validation-failed'if trust_error else 'relay-http-'+str(error.code)if isinstance(error,urllib.error.HTTPError)else type(error).__name__
    atomic(self.root/'network-status.json',json.dumps({'state':'disconnected','reason':reason}))
   raise
 def _tick(self):
  path=self.root/'network.json'
  if not path.exists():
   self.clear();self.authority=None
   atomic(self.root/'network-status.json',json.dumps({'state':'disabled'}));return
  config_text=text(path);config=json.loads(config_text);own=player_id(config['playerId']);uid=player_uid(config['playerUid'])if config.get('playerUid')is not None else None
  heartbeat=self.root/'local-player.txt'
  if not heartbeat.exists()or not -2<=time.time()-heartbeat.stat().st_mtime<=15:raise ProtocolError('No active Palworld player heartbeat')
  actual=text(heartbeat,32)
  if not actual.isdecimal():raise ProtocolError('Invalid game identity heartbeat')
  actual_pid=player_id(int(actual));actual_uid=text(self.root/'local-uid.txt',64)
  if uid:
   if actual_uid!=uid:raise ProtocolError('Host-approved stable identity does not match the local player')
  elif actual_pid!=own:raise ProtocolError('Host-approved player ID does not match the local player')
  context=text(self.root/'network-context.txt',128)
  authority=tuple(config.get(k)for k in ('endpoint','token','session','playerId','playerUid','caFile'))
  if authority!=self.authority:
   self.clear();self.authority=authority;self.session=None;self.generation=-1
  if context!=self.context:self.clear();self.context=context
  roster=self.roster(bool(uid or context))
  if uid and roster.get(actual_pid)!=uid:raise ProtocolError('Local stable identity is not present in the current roster')
  local=text(self.root/'local.txt',64);avatar_id(local)
  data=self.request(config,'/v1/registry');rows=self.validate(data,config)
  own_row=next((row for row in rows if row['playerId']==own),None)
  if uid and own_row and own_row.get('playerUid')!=uid:raise ProtocolError('Relay stable identity binding differs from the client')
  if own_row is None or own_row['avatar']!=local:
   data=self.request(config,'/v1/select',{'protocol':PROTOCOL,'session':config['session'],'avatar':local,'revision':data['nextRevision']});rows=self.validate(data,config)
  own_row=next((row for row in rows if row['playerId']==own),None)
  if uid and (not own_row or own_row.get('playerUid')!=uid):raise ProtocolError('Relay does not support the configured stable identity')
  if context!=text(self.root/'network-context.txt',128)or actual!=text(heartbeat,32)or actual_uid!=text(self.root/'local-uid.txt',64):raise ProtocolError('Game identity changed during synchronization')
  if not own_row or own_row['avatar']!=local:raise ProtocolError('Relay did not acknowledge the selected model')
  if config_text!=text(path):raise ProtocolError('Relay configuration changed during synchronization')
  if not heartbeat.exists()or not -2<=time.time()-heartbeat.stat().st_mtime<=15:raise ProtocolError('Game heartbeat expired during synchronization')
  if roster!=self.roster(bool(uid or context)):raise ProtocolError('Game roster changed during synchronization')
  folder=self.root/'players';folder.mkdir(exist_ok=True);new=set();missing=[];unmatched=[];planned={}
  by_uid={value:key for key,value in (roster or {}).items()if value}
  for row in rows:
   identifier=row['avatar']
   if row['playerId']==own or not identifier:continue
   peer_uid=row.get('playerUid')
   if peer_uid:pid=by_uid.get(peer_uid)
   elif uid:pid=None
   else:pid=row['playerId']if roster is None or row['playerId']in roster else None
   if pid is None:unmatched.append(row['playerId']);continue
   if pid==actual_pid:raise ProtocolError('Peer mapping resolves to the local player')
   if pid in planned:raise ProtocolError('Multiple relay entries resolve to one live player')
   if not (self.root/'avatars'/identifier/'model.pmr').is_file():missing.append({'playerId':pid,'avatar':identifier});continue
   planned[pid]=identifier+('\t'+peer_uid if peer_uid else '')+'\n'
  self.managed|=set(planned)
  atomic(self.root/'network-managed.json',json.dumps(sorted(self.managed)))
  for pid,value in planned.items():
   target=folder/(str(pid)+'.txt')
   if text(target,128)!=value.strip():atomic(target,value)
   new.add(pid)
  for pid in self.managed-new:
   target=folder/(str(pid)+'.txt')
   if target.exists():target.unlink()
  self.live=(actual,actual_uid,roster,config_text)
  self.managed=new;self.last_selection=local;self.session=config['session'];self.generation=data['generation'];self.last_success=time.monotonic()
  atomic(self.root/'network-managed.json',json.dumps(sorted(new)))
  atomic(self.root/'network-status.json',json.dumps({'state':'connected','identityMode':'stable'if uid else 'numeric-compatibility','generation':self.generation,'peers':len(new),'missingModels':missing,'waitingForRoster':unmatched},indent=2))
  atomic(self.root/'network-lease.txt',str(int(time.time())+10)+'\t'+context+'\t'+('uid'if uid else 'numeric')+'\t,'+','.join(str(pid)for pid in sorted(new))+',\n')
 def clear(self):
  lease=self.root/'network-lease.txt'
  if lease.exists():lease.unlink()
  for pid in self.managed:
   target=self.root/'players'/(str(pid)+'.txt')
   if target.exists():target.unlink()
  self.managed=set();self.last_success=None;self.live=None
  managed=self.root/'network-managed.json'
  if managed.exists():managed.unlink()


def diagnostics(root):
 """Return shareable health information without credentials or player identities."""
 root=Path(root);result={'configured':(root/'network.json').is_file()}
 try:
  status=json.loads(text(root/'network-status.json'))
  result.update({key:status[key]for key in ('state','identityMode','peers','generation','reason')if key in status})
  result['missingModels']=len(status.get('missingModels',[]));result['waitingForRoster']=len(status.get('waitingForRoster',[]))
 except (ValueError,TypeError):result['state']='unknown'
 for name in ('local-player.txt','network-roster.tsv'):
  path=root/name;result[name+'Fresh']=path.exists()and -2<=time.time()-path.stat().st_mtime<=15
 try:
  lease=text(root/'network-lease.txt',4096).split('\t');result['leaseValid']=len(lease)==4 and 0<int(lease[0])-time.time()<=30 and lease[1]==text(root/'network-context.txt',128)
 except (ValueError,TypeError):result['leaseValid']=False
 return result
