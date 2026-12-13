from palmodels.openssl import executable
import json,socket,ssl,subprocess,tempfile,threading,unittest,urllib.error
from pathlib import Path
from palmodels.multiplayer import Registry,ProtocolError,create_server
from palmodels.network_client import Client
R=Path(__file__).resolve().parents[1]
A='a'*64;B='b'*64;HA='1'*64;HB='2'*64;SESSION='f'*32
class RegistryTests(unittest.TestCase):
 def setUp(self):
  self.now=0;self.registry=Registry({A:1,B:2},SESSION,clock=lambda:self.now)
 def select(self,pid,hash,revision=1):return self.registry.select(pid,{'protocol':1,'session':SESSION,'avatar':hash,'revision':revision})
 def test_authenticated_identity_and_revisions(self):
  self.assertEqual(self.registry.authenticate(A),1)
  with self.assertRaises(ProtocolError):self.registry.authenticate('invalid')
  self.select(1,HA)
  with self.assertRaises(ProtocolError):self.select(1,HB)
  self.assertEqual(self.registry.snapshot(2)['players'][0]['playerId'],1)
 def test_claimed_player_and_session_rejected(self):
  with self.assertRaises(ProtocolError):self.registry.select(1,{'protocol':1,'session':SESSION,'avatar':HA,'revision':1,'playerId':2})
  with self.assertRaises(ProtocolError):self.registry.select(1,{'protocol':1,'session':'e'*32,'avatar':HA,'revision':1})
 def test_expiry_and_replay(self):
  self.select(1,HA);self.now=21;self.assertEqual(self.registry.snapshot(2)['players'],[])
  with self.assertRaises(ProtocolError):self.select(1,HB)
  self.select(1,HB,2)
 def test_persistent_revisions_survive_relay_restart(self):
  parent=R/'build/tests';parent.mkdir(parents=True,exist_ok=True)
  with tempfile.TemporaryDirectory(dir=parent) as temp:
   path=Path(temp)/'registry.json';one=Registry({A:1},SESSION,state_path=path)
   first=one.select(1,{'protocol':1,'session':SESSION,'avatar':HA,'revision':1})
   two=Registry({A:1},SESSION,state_path=path)
   self.assertGreater(two.snapshot(1)['generation'],first['generation']);self.assertEqual(two.snapshot(1)['nextRevision'],2)
   with self.assertRaises(ProtocolError):two.select(1,{'protocol':1,'session':SESSION,'avatar':HA,'revision':1})
 def test_path_in_hash_rejected(self):
  with self.assertRaises(ProtocolError):self.select(1,'../outside')

class ClientGuardTests(unittest.TestCase):
 def test_mismatched_game_identity_does_not_heartbeat_relay(self):
  parent=R/'build/tests';parent.mkdir(parents=True,exist_ok=True)
  with tempfile.TemporaryDirectory(dir=parent) as temp:
   root=Path(temp);(root/'network.json').write_text(json.dumps({'playerId':1}));(root/'local-player.txt').write_text('2');(root/'local.txt').write_text(HA)
   client=Client(root)
   def forbidden(*args):self.fail('Relay must not be contacted for a mismatched game identity')
   client.request=forbidden
   with self.assertRaises(ProtocolError):client.tick()

class TlsIntegrationTests(unittest.TestCase):
 def test_two_clients_switch_missing_cache_and_disconnect(self):
  parent=R/'build/tests';parent.mkdir(parents=True,exist_ok=True)
  with tempfile.TemporaryDirectory(dir=parent) as temp:
   root=Path(temp);cert=root/'cert.pem';key=root/'key.pem'
   subprocess.run([executable(),'req','-x509','-newkey','rsa:2048','-nodes','-keyout',str(key),'-out',str(cert),'-days','1','-subj','/CN=localhost','-addext','subjectAltName=DNS:localhost'],capture_output=True,check=True)
   context=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER);context.load_cert_chain(cert,key);registry=Registry({A:1,B:2},SESSION);server=create_server(('127.0.0.1',0),registry,context);thread=threading.Thread(target=server.serve_forever,daemon=True);thread.start()
   try:
    clients=[]
    for pid,token,hash in [(1,A,HA),(2,B,HB)]:
     folder=root/str(pid);folder.mkdir();(folder/'network.json').write_text(json.dumps({'endpoint':'https://localhost:'+str(server.server_port),'token':token,'session':SESSION,'playerId':pid,'caFile':str(cert)}));(folder/'local-player.txt').write_text(str(pid));(folder/'local.txt').write_text(hash)
     for h in (HA,HB):target=folder/'avatars'/h;target.mkdir(parents=True);(target/'model.pmr').write_bytes(b'fixture')
     clients.append(Client(folder))
    def poll(client):
     (client.root/'local-player.txt').touch();client.tick()
    first,second=clients
    # An accepted TCP client that never starts TLS must not stall healthy clients.
    idle=socket.create_connection(('127.0.0.1',server.server_port),timeout=2)
    try:poll(first)
    finally:idle.close()
    poll(second);poll(first)
    self.assertEqual((first.root/'players/2.txt').read_text().strip(),HB);self.assertEqual((second.root/'players/1.txt').read_text().strip(),HA)
    (second.root/'local.txt').write_text('');poll(second);poll(first);self.assertFalse((first.root/'players/2.txt').exists())
    (second.root/'local.txt').write_text('3'*64);poll(second);poll(first);self.assertTrue(json.loads((first.root/'network-status.json').read_text())['missingModels']);self.assertFalse((first.root/'players/2.txt').exists())
    # Rebind host credential slots to stable identities; live IDs may now differ.
    registry.identities={1:'1'*32,2:'2'*32}
    for client,pid in ((first,1),(second,2)):
     config=json.loads((client.root/'network.json').read_text());config['playerUid']=str(pid)*32
     (client.root/'network.json').write_text(json.dumps(config));(client.root/'local-player.txt').write_text(str(pid*101));(client.root/'local-uid.txt').write_text(str(pid)*32)
     (client.root/'network-context.txt').write_text('live-1');(client.root/'network-roster.tsv').write_text('101\tOne\t'+'1'*32+'\n202\tTwo\t'+'2'*32+'\n')
    (second.root/'local.txt').write_text(HB);poll(second);poll(first)
    self.assertEqual((first.root/'players/202.txt').read_text().strip(),HB+'\t'+'2'*32)
    for client in (first,second):
     (client.root/'network-roster.tsv').write_text('101\tOne\t'+'1'*32+'\n303\tTwo\t'+'2'*32+'\n')
    (second.root/'local-player.txt').write_text('303');poll(second);poll(first)
    self.assertFalse((first.root/'players/202.txt').exists());self.assertTrue((first.root/'players/303.txt').exists())
    first.clear();self.assertEqual(first.managed,set())
    config=json.loads((first.root/'network.json').read_text());config['token']='invalid';(first.root/'network.json').write_text(json.dumps(config))
    with self.assertRaises(urllib.error.HTTPError) as raised:poll(first)
    raised.exception.close()
    # TLS peer identity must be verified, and a rejected handshake must not stop the relay.
    config['endpoint']=config['endpoint'].replace('localhost','127.0.0.1');config['token']=A
    (first.root/'network.json').write_text(json.dumps(config))
    with self.assertRaises(urllib.error.URLError)as certificate_error:poll(first)
    self.assertIsInstance(certificate_error.exception.reason,ssl.SSLCertVerificationError)
    self.assertFalse((first.root/'network-lease.txt').exists());poll(second)
   finally:server.shutdown();server.server_close();thread.join()
if __name__=='__main__':unittest.main()
