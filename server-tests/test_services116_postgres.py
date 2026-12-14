"""116 tests run only against disposable PostgreSQL mobile_test, with real SQL."""
import asyncio,sys,unittest
from pathlib import Path
from uuid import uuid4
import httpx
from fastapi import FastAPI
import test_services113_postgres as baseline
ROOT=Path(__file__).resolve().parents[1]
P=ROOT/'server/update116-services-parity-r1'
sys.path.insert(0,str(P/'files'))
import services116
app=FastAPI();app.state.store=baseline.Store()
baseline.service.attach_mobile_services113(app);services116.attach_services116(app)
async def req_async(path,method='GET',body=None,user=53,role='customer'):
 headers={'x-ev-request':'dashboard'}
 if user is not None:headers.update({'x-test-user':str(user),'x-test-role':role})
 async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app),base_url='https://testserver') as client:
  return await client.request(method,path,json=body,headers=headers)
def req(*a,**kw):return asyncio.run(req_async(*a,**kw))
class Services116(unittest.TestCase):
 @classmethod
 def setUpClass(cls):baseline.ServicesTests.setUpClass()
 def setUp(self):baseline.ServicesTests.setUp(self)
 def make_request(self,kind='rescue',user=53):
  b={'request_id':str(uuid4()),'kind':kind,'message':'Please help with charging'}
  if kind=='rescue':b.update(vehicle_id=9,latitude=31.95,longitude=35.91)
  r=req('/customer/mobile/requests','POST',b,user=user);self.assertEqual(r.status_code,200,r.text);return r.json()
 def test_staff_only_center_and_lookup(self):
  self.make_request()
  for route in ['/staff/service-center116','/staff/coupon-history116']:
   self.assertEqual(req(route,user=None).status_code,401)
   for role in ['customer','customer_vip','accountant']:self.assertEqual(req(route,role=role).status_code,403)
   for role in ['owner','manager','attendant']:self.assertEqual(req(route,user=1,role=role).status_code,200)
 def test_filters_vehicle_join_and_shared_reply(self):
  r=self.make_request();self.make_request('help',54)
  data=req('/staff/service-center116?kind=rescue&status=new&q=11-1234',user=1,role='attendant').json()
  self.assertEqual(data['total'],1);self.assertEqual(data['items'][0]['vehicle_id'],9);self.assertEqual(data['items'][0]['phone'],'0791')
  update=req('/staff/mobile/requests/'+r['id']+'/review','POST',{'status':'in_progress','note':'Staff accepted'},user=1,role='attendant');self.assertEqual(update.status_code,200)
  own=req('/customer/mobile/requests').json();self.assertEqual(own[0]['staff_note'],'Staff accepted');self.assertEqual(len(own),1)
  self.assertEqual(req('/staff/service-center116?status=new&kind=rescue',user=1,role='manager').json()['total'],0)
 def test_pagination_injection_and_validation(self):
  self.make_request()
  with app.state.store.pool.connection() as c:
   c.execute("INSERT INTO ev2.mobile_requests113(id,customer_id,kind,message,payload_hash) SELECT md5(g::text)::uuid,53,'help','Generated request','hash' FROM generate_series(1,52) g")
  r=req('/staff/service-center116?kind=help&offset=50',user=1,role='owner').json();self.assertEqual(r['total'],52);self.assertEqual(len(r['items']),2)
  self.assertEqual(req('/staff/service-center116?q=%27%20OR%201%3D1--',user=1,role='owner').json()['total'],0)
  self.assertEqual(req('/staff/service-center116?offset=-1',user=1,role='owner').status_code,422)
  self.assertEqual(req('/staff/service-center116?kind=invalid',user=1,role='owner').status_code,422)
 def test_coupon_svg_ownership_and_shared_use(self):
  coupon=req('/customer/mobile/coupons/claim','POST',{'session_id':501});self.assertEqual(coupon.status_code,200,coupon.text);cid=coupon.json()['id']
  path='/customer/coupons116/'+cid+'/qr.svg'
  self.assertEqual(req(path,user=None).status_code,401);self.assertEqual(req(path,user=54).status_code,404)
  qr=req(path);self.assertEqual(qr.status_code,200);self.assertIn('<svg',qr.text);self.assertEqual(qr.headers['cache-control'],'no-store')
  hist=req('/staff/coupon-history116?q=501',user=1,role='attendant').json();self.assertEqual(hist['total'],1);self.assertEqual(hist['items'][0]['id'],cid)
  body={'coupon_id':cid,'choice':'قهوة','confirmed':True}
  self.assertEqual(req('/staff/mobile/coupons/consume','POST',body,user=1,role='attendant').status_code,200)
  self.assertEqual(req('/staff/mobile/coupons/consume','POST',body,user=1,role='attendant').status_code,409)
  self.assertEqual(req('/staff/coupon-history116',user=1,role='owner').json()['items'][0]['used_choice'],'قهوة')
 def test_assets_block_escape_and_keep_auth_private(self):
  self.assertEqual(req('/assets116/unknown.py').status_code,404)
  self.assertEqual(req('/assets116/vendor116/%2e%2e/%2e%2e/services116.py').status_code,404)
if __name__=='__main__':unittest.main()
