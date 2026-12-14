"""Real PostgreSQL transaction/ownership tests of the shipped mobile service routes.
Auth identities are test-only dependency stubs; production auth itself is not replaced.
"""
import asyncio,base64,json,os,sys,types,unittest
from pathlib import Path
from uuid import uuid4
from datetime import datetime,timezone,timedelta
from concurrent.futures import ThreadPoolExecutor
import psycopg
from psycopg.rows import dict_row
from fastapi import FastAPI,Request,HTTPException
ROOT=Path(__file__).resolve().parents[1]
PACKAGE=ROOT/'server/update113-mobile-experience-r1'
if not PACKAGE.exists():PACKAGE=ROOT.parent/'update113-mobile-experience-r1'
DSN=os.environ['TEST_DATABASE_URL']
from psycopg.conninfo import conninfo_to_dict
if conninfo_to_dict(DSN).get('dbname')!='mobile_test':raise RuntimeError('Refusing destructive test setup outside isolated mobile_test database')

def identity(request:Request):
    who=request.headers.get('x-test-user')
    if not who:raise HTTPException(401,'login')
    return {'id':int(who),'role':request.headers.get('x-test-role','customer'),'actor':'test:'+who}
def write(request:Request):
    if request.headers.get('x-ev-request')!='dashboard':raise HTTPException(403,'untrusted')
def role(person,*roles):
    if person['role'] not in roles:raise HTTPException(403,'forbidden')
def audit(c,actor,action,entity,details):c.execute('INSERT INTO ev2.audit(actor,action,entity) VALUES(%s,%s,%s)',(actor,action,entity))
for name,attrs in {
 'customer_api':{'customer_authenticated':identity,'limiter':types.SimpleNamespace(check=lambda *a:None)},
 'staff19':{'principal':identity,'require_role':role,'recheck':lambda *a:None},
 'admin_api':{'require_write':write,'audit':audit},
 'operations':{'lock':lambda c:c.execute('SELECT pg_advisory_xact_lock(13102026)')}
}.items():
 mod=types.ModuleType(name)
 for k,v in attrs.items():setattr(mod,k,v)
 sys.modules[name]=mod
sys.path.insert(0,str(PACKAGE/'files'))
import mobile_services113 as service
class Pool:
 def connection(self):return psycopg.connect(DSN,row_factory=dict_row)
class Store:
 pool=Pool()
 def query(self,sql,args=()):
  with self.pool.connection() as c:return c.execute(sql,args).fetchall()
app=FastAPI();app.state.store=Store();service.attach_mobile_services113(app)
async def request_async(path,method='GET',body=None,user=53,role='customer'):
 payload=json.dumps(body).encode() if body is not None else b'';sent=[];received=False
 async def receive():
  nonlocal received
  if not received:received=True;return {'type':'http.request','body':payload,'more_body':False}
  await asyncio.sleep(0.01);return {'type':'http.disconnect'}
 async def send(message):sent.append(message)
 from urllib.parse import urlsplit
 u=urlsplit(path);headers=[(b'content-type',b'application/json'),(b'x-ev-request',b'dashboard')]
 if user is not None:headers += [(b'x-test-user',str(user).encode()),(b'x-test-role',role.encode())]
 scope={'type':'http','asgi':{'version':'3.0'},'http_version':'1.1','method':method,'scheme':'https','path':u.path,'raw_path':u.path.encode(),'query_string':u.query.encode(),'root_path':'','headers':headers,'client':('127.0.0.1',123),'server':('testserver',443)}
 await app(scope,receive,send)
 status=next(m['status'] for m in sent if m['type']=='http.response.start');data=b''.join(m.get('body',b'') for m in sent if m['type']=='http.response.body')
 try:data=json.loads(data)
 except (ValueError,UnicodeError):pass
 return status,data
def request(*a,**kw):return asyncio.run(request_async(*a,**kw))
SCHEMA='''
DROP SCHEMA IF EXISTS ev2 CASCADE;CREATE SCHEMA ev2;
CREATE TABLE ev2.customers(id bigint PRIMARY KEY,full_name text,phone text);
CREATE TABLE ev2.vehicles(id bigint PRIMARY KEY,customer_id bigint REFERENCES ev2.customers,plate_number text,archived_at timestamptz);
CREATE TABLE ev2.chargers(id text PRIMARY KEY,enabled boolean);
CREATE TABLE ev2.fleet_companies(id bigint PRIMARY KEY,active boolean);
CREATE TABLE ev2.fleet_members(company_id bigint,customer_id bigint,active boolean,member_role text);
CREATE TABLE ev2.fleet_vehicles(company_id bigint,vehicle_id bigint,active boolean);
CREATE TABLE ev2.fleet_vehicle_assignments(company_id bigint,vehicle_id bigint,customer_id bigint,ends_at timestamptz);
CREATE TABLE ev2.sessions(id bigint PRIMARY KEY,charger_id text,connector_id int,status text,started_at timestamptz,stopped_at timestamptz,energy_kwh numeric,id_tag text,stop_reason text);
CREATE TABLE ev2.wallets(id bigint PRIMARY KEY,customer_id bigint);
CREATE TABLE ev2.mac_vehicle_registry(vin text PRIMARY KEY,wallet_id bigint,plate_number text);
CREATE TABLE ev2.cards(id_tag text PRIMARY KEY,wallet_id bigint);
CREATE TABLE ev2.billing_context(session_id bigint PRIMARY KEY,customer_id bigint,vehicle_plate text);
CREATE TABLE ev2.invoices(session_id bigint PRIMARY KEY,amount_jod numeric,quality text);
CREATE TABLE ev2.billing_reviews(session_id bigint PRIMARY KEY,amount_jod numeric);
CREATE TABLE ev2.charger_metadata(charger_id text PRIMARY KEY,display_name text);
CREATE TABLE ev2.queue_entries(id bigint PRIMARY KEY,state text,called_at timestamptz,charger_id text,connector_id int,expires_at timestamptz);
CREATE TABLE ev2.audit(actor text,action text,entity text);
CREATE TABLE ev2.station_promotions37(code text PRIMARY KEY,enabled boolean,title text,choices jsonb,minimum_jod numeric,start_minute int,end_minute int);
'''
class ServicesTests(unittest.TestCase):
 @classmethod
 def setUpClass(cls):
  with psycopg.connect(DSN,autocommit=True) as c:
   c.execute(SCHEMA);c.execute((PACKAGE/'files/migrations/066-mobile113.sql').read_text())
 def setUp(self):
  with app.state.store.pool.connection() as c:
   c.execute('TRUNCATE ev2.fleet_companies,ev2.fleet_members,ev2.fleet_vehicles,ev2.fleet_vehicle_assignments,ev2.queue_entries,ev2.mobile_requests113,ev2.mobile_coupons113,ev2.audit,ev2.billing_context,ev2.invoices,ev2.billing_reviews,ev2.mac_vehicle_registry,ev2.cards,ev2.sessions,ev2.charger_metadata,ev2.vehicles,ev2.customers,ev2.chargers,ev2.station_promotions37 CASCADE')
   c.execute("INSERT INTO ev2.customers VALUES(53,'Customer A','0791'),(54,'Customer B','0792');INSERT INTO ev2.vehicles VALUES(9,53,'11-1234',NULL),(10,54,'11-9999',NULL);INSERT INTO ev2.chargers VALUES('charger',true);INSERT INTO ev2.charger_metadata VALUES('charger','=formula');INSERT INTO ev2.station_promotions37 VALUES('evening_drink',true,'Drink','[\"قهوة\",\"شاي\"]',4,0,1440)")
   for sid,cid,amount,status in [(501,53,'4.002','completed'),(502,53,'2.000','completed'),(503,54,'7.000','completed'),(504,53,None,'active')]:
    c.execute('INSERT INTO ev2.sessions(id,charger_id,connector_id,status,started_at,stopped_at,energy_kwh,id_tag) VALUES(%s,\'charger\',1,%s,now(),now(),20,%s)',(sid,status,'tag'+str(sid)))
    c.execute('INSERT INTO ev2.billing_context VALUES(%s,%s,%s)',(sid,cid,'11-1234' if cid==53 else '11-9999'))
    if amount:c.execute("INSERT INTO ev2.invoices VALUES(%s,%s,'measured')",(sid,amount))
 def test_requests_ownership_idempotency_and_photo_access(self):
  rid=str(uuid4());body={'request_id':rid,'kind':'help','message':'Help me charge','session_id':501,'charger_id':'charger','photo_base64':base64.b64encode(b'\xff\xd8\xfftest').decode()}
  self.assertEqual(request('/customer/mobile/requests','POST',body)[0],200)
  self.assertEqual(request('/customer/mobile/requests','POST',body)[0],200)
  self.assertEqual(request('/customer/mobile/requests','POST',{**body,'message':'Changed payload'})[0],409)
  self.assertEqual(request('/customer/mobile/requests/'+rid+'/photo',user=54)[0],404)
  self.assertEqual(request('/customer/mobile/requests/'+rid+'/photo')[0],200)
  self.assertEqual(len(request('/customer/mobile/requests')[1]),1)
  self.assertEqual(request('/customer/mobile/requests',user=None)[0],401)
  self.assertEqual(request('/staff/mobile/requests')[0],403)
 def test_rescue_validation_and_staff_reply(self):
  b={'request_id':str(uuid4()),'kind':'rescue','message':'Need mobile charging','vehicle_id':9}
  self.assertEqual(request('/customer/mobile/requests','POST',b)[0],422)
  b.update(latitude=31.95,longitude=35.91,vehicle_id=10)
  self.assertEqual(request('/customer/mobile/requests','POST',b)[0],404)
  b['vehicle_id']=9;self.assertEqual(request('/customer/mobile/requests','POST',b)[0],200)
  status,data=request('/staff/mobile/requests/'+b['request_id']+'/review','POST',{'status':'in_progress','note':'On the way'},user=1,role='attendant')
  self.assertEqual(status,200);self.assertEqual(data['staff_note'],'On the way')
 def test_rating_only_own_completed_session_once(self):
  b={'request_id':str(uuid4()),'kind':'rating','message':'Great service','rating':5,'session_id':504}
  self.assertEqual(request('/customer/mobile/requests','POST',b)[0],409)
  b['session_id']=503;self.assertEqual(request('/customer/mobile/requests','POST',b)[0],404)
  b['session_id']=501;self.assertEqual(request('/customer/mobile/requests','POST',b)[0],200)
  b['request_id']=str(uuid4());self.assertEqual(request('/customer/mobile/requests','POST',b)[0],409)
 def test_session_totals_pagination_and_export_are_customer_scoped(self):
  status,data=request('/customer/mobile/sessions?status=completed&limit=1')
  self.assertEqual(status,200);self.assertEqual(data['summary']['count'],2);self.assertEqual(float(data['summary']['amount_jod']),6.002);self.assertEqual(len(data['items']),1)
  self.assertEqual(request('/customer/mobile/sessions?q=503')[1]['summary']['count'],0)
  self.assertEqual(request('/customer/mobile/sessions?date_from=2026-10-20&date_to=2026-10-01')[0],422)
  status,data=request('/customer/mobile/sessions?export=true');self.assertEqual(status,200);self.assertIn(b"'=formula",data);self.assertNotIn(b'11-9999',data)
 def test_coupon_eligibility_ownership_and_exactly_once_redemption(self):
  self.assertEqual(request('/customer/mobile/coupons/claim','POST',{'session_id':502})[0],409)
  self.assertEqual(request('/customer/mobile/coupons/claim','POST',{'session_id':503})[0],404)
  status,coupon=request('/customer/mobile/coupons/claim','POST',{'session_id':501});self.assertEqual(status,200)
  status,again=request('/customer/mobile/coupons/claim','POST',{'session_id':501});self.assertEqual(again['id'],coupon['id'])
  body={'coupon_id':coupon['id'],'choice':'قهوة','confirmed':True}
  self.assertEqual(request('/staff/mobile/coupons/consume','POST',body)[0],403)
  with ThreadPoolExecutor(max_workers=2) as pool:
   results=list(pool.map(lambda _:request('/staff/mobile/coupons/consume','POST',body,user=1,role='attendant')[0],range(2)))
  self.assertEqual(sorted(results),[200,409])
  with app.state.store.pool.connection() as c:self.assertEqual(c.execute("SELECT count(*) FROM ev2.audit WHERE action='mobile_coupon_consumed'").fetchone()['count'],1)
 def test_mobile_call_timeout_only_pauses_its_ticket(self):
  import ast
  tree=ast.parse((PACKAGE/'files/mobile113.py').read_text());fn=next(n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name=='expire_mobile_calls113')
  ns={'lock':lambda c:c.execute('SELECT pg_advisory_xact_lock(13102026)'),'audit':audit}
  exec(compile(ast.Module(body=[fn],type_ignores=[]),'timeout','exec'),ns)
  with app.state.store.pool.connection() as c:
   c.execute("INSERT INTO ev2.queue_entries(id,state,called_at) VALUES(700,'called',now()-interval '10 minutes'),(701,'called',now()-interval '10 minutes')")
   c.execute("INSERT INTO ev2.mobile_queue_vehicles113(queue_id,vehicle_id,connector_type) VALUES(700,9,'GBT')")
   self.assertEqual(ns['expire_mobile_calls113'](c),1)
   self.assertEqual(ns['expire_mobile_calls113'](c),0)
   self.assertEqual(c.execute('SELECT state FROM ev2.queue_entries WHERE id=700').fetchone()['state'],'paused')
   self.assertEqual(c.execute('SELECT state FROM ev2.queue_entries WHERE id=701').fetchone()['state'],'called')
   self.assertEqual(c.execute("SELECT count(*) FROM ev2.sessions WHERE status='active'").fetchone()['count'],1)
 def test_soc_estimates_require_fresh_observed_progress(self):
  now=datetime.now(timezone.utc)
  points=[(now-timedelta(minutes=5),50),(now-timedelta(minutes=3),55),(now,60)]
  result=service.estimate_soc113(points,80,now)
  self.assertTrue(result['available']);self.assertGreater(result['high_minutes'],result['low_minutes'])
  self.assertFalse(service.estimate_soc113([(now-timedelta(minutes=5),50)],80,now)['available'])
  self.assertFalse(service.estimate_soc113([(now-timedelta(minutes=8),50),(now-timedelta(minutes=6),55),(now-timedelta(minutes=4),60)],80,now)['available'])
  self.assertTrue(service.estimate_soc113(points,60,now)['reached'])
 def test_parallel_queue_estimate_never_invents_offline_capacity(self):
  import ast
  tree=ast.parse((PACKAGE/'files/mobile113.py').read_text());fn=next(n for n in tree.body if isinstance(n,ast.FunctionDef) and n.name=='estimate_wait113');ns={}
  exec(compile(ast.Module(body=[fn],type_ignores=[]),'estimate','exec'),ns)
  f=ns['estimate_wait113'];self.assertIsNone(f(0,0,[],30,10));self.assertIsNone(f(1,1,[],30,2))
  self.assertEqual(f(0,2,[],30,10)['high_minutes'],0)
  self.assertGreater(f(3,1,[],30,10)['low_minutes'],0)
 def test_rescue_accepts_only_current_assigned_fleet_driver(self):
  with app.state.store.pool.connection() as c:
   c.execute("INSERT INTO ev2.fleet_companies VALUES(1,true);INSERT INTO ev2.fleet_members VALUES(1,53,true,'driver');INSERT INTO ev2.fleet_vehicles VALUES(1,10,true);INSERT INTO ev2.fleet_vehicle_assignments VALUES(1,10,53,NULL)")
  body={'request_id':str(uuid4()),'kind':'rescue','message':'Assigned fleet car rescue','vehicle_id':10,'latitude':31.95,'longitude':35.91}
  self.assertEqual(request('/customer/mobile/requests','POST',body)[0],200)
  with app.state.store.pool.connection() as c:c.execute('UPDATE ev2.fleet_vehicle_assignments SET ends_at=now()')
  body['request_id']=str(uuid4());self.assertEqual(request('/customer/mobile/requests','POST',body)[0],404)
if __name__=='__main__':unittest.main()
