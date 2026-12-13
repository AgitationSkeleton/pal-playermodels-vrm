"""Set up a host-approved shared-cache appearance relay and client credentials."""
from pathlib import Path
import argparse,ipaddress,json,re,secrets,ssl,subprocess,sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from palmodels.multiplayer import Registry,create_server,player_id,player_uid
from palmodels.openssl import executable
R=Path(__file__).resolve().parents[1]
p=argparse.ArgumentParser();sub=p.add_subparsers(dest='action',required=True)
setup=sub.add_parser('setup');setup.add_argument('--players',nargs='+',type=int,required=True);setup.add_argument('--hostname',default='localhost');setup.add_argument('--port',type=int,default=28746);setup.add_argument('--uid-bindings',type=Path,help='Private JSON mapping credential slots to Palworld PlayerUId values')
serve=sub.add_parser('serve');serve.add_argument('--config',type=Path,default=R/'runtime/multiplayer/relay.json');serve.add_argument('--bind',default='127.0.0.1')
status=sub.add_parser('status');status.add_argument('--runtime',type=Path,default=R/'runtime')

a=p.parse_args()
if a.action=='status':
 from palmodels.network_client import diagnostics
 print(json.dumps(diagnostics(a.runtime),indent=2));raise SystemExit(0)
if a.action=='setup':
 folder=R/'runtime/multiplayer';folder.mkdir(parents=True,exist_ok=True);config=folder/'relay.json'
 if config.exists():raise SystemExit('Existing session retained; choose a new workspace to create another')
 if len(set(a.players))!=len(a.players):raise SystemExit('Player IDs must be distinct')
 if not 1<=a.port<=65535:raise SystemExit('Invalid relay port')
 try:ipaddress.ip_address(a.hostname);san='IP:'+a.hostname
 except ValueError:
  if not re.fullmatch('[A-Za-z0-9.-]{1,253}',a.hostname):raise SystemExit('Invalid hostname')
  san='DNS:'+a.hostname
 identities={int(k):player_uid(v)for k,v in json.loads(a.uid_bindings.read_text()).items()}if a.uid_bindings else {}
 if identities and set(identities)!=set(a.players):raise SystemExit('UID bindings must cover exactly the configured credential slots')
 tokens={secrets.token_hex(32):player_id(pid) for pid in a.players};cert=folder/'relay-cert.pem';key=folder/'relay-key.pem'
 subprocess.run([executable(),'req','-x509','-newkey','rsa:3072','-nodes','-keyout',str(key),'-out',str(cert),'-days','365','-subj','/CN='+a.hostname,'-addext','subjectAltName='+san],check=True,capture_output=True)
 session=secrets.token_hex(16);Registry(tokens,session,identities=identities);config.write_text(json.dumps({'port':a.port,'session':session,'tokens':tokens,'identities':identities,'cert':str(cert),'key':str(key)},indent=2))
 for token,pid in tokens.items():
  client=folder/('client-'+str(pid));client.mkdir();(client/'network.json').write_text(json.dumps({'endpoint':'https://'+a.hostname+':'+str(a.port),'token':token,'session':session,'playerId':pid,**({'playerUid':identities[pid]}if pid in identities else {}),'caFile':'relay-cert.pem'},indent=2));(client/'relay-cert.pem').write_bytes(cert.read_bytes())
 print('Created private per-player credentials under runtime/multiplayer; no tokens printed.')
else:
 config=json.loads(a.config.read_text());context=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER);context.minimum_version=ssl.TLSVersion.TLSv1_2;context.load_cert_chain(config['cert'],config['key']);server=create_server((a.bind,config['port']),Registry(config['tokens'],config['session'],state_path=a.config.with_name('registry-state.json'),identities=config.get('identities')),context)
 print('Appearance relay listening at',a.bind,config['port'],flush=True)
 try:server.serve_forever()
 finally:server.server_close()
