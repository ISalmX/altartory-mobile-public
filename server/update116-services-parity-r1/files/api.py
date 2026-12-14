import os
import secrets
import hashlib
from contextlib import asynccontextmanager
from datetime import date, datetime, time, timedelta
from zoneinfo import ZoneInfo
from fastapi import FastAPI, Depends, HTTPException, Query, Request
from fastapi.security import HTTPBasic, HTTPBasicCredentials
from fastapi.responses import FileResponse, Response
import csv
import io
from datetime import timezone
from telemetry import session_telemetry
from store import Store

security = HTTPBasic(auto_error=False)

def authenticated(request: Request, c: HTTPBasicCredentials | None = Depends(security)):
    from accounts import token_hash,check_admin
    username=os.environ.get('DASHBOARD_USER','admin')
    token=request.cookies.get('ev_session','')
    if token:
        rows=request.app.state.store.query('SELECT s.username FROM ev2.web_sessions s JOIN ev2.admin_accounts a ON a.username=s.username WHERE s.token_hash=%s AND s.expires_at>now()', (token_hash(token),))
        if rows and rows[0]['username']==username:
            request.state.actor=username
            return username
    if c is not None and request.headers.get('X-EV-API')=='1' and c.username==username:
        if check_admin(request.app.state.store,c.username,c.password):
            request.state.actor=username
            return username
    if request.cookies.get('ev_customer'):
        from customer_api import customer_authenticated
        person=customer_authenticated(request)
        if person['role']=='manager':
            request.state.actor='account:'+str(person['id'])
            return request.state.actor
    raise HTTPException(401,'Authentication required')

@asynccontextmanager
async def lifespan(app):
    app.state.store = Store()
    import asyncio
    from queue24 import counter_worker
    from loyalty25 import points_worker
    try:
        from accounting import reconcile_estimated
        count=await asyncio.to_thread(reconcile_estimated,app.state.store)
        if count:logging.getLogger('altartory').info('Automatically settled estimated invoices: %s',count)
    except Exception:
        logging.getLogger('altartory').exception('Automatic invoice estimation skipped; service remains available')
    tasks=[asyncio.create_task(counter_worker(app.state.store)),asyncio.create_task(points_worker(app.state.store))]
    try:yield
    finally:
        for task in tasks:task.cancel()
        for task in tasks:
            try:await task
            except asyncio.CancelledError:pass
        app.state.store.close()

app = FastAPI(title='Al Tartory EV — Staging',lifespan=lifespan,docs_url=None,redoc_url=None,openapi_url=None)

@app.middleware('http')
async def headers(request,call_next):
    response = await call_next(request)
    path=request.url.path
    versioned_asset=(path.endswith(('.js','.css')) and 'v' in request.query_params
                     and not path.startswith('/auth-pending100.'))
    response.headers['Cache-Control']='public, max-age=600, must-revalidate' if versioned_asset else 'no-store'
    response.headers['X-Content-Type-Options']='nosniff'
    response.headers['X-Frame-Options']='DENY'
    response.headers['Content-Security-Policy']="default-src 'self'; script-src 'self'; style-src 'self'; connect-src 'self'; media-src 'self' blob:; frame-ancestors 'none'"
    return response

@app.get('/health')
def health():
    try:
        rows=app.state.store.query('SELECT 1 FROM ev2.schema_versions WHERE version=31')
        if not rows: raise RuntimeError('Migration required')
        return {'status':'ok'}
    except Exception:
        raise HTTPException(503,'Database unavailable')

@app.get('/')
def index():
    return FileResponse('static/index.html')

@app.get('/auth-pending100.js',include_in_schema=False)
def auth_pending100_script():
    return FileResponse('static/auth-pending100.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/auth-pending100.css',include_in_schema=False)
def auth_pending100_styles():
    return FileResponse('static/auth-pending100.css',media_type='text/css',headers={'Cache-Control':'no-store'})

@app.get('/app.js')
def javascript():
    return FileResponse('static/app.js',media_type='text/javascript')

@app.get('/style.css')
def stylesheet():
    return FileResponse('static/style.css',media_type='text/css')

@app.get('/api/overview',dependencies=[Depends(authenticated)])
def overview(day: date | None = None):
    zone = ZoneInfo('Asia/Amman')
    now = datetime.now(zone)
    # Operating day: 07:00 through 06:59 the following local day.
    operating_day = now.date() if now.hour >= 7 else now.date()-timedelta(days=1)
    day = day or operating_day
    start = datetime.combine(day,time(7,0),zone)
    end = datetime.combine(day+timedelta(days=1),time(7,0),zone)
    stats = app.state.store.query('''SELECT count(*) FILTER(WHERE status='active') AS active,
      count(*) FILTER(WHERE stopped_at >= %s AND stopped_at < %s AND status='completed') AS completed,
      coalesce(sum(energy_kwh) FILTER(WHERE stopped_at >= %s AND stopped_at < %s AND status='completed'),0) AS energy_kwh,
      count(*) FILTER(WHERE status='needs_review') AS needs_review FROM ev2.sessions''',(start,end,start,end))[0]
    return {'day':str(day),'timezone':'Asia/Amman','day_start':'07:00','day_end':'07:00','stats':stats}

@app.get('/api/chargers',dependencies=[Depends(authenticated)])
def chargers():
    return app.state.store.query('''SELECT *,coalesce(last_seen>now()-interval '90 seconds',false) AS recent_contact FROM ev2.chargers ORDER BY id''')

@app.get('/api/connectors',dependencies=[Depends(authenticated)])
def connectors():
    return app.state.store.query('SELECT * FROM ev2.connectors ORDER BY charger_id,connector_id')

FIELDS = 'id,charger_id,connector_id,started_at,stopped_at,meter_start,meter_stop,energy_kwh,status,review_reason'

def session_filter(status, q, date_from, date_to):
    if date_from and date_to and date_from>date_to:
        raise HTTPException(422,'Start date must be before end date')
    zone=ZoneInfo('Asia/Amman')
    clauses=[]; params=[]
    if status:
        clauses.append('status=%s'); params.append(status)
    if q:
        clauses.append('(charger_id ILIKE %s OR id::text=%s)'); params.extend(['%'+q+'%',q])
    if date_from:
        clauses.append('started_at >= %s'); params.append(datetime.combine(date_from,time.min,zone))
    if date_to:
        clauses.append('started_at < %s'); params.append(datetime.combine(date_to+timedelta(days=1),time.min,zone))
    return ' AND '.join(clauses) or 'TRUE', params

@app.get('/api/sessions',dependencies=[Depends(authenticated)])
def sessions(limit: int=Query(50,ge=1,le=200),offset: int=Query(0,ge=0),
             status: str | None=Query(None,pattern='^(active|completed|needs_review)$'),
             q: str=Query('',max_length=100),date_from: date | None=None,date_to: date | None=None):
    where,params=session_filter(status,q,date_from,date_to)
    return app.state.store.query(f"SELECT {FIELDS},id_tag AS vehicle_chassis,(SELECT plate_number FROM ev2.mac_vehicle_registry mv WHERE mv.vin=ev2.sessions.id_tag) AS vehicle_plate,(SELECT cu.full_name FROM ev2.customers cu WHERE cu.id=coalesce((SELECT b.customer_id FROM ev2.billing_context b WHERE b.session_id=ev2.sessions.id),(SELECT w.customer_id FROM ev2.mac_vehicle_registry mr JOIN ev2.wallets w ON w.id=mr.wallet_id WHERE mr.vin=ev2.sessions.id_tag),(SELECT w.customer_id FROM ev2.cards mc JOIN ev2.wallets w ON w.id=mc.wallet_id WHERE mc.id_tag=ev2.sessions.id_tag LIMIT 1))) AS customer_name,(SELECT cu.phone FROM ev2.customers cu WHERE cu.id=coalesce((SELECT b.customer_id FROM ev2.billing_context b WHERE b.session_id=ev2.sessions.id),(SELECT w.customer_id FROM ev2.mac_vehicle_registry mr JOIN ev2.wallets w ON w.id=mr.wallet_id WHERE mr.vin=ev2.sessions.id_tag),(SELECT w.customer_id FROM ev2.cards mc JOIN ev2.wallets w ON w.id=mc.wallet_id WHERE mc.id_tag=ev2.sessions.id_tag LIMIT 1))) AS customer_phone FROM ev2.sessions WHERE {where} ORDER BY id DESC LIMIT %s OFFSET %s",(*params,limit,offset))

def csv_safe(value):
    text='' if value is None else str(value)
    if text.lstrip().startswith(('=','+','-','@')) or text.startswith(('\t','\r','\n')):
        return "'"+text
    return text

@app.get('/api/sessions/export',dependencies=[Depends(authenticated)])
def export_sessions(status: str | None=Query(None,pattern='^(active|completed|needs_review)$'),
                    q: str=Query('',max_length=100),date_from: date | None=None,date_to: date | None=None):
    where,params=session_filter(status,q,date_from,date_to)
    rows=app.state.store.query(f'SELECT {FIELDS} FROM ev2.sessions WHERE {where} ORDER BY id DESC LIMIT 10001',params)
    if len(rows)>10000: raise HTTPException(413,'Narrow the date range to 10000 sessions or fewer')
    buf=io.StringIO(); writer=csv.writer(buf)
    writer.writerow(['رقم الجلسة','الشاحن','الموصل','البداية بتوقيت عمان','النهاية بتوقيت عمان','عداد البداية Wh','عداد النهاية Wh','الطاقة kWh','الحالة','سبب المراجعة'])
    zone=ZoneInfo('Asia/Amman')
    for row in rows:
        values=[]
        for field in FIELDS.split(','):
            value=row[field]
            if isinstance(value,datetime): value=value.astimezone(zone).isoformat()
            values.append(csv_safe(value))
        writer.writerow(values)
    return Response(content=('\ufeff'+buf.getvalue()).encode('utf-8'),media_type='text/csv; charset=utf-8',
                    headers={'Content-Disposition':'attachment; filename="altartory-sessions.csv"'})

@app.get('/api/live',dependencies=[Depends(authenticated)])
def live():
    sessions=app.state.store.query("SELECT id,charger_id,connector_id,started_at,meter_start FROM ev2.sessions WHERE status='active' ORDER BY started_at LIMIT 201")
    if len(sessions)>200: raise HTTPException(413,'Too many live sessions for this staging version')
    now=datetime.now(timezone.utc)
    result=[]
    for session in sessions:
        rows=app.state.store.query("""SELECT DISTINCT ON (coalesce(sample->>'measurand','Energy.Active.Import.Register'),coalesce(sample->>'location','Outlet')) sample,sampled_at,id
          FROM ev2.meter_values WHERE charger_id=%s AND transaction_id=%s AND connector_id=%s
          AND sampled_at >= %s AND sampled_at <= %s AND NOT sample ? 'phase'
          AND coalesce(sample->>'format','Raw')='Raw'
          AND coalesce(sample->>'location','Outlet') IN ('Outlet','EV')
          ORDER BY coalesce(sample->>'measurand','Energy.Active.Import.Register'),coalesce(sample->>'location','Outlet'),sampled_at DESC,id DESC""",
          (session['charger_id'],session['id'],session['connector_id'],session['started_at'],now))
        rows.sort(key=lambda x:(x['sampled_at'],x['id']),reverse=True)
        from accounting import live_bill
        with app.state.store.pool.connection() as c:bill=live_bill(c,session)
        result.append({**session_telemetry(session,rows,now),'billing':bill})
    return result

@app.get('/api/faults',dependencies=[Depends(authenticated)])
def faults(limit: int=Query(50,ge=1,le=200),offset: int=Query(0,ge=0),q: str=Query('',max_length=100)):
    from fault_catalog import describe
    rows=app.state.store.query("""SELECT e.charger_id,e.message_id,e.received_at,
      e.request->>'connector_id' AS connector_id,e.request->>'error_code' AS error_code,
      e.request->>'status' AS status,e.request->>'timestamp' AS observed_at,
      e.request->>'vendor_error_code' AS vendor_error_code,e.request->>'info' AS info,c.vendor,c.model,
      CASE WHEN n.received_at=e.received_at THEN
        CASE WHEN c.last_seen>now()-interval '90 seconds' THEN 'current' ELSE 'unknown' END
        ELSE 'historical' END AS fault_state,
      n.request AS latest_status
      FROM ev2.events e JOIN ev2.chargers c ON c.id=e.charger_id
      LEFT JOIN LATERAL (SELECT request,received_at FROM ev2.events
        WHERE charger_id=e.charger_id AND action='StatusNotification'
        AND request->>'connector_id'=e.request->>'connector_id'
        ORDER BY received_at DESC LIMIT 1) n ON true
      WHERE e.action='StatusNotification'
      AND (e.request->>'error_code'<>'NoError' OR e.request->>'status'='Faulted')
      AND e.charger_id ILIKE %s ORDER BY e.received_at DESC LIMIT %s OFFSET %s""",('%'+q+'%',limit,offset))
    for row in rows:
        row.update(describe(row))
        latest=row.pop('latest_status',{}) or {}
        if row['fault_state']=='historical' and latest.get('status')!='Faulted' and latest.get('error_code')=='NoError':row['fault_state']='resolved'
    return rows

@app.get('/api/trend',dependencies=[Depends(authenticated)])
def trend():
    zone=ZoneInfo('Asia/Amman')
    now=datetime.now(zone)
    today=now.date() if now.hour>=7 else now.date()-timedelta(days=1)
    start=datetime.combine(today-timedelta(days=6),time(7,0),zone)
    return app.state.store.query("""SELECT ((stopped_at AT TIME ZONE 'Asia/Amman')-interval '7 hours')::date AS day,
       count(*) AS sessions,sum(energy_kwh) AS energy_kwh FROM ev2.sessions
       WHERE status='completed' AND stopped_at >= %s AND stopped_at < now()
       GROUP BY 1 ORDER BY 1""",(start,))

from admin_api import attach
attach(app,authenticated)

from customer_api import attach_customers
attach_customers(app,authenticated)

from control_api import attach_control
attach_control(app,authenticated)

from accounting_api import attach_accounting
attach_accounting(app,authenticated)

@app.get('/update09.js')
def update_javascript():return FileResponse('static/update09.js',media_type='text/javascript')

from qr_api import attach_qr
attach_qr(app,authenticated)

@app.get('/update10.js',include_in_schema=False)
def update10_script():
    return FileResponse('static/update10.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update11.js',include_in_schema=False)
def update11_script():
    return FileResponse('static/update11.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/jsQR.js',include_in_schema=False)
def qr_decoder_script():
    return FileResponse('static/jsQR.js',media_type='application/javascript')

@app.get('/update12.js',include_in_schema=False)
def update12_script():
    return FileResponse('static/update12.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

from operations_api import attach_operations
attach_operations(app,authenticated)

@app.get('/update13.js',include_in_schema=False)
def update13_script():return FileResponse('static/update13.js',media_type='application/javascript')

@app.get('/brand-logo.png',include_in_schema=False)
def brand_logo():return FileResponse('static/brand-logo.png',media_type='image/png')

@app.get('/station-photo.jpeg',include_in_schema=False)
def station_photo():return FileResponse('static/station-photo.jpeg',media_type='image/jpeg')

from pwa import attach_pwa
attach_pwa(app)

from card_counters import attach_card_counters
attach_card_counters(app,authenticated)
@app.get("/update16.js",include_in_schema=False)
def update16_script():return FileResponse("static/update16.js",media_type="application/javascript")

@app.get("/update17.js",include_in_schema=False)
def update17_script():return FileResponse("static/update17.js",media_type="application/javascript")

from staff19 import attach_staff
attach_staff(app)
from equipment21 import attach_equipment21
attach_equipment21(app)
@app.get('/update21.js',include_in_schema=False)
def update21():return FileResponse('static/update21.js',media_type='text/javascript')
@app.get('/update19.js',include_in_schema=False)
def update19_script():return FileResponse('static/update19.js',media_type='application/javascript')
@app.get('/premium19.css',include_in_schema=False)
def premium19_styles():return FileResponse('static/premium19.css',media_type='text/css')

from queue22 import attach_queue22
attach_queue22(app)
from queue24 import attach_queue24
attach_queue24(app)
from loyalty25 import attach_loyalty
attach_loyalty(app)

@app.get('/update108.js',include_in_schema=False)
def update108_script():return FileResponse('static/update108.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update108.css',include_in_schema=False)
def update108_styles():return FileResponse('static/update108.css',media_type='text/css',headers={'Cache-Control':'no-store'})

@app.get('/update103.js',include_in_schema=False)
def update103_script():return FileResponse('static/update103.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update103.css',include_in_schema=False)
def update103_styles():return FileResponse('static/update103.css',media_type='text/css',headers={'Cache-Control':'no-store'})
from auth27 import attach_auth27
attach_auth27(app)

from offers37 import attach_offers
attach_offers(app)

from customer_features38 import attach_customer_features38
attach_customer_features38(app)

from enterprise_api import attach_enterprise
attach_enterprise(app,authenticated)
from remote_api31 import attach_remote31
attach_remote31(app,authenticated)

@app.get('/update31.js',include_in_schema=False)
def update31_script():return FileResponse('static/update31.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/invoice31.css',include_in_schema=False)
def invoice31_css():return FileResponse('static/invoice31.css',media_type='text/css',headers={'Cache-Control':'no-store'})

@app.get('/update33.js',include_in_schema=False)
def update33_script():return FileResponse('static/update33.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update42.js',include_in_schema=False)
def update42_script():return FileResponse('static/update42.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update42.css',include_in_schema=False)
def update42_styles():return FileResponse('static/update42.css',media_type='text/css',headers={'Cache-Control':'no-store'})

@app.get('/update43.js',include_in_schema=False)
def update43_script():return FileResponse('static/update43.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update43.css',include_in_schema=False)
def update43_styles():return FileResponse('static/update43.css',media_type='text/css',headers={'Cache-Control':'no-store'})

@app.get('/update44.js',include_in_schema=False)
def update44_script():return FileResponse('static/update44.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update44.css',include_in_schema=False)
def update44_styles():return FileResponse('static/update44.css',media_type='text/css',headers={'Cache-Control':'no-store'})

@app.get('/update45.js',include_in_schema=False)
def update45_script():return FileResponse('static/update45.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update45.css',include_in_schema=False)
def update45_styles():return FileResponse('static/update45.css',media_type='text/css',headers={'Cache-Control':'no-store'})

@app.get('/update46.css',include_in_schema=False)
def update46_styles():return FileResponse('static/update46.css',media_type='text/css',headers={'Cache-Control':'no-store'})

@app.get('/update47.css',include_in_schema=False)
def update47_styles():return FileResponse('static/update47.css',media_type='text/css',headers={'Cache-Control':'no-store'})

@app.get('/update48.css',include_in_schema=False)
def update48_styles():return FileResponse('static/update48.css',media_type='text/css',headers={'Cache-Control':'no-store'})

@app.get('/update49.css',include_in_schema=False)
def update49_styles():return FileResponse('static/update49.css',media_type='text/css',headers={'Cache-Control':'no-store'})

@app.get('/update50.css',include_in_schema=False)
def update50_styles():return FileResponse('static/update50.css',media_type='text/css',headers={'Cache-Control':'no-store'})

@app.get('/update52.css',include_in_schema=False)
def update52_styles():return FileResponse('static/update52.css',media_type='text/css',headers={'Cache-Control':'no-store'})

@app.get('/update52.js',include_in_schema=False)
def update52_script():return FileResponse('static/update52.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update58.js',include_in_schema=False)
def update58_script():return FileResponse('static/update58.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update58.css',include_in_schema=False)
def update58_styles():return FileResponse('static/update58.css',media_type='text/css',headers={'Cache-Control':'no-store'})

@app.get('/update59.js',include_in_schema=False)
def update59_script():return FileResponse('static/update59.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update59.css',include_in_schema=False)
def update59_styles():return FileResponse('static/update59.css',media_type='text/css',headers={'Cache-Control':'no-store'})

@app.get('/update62.js',include_in_schema=False)
def update62_script():return FileResponse('static/update62.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update60.js',include_in_schema=False)
def update60_script():return FileResponse('static/update60.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update49.js',include_in_schema=False)
def update49_script():return FileResponse('static/update49.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/offers37.js',include_in_schema=False)
def offers37_script():return FileResponse('static/offers37.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/offers37.css',include_in_schema=False)
def offers37_styles():return FileResponse('static/offers37.css',media_type='text/css',headers={'Cache-Control':'no-store'})

@app.get('/invoice31.js',include_in_schema=False)
def invoice31_script():return FileResponse('static/invoice31.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update32.js',include_in_schema=False)
def update32_script():return FileResponse('static/update32.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

from workflow68 import attach_workflow68
attach_workflow68(app,authenticated)

from vehicle_registry76 import attach_vehicle_registry76
attach_vehicle_registry76(app,authenticated)

@app.get('/update68.js',include_in_schema=False)
def update68_script():return FileResponse('static/update68.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update68.css',include_in_schema=False)
def update68_styles():return FileResponse('static/update68.css',media_type='text/css',headers={'Cache-Control':'no-store'})

@app.get('/update73.js',include_in_schema=False)
def update73_script():return FileResponse('static/update73.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update74.js',include_in_schema=False)
def update74_script():return FileResponse('static/update74.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update76.js',include_in_schema=False)
def update76_script():return FileResponse('static/update76.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update65.js',include_in_schema=False)
def update65_script():return FileResponse('static/update65.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

@app.get('/update79.js',include_in_schema=False)
def update79_script():return FileResponse('static/update79.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})

from load_monitor93 import attach_load_monitor93
attach_load_monitor93(app,authenticated)

@app.get('/update95.js',include_in_schema=False)
def update95_script():return FileResponse('static/update95.js',media_type='application/javascript',headers={'Cache-Control':'no-store'})
@app.get('/update95.css',include_in_schema=False)
def update95_styles():return FileResponse('static/update95.css',media_type='text/css',headers={'Cache-Control':'no-store'})

from load_api96 import attach_load96
attach_load96(app,authenticated)

from temperature97 import attach_temperature97
attach_temperature97(app)

from mobile113 import attach_mobile113
attach_mobile113(app)
from mobile_services113 import attach_mobile_services113
attach_mobile_services113(app)

from services116 import attach_services116
attach_services116(app)
