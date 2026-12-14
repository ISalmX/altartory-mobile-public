import hashlib,importlib.util,json,shutil,tempfile,unittest
from pathlib import Path
from unittest.mock import patch
P=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location('installer116',P/'apply116.py');mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod)
class Update116(unittest.TestCase):
 def test_payload_integrity_and_113_guard(self):
  m=json.loads((P/'manifest.json').read_text())
  for n,h in m['files'].items():self.assertEqual(mod.digest(P/'files'/n),h['after'],n)
  self.assertEqual(set(m['guards']),{'accounting.py','mobile113.py','mobile_services113.py','migrations/066-mobile113.sql'})
  api=(P/'files/api.py').read_text();self.assertEqual(api.count('attach_services116(app)'),1)
  service=(P/'files/services116.py').read_text()
  for forbidden in ['UPDATE ev2.wallets','INSERT INTO ev2.commands','RemoteStartTransaction','RemoteStopTransaction']:
   self.assertNotIn(forbidden,service)
 def test_installer_rejects_every_difference_before_writing(self):
  with tempfile.TemporaryDirectory() as td:
   root=Path(td);(root/'api.py').write_text('unknown custom version')
   with self.assertRaisesRegex(RuntimeError,'Baseline differs'):mod.apply(root)
   self.assertEqual((root/'api.py').read_text(),'unknown custom version');self.assertFalse((root/'backups').exists())
 def test_copy_failure_restores_old_files(self):
  with tempfile.TemporaryDirectory() as td:
   root=Path(td);(root/'api.py').write_text('previous');backup=root/'backup'
   fake={'files':{'api.py':{'after':'different'},'services116.py':{'after':'new'}}}
   real=shutil.copy2
   def copy(src,dst):
    if str(dst).endswith('services116.py.116-tmp'):raise OSError('simulated disk failure')
    return real(src,dst)
   with patch.object(mod,'check',return_value=fake),patch.object(mod.shutil,'copy2',side_effect=copy):
    with self.assertRaisesRegex(OSError,'disk failure'):mod.apply(root,backup)
   self.assertEqual((root/'api.py').read_text(),'previous');self.assertFalse((root/'services116.py').exists())
if __name__=='__main__':unittest.main()
