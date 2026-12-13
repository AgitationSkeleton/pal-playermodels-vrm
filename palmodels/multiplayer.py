"""Authenticated shared-cache appearance registry; independent of gameplay replication."""
import hashlib,hmac,json,re,secrets,ssl,threading,time
from pathlib import Path
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
PROTOCOL=1
MAX_BODY=2048
class ProtocolError(ValueError):pass

def player_id(value):
    if type(value) is not int or not 0<=value<=2147483647:raise ProtocolError('Invalid host-approved player ID')
    return value

def avatar_id(value):
    if not isinstance(value,str) or (value and not re.fullmatch('[0-9a-f]{64}',value)):raise ProtocolError('Invalid avatar hash')
    return value

def player_uid(value):
    if not isinstance(value,str):raise ProtocolError('Invalid stable player identity')
    value=value.lower().replace('-','').replace('{','').replace('}','')
    if not re.fullmatch('[0-9a-f]{32}',value)or value=='0'*32:raise ProtocolError('Invalid stable player identity')
    return value

class Registry:
    def __init__(self,bindings,session=None,clock=time.monotonic,ttl=20,state_path=None,identities=None):
        if not 1<=len(bindings)<=128:raise ProtocolError('Expected 1?128 player credentials')
        if session is not None and (not isinstance(session,str) or not re.fullmatch('[0-9a-f]{32}',session)):raise ProtocolError('Invalid session ID')
        self.bindings={hashlib.sha256(token.encode()).digest():player_id(pid) for token,pid in bindings.items()}
        if len(set(self.bindings.values()))!=len(self.bindings):raise ProtocolError('Duplicate player binding')
        self.identities={player_id(int(pid)):player_uid(uid)for pid,uid in (identities or {}).items()}
        if not set(self.identities).issubset(set(self.bindings.values()))or len(set(self.identities.values()))!=len(self.identities):raise ProtocolError('Invalid stable identity bindings')
        self.session=session or secrets.token_hex(16);self.clock=clock;self.ttl=ttl;self.generation=0;self.records={};self.revisions={};self.lock=threading.RLock();self.state_path=Path(state_path) if state_path else None
        if self.state_path and self.state_path.exists():
            state=json.loads(self.state_path.read_text())
            if state['session']!=self.session:raise ProtocolError('Relay state/session mismatch')
            self.generation=state['generation']+1;self.revisions={player_id(int(k)):v for k,v in state['revisions'].items()}
            self.save()
    def save(self):
        if self.state_path:
            temporary=self.state_path.with_suffix('.tmp');temporary.write_text(json.dumps({'session':self.session,'generation':self.generation,'revisions':self.revisions}));temporary.replace(self.state_path)
    def authenticate(self,token):
        if not isinstance(token,str) or len(token)>256:raise ProtocolError('Unauthorized')
        digest=hashlib.sha256(token.encode()).digest()
        for accepted,pid in self.bindings.items():
            if hmac.compare_digest(digest,accepted):return pid
        raise ProtocolError('Unauthorized')
    def expire(self):
        for pid,record in list(self.records.items()):
            if self.clock()-record['seen']>self.ttl:del self.records[pid];self.generation+=1;self.save()
    def snapshot(self,pid):
        with self.lock:
            self.expire()
            if pid in self.records:self.records[pid]['seen']=self.clock()
            return {'protocol':PROTOCOL,'session':self.session,'generation':self.generation,'nextRevision':self.revisions.get(pid,0)+1,'players':[{'playerId':key,'avatar':v['avatar'],'revision':v['revision'],**({'playerUid':self.identities[key]}if key in self.identities else {})} for key,v in sorted(self.records.items())]}
    def select(self,pid,data):
        with self.lock:
            if not isinstance(data,dict) or (type(data.get('protocol')) is not int or data.get('protocol')!=PROTOCOL) or data.get('session')!=self.session:raise ProtocolError('Wrong protocol/session')
            if set(data)!={'protocol','session','avatar','revision'}:raise ProtocolError('Unexpected selection fields')
            avatar=avatar_id(data['avatar']);revision=data['revision']
            if type(revision) is not int or not self.revisions.get(pid,0)<revision<=self.revisions.get(pid,0)+1024:raise ProtocolError('Stale or invalid revision')
            self.revisions[pid]=revision;self.records[pid]={'avatar':avatar,'revision':revision,'seen':self.clock()};self.generation+=1;self.save()
            return self.snapshot(pid)

class RelayHandler(BaseHTTPRequestHandler):
    def log_message(self,*args):pass # Never log credentials or request headers.
    def reply(self,status,value):
        raw=json.dumps(value,separators=(',',':')).encode();self.send_response(status);self.send_header('Content-Type','application/json');self.send_header('Content-Length',str(len(raw)));self.send_header('Cache-Control','no-store');self.end_headers();self.wfile.write(raw)
    def handle_request(self):
        self.connection.settimeout(5)
        try:
            authorization=self.headers.get('Authorization','')
            if not authorization.startswith('Bearer '):raise ProtocolError('Unauthorized')
            pid=self.server.registry.authenticate(authorization.removeprefix('Bearer '))
            if self.command=='GET' and self.path=='/v1/registry':return self.reply(200,self.server.registry.snapshot(pid))
            if self.command=='POST' and self.path=='/v1/select':
                length=int(self.headers.get('Content-Length','0'))
                if not 0<length<=MAX_BODY:raise ProtocolError('Request size limit')
                data=json.loads(self.rfile.read(length));return self.reply(200,self.server.registry.select(pid,data))
            self.reply(404,{'error':'Unknown endpoint'})
        except (ProtocolError,ValueError,UnicodeError) as e:self.reply(401 if str(e)=='Unauthorized' else 400,{'error':str(e)})
    do_GET=handle_request
    do_POST=handle_request

def create_server(address,registry,tls_context=None):
    class BoundedServer(ThreadingHTTPServer):
        daemon_threads=True
        block_on_close=False
        request_queue_size=16
        def __init__(self,*args):self.slots=threading.BoundedSemaphore(32);super().__init__(*args)
        def get_request(self):
            connection,address=super().get_request();connection.settimeout(5)
            return connection,address
        def process_request(self,request,address):
            if not self.slots.acquire(False):self.shutdown_request(request);return
            try:super().process_request(request,address)
            except Exception:self.slots.release();raise
        def process_request_thread(self,request,address):
            try:
                # Handshake inside the bounded worker so an idle connection cannot block accepts.
                if tls_context is not None:
                    request=tls_context.wrap_socket(request,server_side=True,do_handshake_on_connect=False)
                    request.do_handshake()
                super().process_request_thread(request,address)
            except (OSError,ssl.SSLError):
                self.shutdown_request(request)
            finally:self.slots.release()
    server=BoundedServer(address,RelayHandler);server.registry=registry;return server
