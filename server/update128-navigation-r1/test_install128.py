from pathlib import Path
import importlib.util,tempfile,unittest
spec=importlib.util.spec_from_file_location('apply128',Path(__file__).with_name('apply128.py'));m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
class Installer(unittest.TestCase):
 def setUp(self):
  self.tmp=tempfile.TemporaryDirectory();self.addCleanup(self.tmp.cleanup);self.site=Path(self.tmp.name);s=self.site/'static';s.mkdir();(s/'index.html').write_text('<html><head><script src="/colors127.js"></script><link rel="stylesheet" href="/update108.css?v=108"></head><body><nav id="navigation"></nav><div id="content"></div><button id="menu-button"></button><script src="/update108.js?v=108" defer></script><script src="/update126.js"></script></body></html>');(s/'app.js').write_text('const pages={};const renderers={};async function load(){}');(s/'latest129.js').write_bytes(b'preserve this newer file');(s/'update108.js').write_bytes(b'/* old navigation */');(s/'update108.css').write_bytes(b'/* current color palette */')
 def snapshot(self):return {p.name:p.read_bytes() for p in (self.site/'static').iterdir() if p.is_file()}
 def test_additive_and_exact_rollback(self):
  original=self.snapshot();backup=m.install(self.site);new=self.snapshot();self.assertEqual(new['latest129.js'],original['latest129.js']);self.assertEqual(new['app.js'],original['app.js']);self.assertIn(b'colors127.js',new['index.html']);self.assertIn(b'update126.js',new['index.html']);self.assertIn(b'/update108.js?v=108&navigation128=128-r1',new['index.html']);self.assertTrue(new['update108.js'].startswith(original['update108.js']));self.assertTrue(new['update108.css'].startswith(original['update108.css']));self.assertNotIn(b'<script src="/navigation128',new['index.html']);self.assertEqual(m.install(self.site),None);m.rollback(self.site,backup);self.assertEqual(self.snapshot(),original)
 def test_conflict_rejected_without_writes(self):
  (self.site/'static/navigation128.js').write_bytes(b'other version');original=self.snapshot()
  with self.assertRaises(ValueError):m.install(self.site)
  self.assertEqual(self.snapshot(),original)
 def test_copy_failure_restores_previous_files(self):
  original=self.snapshot();real=m.atomic;failed=False
  def fail_once(path,data,mode=0o644):
   nonlocal failed
   if path.name=='index.html' and not failed:failed=True;raise OSError('simulated disk failure')
   return real(path,data,mode)
  m.atomic=fail_once
  try:
   with self.assertRaises(OSError):m.install(self.site)
  finally:m.atomic=real
  self.assertEqual(self.snapshot(),original)
 def test_rollback_does_not_overwrite_a_later_update(self):
  backup=m.install(self.site);p=self.site/'static/index.html';p.write_bytes(p.read_bytes()+b'new update');original=self.snapshot()
  with self.assertRaises(ValueError):m.rollback(self.site,backup)
  self.assertEqual(self.snapshot(),original)
if __name__=='__main__':unittest.main(verbosity=2)
