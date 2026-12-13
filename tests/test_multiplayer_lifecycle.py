import json,os,ssl,tempfile,time,unittest,urllib.error
from pathlib import Path
from unittest.mock import patch
from palmodels.multiplayer import Registry,ProtocolError
from palmodels.network_client import Client,diagnostics
A='a'*64;B='b'*64;HA='1'*64;HB='2'*64;U='1'*32;V='2'*32;SESSION='f'*32
class LifecycleTests(unittest.TestCase):
 def setUp(self):
  self.temp=tempfile.TemporaryDirectory();self.addCleanup(self.temp.cleanup);self.root=Path(self.temp.name)
  self.config={'playerId':1,'playerUid':U,'session':SESSION,'token':A,'endpoint':'https://localhost:28746','caFile':'cert.pem'}
  self.write('network.json',json.dumps(self.config));self.write('local-player.txt','101');self.write('local-uid.txt',U);self.write('network-context.txt','world-1');self.write('local.txt',HA);self.roster()
  for h in (HA,HB):self.write('avatars/'+h+'/model.pmr','fixture')
  self.registry=Registry({A:1,B:2},SESSION,identities={1:U,2:V});self.registry.select(2,{'protocol':1,'session':SESSION,'avatar':HB,'revision':1})
  self.client=Client(self.root)
  self.client.request=lambda c,p,data=None:self.registry.select(1,data)if data is not None else self.registry.snapshot(1)
 def write(self,name,value):
  p=self.root/name;p.parent.mkdir(parents=True,exist_ok=True);p.write_text(value)
 def roster(self,peer=202):self.write('network-roster.tsv','101\tLocal\t'+U+'\n'+str(peer)+'\tPeer\t'+V+'\n')
 def connected(self):self.client.tick();self.assertTrue((self.root/'players/202.txt').exists())
 def fail(self,error):
  def request(*args):raise error
  self.client.request=request
 def test_stable_identity_maps_live_ids_and_reconnect(self):
  self.connected();self.assertEqual((self.root/'players/202.txt').read_text().strip(),HB+'\t'+V)
  self.roster(303);self.client.tick();self.assertFalse((self.root/'players/202.txt').exists());self.assertTrue((self.root/'players/303.txt').exists())
 def test_wrong_local_identity_clears_without_request(self):
  self.connected();self.write('local-uid.txt',V);self.fail(AssertionError('must not contact relay'))
  with self.assertRaises(ProtocolError):self.client.tick()
  self.assertFalse((self.root/'network-lease.txt').exists())
 def test_ambiguous_roster_rejected(self):
  self.connected();self.write('network-roster.tsv','101\tLocal\t'+U+'\n202\tPeer\t'+U)
  with self.assertRaises(ProtocolError):self.client.tick()
  self.assertFalse((self.root/'players/202.txt').exists())
 def test_transient_failure_keeps_unextended_lease_then_expires(self):
  self.connected();lease=(self.root/'network-lease.txt').read_text();self.fail(urllib.error.URLError('offline'));last=self.client.last_success
  with self.assertRaises(urllib.error.URLError):self.client.tick()
  self.assertEqual((self.root/'network-lease.txt').read_text(),lease)
  with patch('palmodels.network_client.time.monotonic',return_value=last+9):
   with self.assertRaises(urllib.error.URLError):self.client.tick()
  self.assertFalse((self.root/'players/202.txt').exists())
 def test_authentication_failure_is_immediate(self):
  self.connected();self.fail(urllib.error.HTTPError('https://localhost',401,'Unauthorized',{},None))
  with self.assertRaises(urllib.error.HTTPError)as raised:self.client.tick()
  raised.exception.close()
  self.assertFalse((self.root/'network-lease.txt').exists())
 def test_world_change_prevents_failure_grace(self):
  self.connected();self.write('network-context.txt','world-2');self.fail(urllib.error.URLError('offline'))
  with self.assertRaises(urllib.error.URLError):self.client.tick()
  self.assertFalse((self.root/'network-lease.txt').exists())
 def test_identity_change_during_request(self):
  original=self.client.request
  def request(*args):
   result=original(*args);self.write('network-context.txt','world-2');return result
  self.client.request=request
  with self.assertRaises(ProtocolError):self.client.tick()
  self.assertFalse((self.root/'network-lease.txt').exists())
 def test_missing_cache_recovers(self):
  (self.root/'avatars'/HB/'model.pmr').unlink();self.client.tick();self.assertFalse((self.root/'players/202.txt').exists())
  self.write('avatars/'+HB+'/model.pmr','fixture');self.connected()
 def test_stale_heartbeat_clears(self):
  self.connected();os.utime(self.root/'local-player.txt',(0,0))
  with self.assertRaises(ProtocolError):self.client.tick()
  self.assertFalse((self.root/'network-lease.txt').exists())
 def test_restart_cleans_managed_mappings(self):
  self.connected();other=Client(self.root);other.clear();self.assertFalse((self.root/'players/202.txt').exists())
 def test_malformed_registry_rejected(self):
  for data in (None,{'protocol':True},{'protocol':1,'session':SESSION,'generation':0,'nextRevision':True,'players':[]}):
   with self.assertRaises(ProtocolError):self.client.validate(data,self.config)
 def test_diagnostics_omit_identity_and_credentials(self):
  self.connected();result=json.dumps(diagnostics(self.root));self.assertNotIn(A,result);self.assertNotIn(U,result);self.assertNotIn('endpoint',result)
 def test_duplicate_host_identity_rejected(self):
  with self.assertRaises(ProtocolError):Registry({A:1,B:2},SESSION,identities={1:U,2:U})
 def during_request(self,action):
  original=self.client.request
  def request(*args):
   result=original(*args);action();return result
  self.client.request=request
 def test_configuration_change_during_request_clears(self):
  self.connected();self.during_request(lambda:self.write('network.json',json.dumps({**self.config,'session':'e'*32})))
  with self.assertRaises(ProtocolError):self.client.tick()
  self.assertFalse((self.root/'network-lease.txt').exists())
 def test_configuration_removed_during_request_clears(self):
  self.connected();self.during_request(lambda:(self.root/'network.json').unlink())
  with self.assertRaises(ProtocolError):self.client.tick()
  self.assertFalse((self.root/'players/202.txt').exists())
 def test_heartbeat_expiring_during_request_clears(self):
  self.connected();self.during_request(lambda:os.utime(self.root/'local-player.txt',(0,0)))
  with self.assertRaises(ProtocolError):self.client.tick()
  self.assertFalse((self.root/'network-lease.txt').exists())
 def test_roster_expiring_during_request_clears(self):
  self.connected();self.during_request(lambda:os.utime(self.root/'network-roster.tsv',(0,0)))
  with self.assertRaises(ProtocolError):self.client.tick()
  self.assertFalse((self.root/'network-lease.txt').exists())
 def test_roster_changing_during_request_clears(self):
  self.connected();self.during_request(lambda:self.roster(303))
  with self.assertRaises(ProtocolError):self.client.tick()
  self.assertFalse((self.root/'network-lease.txt').exists())
 def test_certificate_failure_has_no_transport_grace(self):
  self.connected();self.fail(urllib.error.URLError(ssl.SSLCertVerificationError(1,'fixture certificate rejected')))
  with self.assertRaises(urllib.error.URLError):self.client.tick()
  self.assertFalse((self.root/'network-lease.txt').exists())
 def test_unacknowledged_selection_rejected(self):
  self.registry.select(1,{'protocol':1,'session':SESSION,'avatar':HB,'revision':1})
  self.client.request=lambda *args:self.registry.snapshot(1)
  with self.assertRaisesRegex(ProtocolError,'acknowledge'):self.client.tick()
  self.assertFalse((self.root/'network-lease.txt').exists())
 def test_disabling_network_updates_diagnostics(self):
  self.connected();(self.root/'network.json').unlink();self.client.tick()
  self.assertEqual(diagnostics(self.root)['state'],'disabled');self.assertFalse((self.root/'network-lease.txt').exists())
 def test_transport_failure_after_configuration_change_has_no_grace(self):
  self.connected()
  def request(*args):
   self.write('network.json',json.dumps({**self.config,'session':'e'*32}));raise urllib.error.URLError('offline')
  self.client.request=request
  with self.assertRaises(urllib.error.URLError):self.client.tick()
  self.assertFalse((self.root/'network-lease.txt').exists())
 def test_transport_failure_after_heartbeat_expiry_has_no_grace(self):
  self.connected()
  def request(*args):
   os.utime(self.root/'local-player.txt',(0,0));raise urllib.error.URLError('offline')
  self.client.request=request
  with self.assertRaises(urllib.error.URLError):self.client.tick()
  self.assertFalse((self.root/'network-lease.txt').exists())
if __name__=='__main__':unittest.main()
