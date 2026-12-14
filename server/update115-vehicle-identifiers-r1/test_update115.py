from pathlib import Path
import hashlib,json,sys,types,unittest,importlib.util
ROOT=Path(__file__).resolve().parent
class Tests(unittest.TestCase):
 def test_payload_integrity(self):
  for n,h in json.loads((ROOT/'manifest.json').read_text()).items():self.assertEqual(hashlib.sha256((ROOT/'files'/n).read_bytes()).hexdigest(),h['after'])
 def test_identifier_formats(self):
  from fastapi import HTTPException
  sys.modules.setdefault('admin_api',types.SimpleNamespace(require_write=lambda:None,audit=lambda *a:None));sys.modules.setdefault('operations',types.SimpleNamespace(lock=lambda *a:None))
  spec=importlib.util.spec_from_file_location('vehicle115unit',ROOT/'files/vehicle_registry76.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
  for value in ['90.12.A1.70.05.9F','90:12:A1:70:05:9F','90-12-A1-70-05-9F','9012A170059F','9012.A170.059F','wdbfa67e1rf086651']:
   self.assertEqual(m.vehicle_identifier115(value),value.upper())
  for value in ['90.12.A1.70.05.GF','90.12:A1.70.05.9F','','ABC','WDBFA67E1RF08665I','90.12.A1.70.05.9F/other']:
   with self.assertRaises(HTTPException):m.vehicle_identifier115(value)
  self.assertEqual(m.identifier_key115('90.12.A1.70.05.9F'),'9012A170059F')
 def test_real_bundle_contains_renderer(self):
  renderer=(ROOT/'files/static/update76.js').read_text();bundle=(ROOT/'files/static/update11.js').read_text()
  self.assertEqual(bundle.count(renderer),1);self.assertIn('تعديل رقم الشصي',renderer);self.assertIn('expected_identifier',renderer);self.assertIn('confirmed:true',renderer)
  self.assertIn('/update11.js?v=115-r1',(ROOT/'files/static/index.html').read_text())
if __name__=='__main__':unittest.main()
