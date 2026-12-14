import ast,json,hashlib,types,unittest
from pathlib import Path
from uuid import uuid4
from decimal import Decimal
from unittest.mock import patch
R=Path(__file__).resolve().parent
SOURCE=(R/'files/mobile113.py').read_text()
class HTTPError(Exception):
 def __init__(self,status,detail):self.status_code=status;super().__init__(detail)
class Result:
 def __init__(self,row):self.row=row
 def fetchone(self):return self.row
class Conn:
 def __init__(self,owned=True,old=None):self.owned=owned;self.old=old;self.calls=[]
 def execute(self,sql,args=()):
  self.calls.append((sql,args))
  if sql.startswith('SELECT v.id,v.plate_number'):return Result({'id':9,'plate_number':'11-1234'} if self.owned else None)
  if sql.startswith('SELECT q.customer_id'):return Result(self.old)
  return Result(None)
class MobileTests(unittest.TestCase):
 def fn(self,calls):
  fn=next(n for n in ast.parse(SOURCE).body if isinstance(n,ast.FunctionDef) and n.name=='join_vehicle_queue113')
  ns={'HTTPException':HTTPError,'lock':lambda c:None,'OperationError':ValueError,'join':lambda *a,**k:(calls.append((a,k)) or {'id':8,'ticket_number':21,'state':'waiting'})}
  exec(compile(ast.Module(body=[fn],type_ignores=[]),'mobile113','exec'),ns);return ns['join_vehicle_queue113']
 def data(self,confirmed=True):return types.SimpleNamespace(confirmed=confirmed,vehicle_id=9,connector_type='GBT',request_id=uuid4())
 def test_advisory_queue_does_not_reserve_or_issue_commands(self):
  calls=[];c=Conn();r=self.fn(calls)(c,self.data(),{'id':53})
  self.assertTrue(r['advisory_only']);self.assertEqual(r['vehicle_id'],9);self.assertEqual(calls[0][1]['customer_id'],53)
  sql=' '.join(s.lower() for s,a in c.calls)
  for forbidden in ['ev2.commands','ev2.qr_starts','ev2.wallet_holds','update ev2.connectors','update ev2.sessions','update ev2.wallets']:self.assertNotIn(forbidden,sql)
 def test_another_customers_vehicle_rejected_before_queue_join(self):
  calls=[]
  with self.assertRaises(HTTPError) as x:self.fn(calls)(Conn(owned=False),self.data(),{'id':53})
  self.assertEqual(x.exception.status_code,404);self.assertFalse(calls)
 def test_confirmation_required(self):
  calls=[]
  with self.assertRaises(HTTPError) as x:self.fn(calls)(Conn(),self.data(False),{'id':53})
  self.assertEqual(x.exception.status_code,422);self.assertFalse(calls)
 def test_reused_request_cannot_change_vehicle(self):
  calls=[];c=Conn(old={'customer_id':53,'vehicle_id':10,'connector_type':'GBT'})
  with self.assertRaises(HTTPError) as x:self.fn(calls)(c,self.data(),{'id':53})
  self.assertEqual(x.exception.status_code,409);self.assertFalse(calls)
 def test_payload_hashes(self):
  for name,h in json.loads((R/'manifest.json').read_text()).items():self.assertEqual(hashlib.sha256((R/'files'/name).read_bytes()).hexdigest(),h['after'])
 def test_start_gate_remains_independent_of_waiting_queue(self):
  source=R/'start_gate_baseline.py'
  tree=ast.parse(source.read_text());fn=next(n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name=='check_start')
  statements=[n for n in ast.walk(fn) if isinstance(n,ast.Constant) and isinstance(n.value,str)]
  self.assertFalse(any('queue_entries' in n.value for n in statements))
 def test_waiting_queue_never_blocks_start_but_wallet_rules_still_apply(self):
  # Execute the production start gate, rather than reproducing it in the test.
  tree=ast.parse((R/'start_gate_baseline.py').read_text());fn=next(n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name=='check_start')
  lm=types.ModuleType('load_manager96');lm.guard_start=lambda c,ch:None;lm.LoadError=RuntimeError
  ops=types.ModuleType('operations');ops.eligible=lambda c,card:53;ops.OperationError=ValueError
  qr=types.ModuleType('qr_charging');qr.expire=lambda c,w:None
  class C:
   def __init__(self,n):self.waiting=n
   def execute(self,sql,args=()):
    if 'queue_entries' in sql:raise AssertionError('Queue must not be consulted by the start gate')
    if 'tariff_versions' in sql:return Result({'periods':[{'price_jod':'0.19'}]})
    if 'connector_metadata' in sql:return Result({'rated_kw':150})
    if 'customers' in sql:return Result({'id':53})
    return Result(None)
  row={'id':40,'enabled':True,'kind':'customer_prepaid','customer_id':53}
  ns={'FundsError':ValueError,'wallet_row':lambda c,w:row,'uuid4':uuid4,'Decimal':Decimal,'MARGIN':Decimal('0.01'),'safety_budget':lambda k,r:Decimal(1),'available':lambda c,r:Decimal(10),'active_safety':lambda c,r:Decimal(0)}
  exec(compile(ast.Module(body=[fn],type_ignores=[]),'gate','exec'),ns)
  with patch.dict('sys.modules',{'load_manager96':lm,'operations':ops,'qr_charging':qr}):
   for waiting in (0,1,20):self.assertEqual(ns['check_start'](C(waiting),{'wallet_id':40},'charger',1,None)['max_kw'],150)
   row['enabled']=False
   with self.assertRaises(ValueError):ns['check_start'](C(20),{'wallet_id':40},'charger',1,None)
   row['enabled']=True;ns['available']=lambda c,r:Decimal(0)
   with self.assertRaises(ValueError):ns['check_start'](C(20),{'wallet_id':40},'charger',1,None)

if __name__=='__main__':unittest.main()
