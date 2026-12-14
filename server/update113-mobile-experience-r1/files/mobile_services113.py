"""Customer service requests, session reports and drink coupons; no charger control."""
from uuid import UUID,uuid4
from datetime import datetime,date,time,timedelta,timezone
from zoneinfo import ZoneInfo
from decimal import Decimal
from typing import Literal
import base64,hashlib,json,csv,io
from fastapi import Depends,HTTPException,Query,Response
from pydantic import BaseModel,Field,model_validator
from psycopg.types.json import Jsonb
from customer_api import customer_authenticated,limiter
from staff19 import principal,require_role,recheck
from admin_api import require_write,audit
from operations import lock

OWN_SESSION="""(b.customer_id=%s OR EXISTS(SELECT 1 FROM ev2.mac_vehicle_registry mr JOIN ev2.wallets mw ON mw.id=mr.wallet_id WHERE mr.vin=s.id_tag AND mw.customer_id=%s) OR EXISTS(SELECT 1 FROM ev2.cards mc JOIN ev2.wallets mw ON mw.id=mc.wallet_id WHERE mc.id_tag=s.id_tag AND mw.customer_id=%s))"""
SESSION_FROM=""" FROM ev2.sessions s LEFT JOIN ev2.billing_context b ON b.session_id=s.id
 LEFT JOIN ev2.mac_vehicle_registry mv ON mv.vin=s.id_tag
 LEFT JOIN ev2.invoices i ON i.session_id=s.id LEFT JOIN ev2.billing_reviews r ON r.session_id=s.id
 LEFT JOIN ev2.charger_metadata cm ON cm.charger_id=s.charger_id """

def own_session(c,session_id,customer_id):
    return c.execute('SELECT s.id,s.status,s.started_at,s.charger_id,s.connector_id,coalesce(r.amount_jod,i.amount_jod) amount_jod,i.quality,r.amount_jod AS reviewed_amount'+SESSION_FROM+' WHERE s.id=%s AND '+OWN_SESSION,(session_id,customer_id,customer_id,customer_id)).fetchone()

def decoded_photo(value):
    if not value:return None,None
    try:data=base64.b64decode(value,validate=True)
    except (ValueError,TypeError):raise HTTPException(422,'ملف الصورة غير صالح')
    if len(data)>1500000:raise HTTPException(422,'الصورة أكبر من الحجم المسموح 1.5 ميغابايت')
    mime='image/jpeg' if data.startswith(b'\xff\xd8\xff') else 'image/png' if data.startswith(b'\x89PNG\r\n\x1a\n') else None
    if not mime:raise HTTPException(422,'استخدم صورة JPEG أو PNG')
    return data,mime

class ServiceRequest113(BaseModel):
    request_id:UUID
    kind:Literal['help','rescue','rating']
    message:str=Field(min_length=5,max_length=3000)
    charger_id:str|None=Field(default=None,max_length=100)
    session_id:int|None=Field(default=None,gt=0)
    vehicle_id:int|None=Field(default=None,gt=0)
    latitude:float|None=Field(default=None,ge=-90,le=90)
    longitude:float|None=Field(default=None,ge=-180,le=180)
    rating:int|None=Field(default=None,ge=1,le=5)
    photo_base64:str|None=Field(default=None,max_length=2000000)
    @model_validator(mode='after')
    def valid(self):
        if self.kind=='rescue' and (self.latitude is None or self.longitude is None or self.vehicle_id is None):raise ValueError('حدد موقعك وسيارتك لطلب الإنقاذ')
        if self.kind=='rating' and (self.rating is None or self.session_id is None):raise ValueError('التقييم يحتاج جلسة وعدد نجوم')
        if (self.latitude is None)!=(self.longitude is None):raise ValueError('أكمل إحداثيات الموقع')
        return self
class Review113(BaseModel):
    status:Literal['in_progress','resolved','rejected']
    note:str=Field(default='',max_length=1000)
class Claim113(BaseModel):session_id:int=Field(gt=0)
class Consume113(BaseModel):
    coupon_id:UUID
    choice:str=Field(min_length=1,max_length=100)
    confirmed:bool=False

REQUEST_FIELDS='id,kind,message,charger_id,session_id,vehicle_id,latitude,longitude,rating,status,staff_note,created_at,updated_at,(photo IS NOT NULL) AS has_photo'

def attach_mobile_services113(app):
    @app.post('/customer/mobile/requests',dependencies=[Depends(require_write)])
    def create(data:ServiceRequest113,person=Depends(customer_authenticated)):
        limiter.check('mobile-request:'+str(person['id']),20,3600)
        photo,mime=decoded_photo(data.photo_base64)
        normalized=data.model_dump(mode='json');normalized.pop('request_id');fingerprint=hashlib.sha256(json.dumps(normalized,sort_keys=True,separators=(',',':')).encode()).hexdigest()
        with app.state.store.pool.connection() as c:
            lock(c)
            old=c.execute('SELECT '+REQUEST_FIELDS+',customer_id,payload_hash FROM ev2.mobile_requests113 WHERE id=%s',(data.request_id,)).fetchone()
            if old:
                if old['customer_id']!=person['id'] or old['payload_hash']!=fingerprint:raise HTTPException(409,'معرف الطلب مستخدم لبيانات أخرى')
                return {k:v for k,v in old.items() if k not in ('customer_id','payload_hash')}
            if data.session_id:
                session=own_session(c,data.session_id,person['id'])
                if not session:raise HTTPException(404,'الجلسة غير موجودة في حسابك')
                if data.kind=='rating' and session['status']!='completed':raise HTTPException(409,'يمكن تقييم جلسة مكتملة فقط')
                if data.kind=='rating' and c.execute("SELECT id FROM ev2.mobile_requests113 WHERE kind='rating' AND customer_id=%s AND session_id=%s",(person['id'],data.session_id)).fetchone():raise HTTPException(409,'تم تقييم هذه الجلسة سابقًا')
            if data.vehicle_id and not c.execute("""SELECT v.id FROM ev2.vehicles v WHERE v.id=%s AND v.archived_at IS NULL AND
              (v.customer_id=%s OR EXISTS(SELECT 1 FROM ev2.fleet_vehicle_assignments fa
               JOIN ev2.fleet_vehicles fv ON fv.vehicle_id=fa.vehicle_id AND fv.company_id=fa.company_id AND fv.active
               JOIN ev2.fleet_companies f ON f.id=fa.company_id AND f.active
               JOIN ev2.fleet_members fm ON fm.company_id=fa.company_id AND fm.customer_id=fa.customer_id AND fm.active AND fm.member_role='driver'
               WHERE fa.vehicle_id=v.id AND fa.customer_id=%s AND fa.ends_at IS NULL))""",(data.vehicle_id,person['id'],person['id'])).fetchone():raise HTTPException(404,'السيارة غير موجودة في حسابك أو غير معيّنة لك كسائق')
            if data.charger_id and not c.execute('SELECT id FROM ev2.chargers WHERE id=%s AND enabled',(data.charger_id,)).fetchone():raise HTTPException(404,'الشاحن غير موجود')
            row=c.execute('''INSERT INTO ev2.mobile_requests113(id,customer_id,kind,message,charger_id,session_id,vehicle_id,latitude,longitude,rating,photo,photo_mime,payload_hash)
             VALUES(%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s) RETURNING '''+REQUEST_FIELDS,
             (data.request_id,person['id'],data.kind,data.message.strip(),data.charger_id,data.session_id,data.vehicle_id,data.latitude,data.longitude,data.rating,photo,mime,fingerprint)).fetchone()
            audit(c,'customer:'+str(person['id']),'mobile_request_created',str(data.request_id),{'kind':data.kind,'session_id':data.session_id})
            return row

    @app.get('/customer/mobile/requests')
    def requests(limit:int=Query(25,ge=1,le=100),offset:int=Query(0,ge=0),person=Depends(customer_authenticated)):
        return app.state.store.query('SELECT '+REQUEST_FIELDS+' FROM ev2.mobile_requests113 WHERE customer_id=%s ORDER BY created_at DESC,id DESC LIMIT %s OFFSET %s',(person['id'],limit,offset))

    @app.get('/staff/mobile/requests')
    def staff_requests(status:Literal['new','in_progress','resolved','rejected']|None=None,person=Depends(principal)):
        require_role(person,'owner','manager','attendant')
        return app.state.store.query('''SELECT x.id,x.kind,x.message,x.charger_id,x.session_id,x.vehicle_id,x.latitude,x.longitude,x.rating,x.status,x.staff_note,x.created_at,x.updated_at,(x.photo IS NOT NULL) AS has_photo,c.full_name,c.phone
         FROM ev2.mobile_requests113 x JOIN ev2.customers c ON c.id=x.customer_id WHERE (%s::text IS NULL OR x.status=%s) ORDER BY x.created_at DESC LIMIT 300''',(status,status))

    @app.post('/staff/mobile/requests/{request_id}/review',dependencies=[Depends(require_write)])
    def review(request_id:UUID,data:Review113,person=Depends(principal)):
        require_role(person,'owner','manager','attendant')
        with app.state.store.pool.connection() as c:
            recheck(c,person)
            row=c.execute('UPDATE ev2.mobile_requests113 SET status=%s,staff_note=%s,updated_at=now(),updated_by=%s WHERE id=%s RETURNING '+REQUEST_FIELDS,(data.status,data.note.strip(),person['actor'],request_id)).fetchone()
            if not row:raise HTTPException(404,'الطلب غير موجود')
            audit(c,person['actor'],'mobile_request_updated',str(request_id),{'status':data.status});return row

    @app.get('/customer/mobile/requests/{request_id}/photo')
    def photo_customer(request_id:UUID,person=Depends(customer_authenticated)):
        rows=app.state.store.query('SELECT photo,photo_mime FROM ev2.mobile_requests113 WHERE id=%s AND customer_id=%s',(request_id,person['id']))
        if not rows or not rows[0]['photo']:raise HTTPException(404,'الصورة غير موجودة')
        return Response(bytes(rows[0]['photo']),media_type=rows[0]['photo_mime'],headers={'Cache-Control':'no-store','X-Content-Type-Options':'nosniff'})

    @app.get('/staff/mobile/requests/{request_id}/photo')
    def photo_staff(request_id:UUID,person=Depends(principal)):
        require_role(person,'owner','manager','attendant')
        rows=app.state.store.query('SELECT photo,photo_mime FROM ev2.mobile_requests113 WHERE id=%s',(request_id,))
        if not rows or not rows[0]['photo']:raise HTTPException(404,'الصورة غير موجودة')
        return Response(bytes(rows[0]['photo']),media_type=rows[0]['photo_mime'],headers={'Cache-Control':'no-store','X-Content-Type-Options':'nosniff'})

    @app.get('/customer/mobile/sessions')
    def sessions(date_from:date|None=None,date_to:date|None=None,q:str=Query('',max_length=100),status:Literal['active','completed','needs_review']|None=None,limit:int=Query(25,ge=1,le=100),offset:int=Query(0,ge=0),export:bool=False,person=Depends(customer_authenticated)):
        if date_from and date_to and date_from>date_to:raise HTTPException(422,'تاريخ البداية بعد النهاية')
        start=datetime.combine(date_from,time.min,ZoneInfo('Asia/Amman')) if date_from else None
        end=datetime.combine(date_to+timedelta(days=1),time.min,ZoneInfo('Asia/Amman')) if date_to else None
        where=OWN_SESSION+" AND (%s::timestamptz IS NULL OR s.started_at>=%s) AND (%s::timestamptz IS NULL OR s.started_at<%s) AND (%s::text IS NULL OR s.status=%s) AND (%s='' OR coalesce(b.vehicle_plate,mv.plate_number,'') ILIKE %s OR s.id::text=%s)"
        params=(person['id'],)*3+(start,start,end,end,status,status,q,'%'+q+'%',q)
        summary=app.state.store.query("SELECT count(*) AS count,coalesce(sum(s.energy_kwh) FILTER(WHERE s.status='completed'),0) energy_kwh,coalesce(sum(coalesce(r.amount_jod,i.amount_jod)) FILTER(WHERE s.status='completed'),0) amount_jod,count(*) FILTER(WHERE s.status='needs_review') needs_review"+SESSION_FROM+' WHERE '+where,params)[0]
        if export and summary['count']>10000:raise HTTPException(422,'اختر فترة أقصر للتصدير؛ الحد 10000 جلسة')
        items=app.state.store.query("SELECT s.id,s.stop_reason,s.charger_id,coalesce(cm.display_name,s.charger_id) charger_name,s.connector_id,s.status,s.started_at,s.stopped_at,s.energy_kwh,coalesce(r.amount_jod,i.amount_jod) amount_jod,i.quality,coalesce(b.vehicle_plate,mv.plate_number) vehicle_plate"+SESSION_FROM+' WHERE '+where+' ORDER BY s.started_at DESC,s.id DESC LIMIT %s OFFSET %s',params+(10000 if export else limit,0 if export else offset))
        if export:
            output=io.StringIO();writer=csv.writer(output);writer.writerow(['الجلسة','الشاحن','الفرد','السيارة','البداية','النهاية','الطاقة kWh','المبلغ JOD','الحالة'])
            for r in items:
                cells=[r['id'],r['charger_name'],r['connector_id'],r['vehicle_plate'],r['started_at'].astimezone(ZoneInfo('Asia/Amman')).isoformat(timespec='minutes'),r['stopped_at'].astimezone(ZoneInfo('Asia/Amman')).isoformat(timespec='minutes') if r['stopped_at'] else None,r['energy_kwh'],r['amount_jod'],r['status']]
                writer.writerow(["'"+v if isinstance(v,str) and v.lstrip().startswith(('=','+','-','@')) else v for v in cells])
            return Response(('\ufeff'+output.getvalue()).encode(),media_type='text/csv',headers={'Content-Disposition':'attachment; filename="AlTartory-statement.csv"','Cache-Control':'no-store'})
        return {'items':items,'summary':summary,'limit':limit,'offset':offset}

    @app.get('/customer/mobile/coupons')
    def coupons(person=Depends(customer_authenticated)):
        return app.state.store.query('SELECT id,session_id,title,choices,created_at,expires_at,used_at,used_choice FROM ev2.mobile_coupons113 WHERE customer_id=%s ORDER BY created_at DESC LIMIT 100',(person['id'],))

    @app.post('/customer/mobile/coupons/claim',dependencies=[Depends(require_write)])
    def claim(data:Claim113,person=Depends(customer_authenticated)):
        with app.state.store.pool.connection() as c:
            lock(c)
            session=own_session(c,data.session_id,person['id'])
            if not session:raise HTTPException(404,'الجلسة غير موجودة')
            existing=c.execute('SELECT id,customer_id,session_id,title,choices,created_at,expires_at,used_at,used_choice FROM ev2.mobile_coupons113 WHERE session_id=%s',(data.session_id,)).fetchone()
            if existing:
                if existing['customer_id']!=person['id']:raise HTTPException(409,'الكوبون مرتبط بحساب الجلسة الأصلي')
                return {k:v for k,v in existing.items() if k!='customer_id'}
            offer=c.execute("SELECT * FROM ev2.station_promotions37 WHERE code='evening_drink'").fetchone()
            if not offer or not offer['enabled']:raise HTTPException(409,'عرض المشروب غير مفعّل حاليًا')
            if session['status']!='completed' or session['amount_jod'] is None or session['amount_jod']<offer['minimum_jod']:raise HTTPException(409,'الجلسة لا تحقق شروط مبلغ العرض أو لم تكتمل')
            if session['quality']!='measured' and session['reviewed_amount'] is None:raise HTTPException(409,'الفاتورة تحتاج اعتمادًا قبل استخراج الكوبون')
            at=session['started_at'].astimezone(ZoneInfo('Asia/Amman'));minute=at.hour*60+at.minute
            a,b=offer['start_minute'],offer['end_minute'];within=(a<=minute<b) if a<=b else (minute>=a or minute<b)
            if not within:raise HTTPException(409,'وقت بدء الجلسة خارج فترة العرض')
            # Coupons are only claimed on the local day of the eligible session; no retroactive old-session awards.
            now=datetime.now(ZoneInfo('Asia/Amman'))
            if at.date()!=now.date():raise HTTPException(409,'الكوبون متاح في يوم جلسة الشحن فقط')
            expiry=datetime.combine(now.date()+timedelta(days=1),time.min,ZoneInfo('Asia/Amman'))
            row=c.execute('INSERT INTO ev2.mobile_coupons113(id,session_id,customer_id,title,choices,expires_at) VALUES(%s,%s,%s,%s,%s,%s) RETURNING id,session_id,title,choices,created_at,expires_at,used_at,used_choice',(uuid4(),data.session_id,person['id'],offer['title'],Jsonb(offer['choices']),expiry)).fetchone()
            audit(c,'customer:'+str(person['id']),'mobile_coupon_claimed',str(row['id']),{'session_id':data.session_id});return row

    @app.post('/staff/mobile/coupons/consume',dependencies=[Depends(require_write)])
    def consume(data:Consume113,person=Depends(principal)):
        require_role(person,'owner','manager','attendant')
        if not data.confirmed:raise HTTPException(422,'أكد تسليم المشروب')
        with app.state.store.pool.connection() as c:
            recheck(c,person)
            coupon=c.execute('SELECT * FROM ev2.mobile_coupons113 WHERE id=%s FOR UPDATE',(data.coupon_id,)).fetchone()
            if not coupon:raise HTTPException(404,'الكوبون غير موجود')
            if coupon['used_at']:raise HTTPException(409,'تم استخدام الكوبون سابقًا')
            if coupon['expires_at']<=datetime.now(timezone.utc):raise HTTPException(409,'انتهت صلاحية الكوبون')
            if data.choice not in coupon['choices']:raise HTTPException(422,'اختر مشروبًا من خيارات الكوبون')
            c.execute('UPDATE ev2.mobile_coupons113 SET used_at=now(),used_by=%s,used_choice=%s WHERE id=%s',(person['actor'],data.choice,data.coupon_id))
            audit(c,person['actor'],'mobile_coupon_consumed',str(data.coupon_id),{'choice':data.choice});return {'ok':True}

    @app.get('/staff/mobile/coupons/{coupon_id}')
    def coupon_lookup(coupon_id:UUID,person=Depends(principal)):
        require_role(person,'owner','manager','attendant')
        rows=app.state.store.query('SELECT id,session_id,title,choices,created_at,expires_at,used_at,used_choice FROM ev2.mobile_coupons113 WHERE id=%s',(coupon_id,))
        if not rows:raise HTTPException(404,'الكوبون غير موجود')
        row=rows[0]
        if row['used_at']:raise HTTPException(409,'الكوبون مستخدم سابقًا')
        if row['expires_at']<=datetime.now(timezone.utc):raise HTTPException(409,'انتهت صلاحية الكوبون')
        return row

    @app.get('/customer/mobile/sessions/{session_id}/estimate')
    def estimate_session(session_id:int,target:int=Query(80,ge=50,le=100),person=Depends(customer_authenticated)):
        from telemetry import normalize
        with app.state.store.pool.connection() as c:
            session=own_session(c,session_id,person['id'])
            if not session:raise HTTPException(404,'الجلسة غير موجودة في حسابك')
            if session['status']!='active':return {'available':False,'reason':'الجلسة ليست نشطة'}
            readings=c.execute("""SELECT sampled_at,sample FROM ev2.meter_values
             WHERE charger_id=%s AND connector_id=%s AND transaction_id=%s AND sampled_at>=%s
             AND sampled_at>=now()-interval '10 minutes' AND sample->>'measurand'='SoC'
             ORDER BY sampled_at DESC LIMIT 100""",(session['charger_id'],session['connector_id'],session_id,session['started_at'])).fetchall()
        points=[]
        for reading in readings:
            normalized=normalize(reading['sample'])
            if normalized and normalized[0]=='soc_percent':points.append((reading['sampled_at'],float(normalized[1])))
        return estimate_soc113(points,target,datetime.now(timezone.utc))


    @app.get('/customer/mobile/sessions/{session_id}/detail')
    def session_detail(session_id:int,person=Depends(customer_authenticated)):
        rows=app.state.store.query("SELECT s.id,s.status,s.started_at,s.stopped_at,s.stop_reason,s.energy_kwh,s.charger_id,s.connector_id,coalesce(r.amount_jod,i.amount_jod) amount_jod"+SESSION_FROM+' WHERE s.id=%s AND '+OWN_SESSION,(session_id,person['id'],person['id'],person['id']))
        if not rows:raise HTTPException(404,'الجلسة غير موجودة في حسابك')
        return rows[0]


def estimate_soc113(points,target,now):
    """A bounded observed-trend estimate, never a guaranteed completion time."""
    import math
    points=sorted({(t,v) for t,v in points if 0<=v<=100 and 0<=(now-t).total_seconds()<=600})
    unavailable={'available':False,'reason':'قراءات البطارية غير كافية لتقدير موثوق حاليًا'}
    if len(points)<3:return unavailable
    latest,soc=points[-1]
    if (now-latest).total_seconds()>90:return unavailable
    if soc>=target:return {'available':True,'target':target,'low_minutes':0,'high_minutes':0,'as_of':latest,'reached':True}
    earlier=[(t,v) for t,v in points if (latest-t).total_seconds()>=120]
    if not earlier:return unavailable
    first,value=earlier[-1]
    delta=soc-value;elapsed=(latest-first).total_seconds()/60
    if delta<2 or elapsed<=0:return unavailable
    minutes=(target-soc)/(delta/elapsed)
    if not math.isfinite(minutes) or minutes>180:return unavailable
    return {'available':True,'target':target,'low_minutes':max(1,math.floor(minutes*0.7)),
      'high_minutes':max(1,math.ceil(minutes*(2 if target>80 else 1.6))),'as_of':latest,'reached':False,
      'note':'تقدير من تغير نسبة البطارية مؤخرًا؛ قد يتغير مع تباطؤ الشحن'}
