"""Mobile vehicle queue selection. Advisory only: never reserves/controls a connector."""
import asyncio,logging
from contextlib import asynccontextmanager
from uuid import UUID
from typing import Literal
from fastapi import Depends,HTTPException
from pydantic import BaseModel,Field
from customer_api import customer_authenticated
from staff19 import principal,require_role,recheck
from admin_api import require_write,audit
from operations import join,OperationError,lock
from queue22 import waiting22

Connector=Literal['GBT','CCS1','CCS2','NACS','Type2']
class QueueSettings113(BaseModel):
    queue_grace_minutes:int=Field(ge=2,le=30)

class VehicleQueue113(BaseModel):
    request_id:UUID
    vehicle_id:int=Field(gt=0)
    connector_type:Connector
    confirmed:bool=False


def join_vehicle_queue113(c,data,person):
    if not data.confirmed:raise HTTPException(422,'أكد السيارة ونوع الموصل')
    lock(c)
    # Lock owned vehicle before associating a ticket; never infer type from model/import market.
    vehicle=c.execute("""SELECT v.id,v.plate_number FROM ev2.vehicles v WHERE v.id=%s AND v.archived_at IS NULL AND
      (v.customer_id=%s OR EXISTS(SELECT 1 FROM ev2.fleet_vehicle_assignments fa
       JOIN ev2.fleet_vehicles fv ON fv.vehicle_id=fa.vehicle_id AND fv.company_id=fa.company_id AND fv.active
       JOIN ev2.fleet_companies f ON f.id=fa.company_id AND f.active
       JOIN ev2.fleet_members fm ON fm.company_id=fa.company_id AND fm.customer_id=fa.customer_id AND fm.active AND fm.member_role='driver'
       WHERE fa.vehicle_id=v.id AND fa.customer_id=%s AND fa.ends_at IS NULL)) FOR UPDATE OF v""",(data.vehicle_id,person['id'],person['id'])).fetchone()
    if not vehicle:raise HTTPException(404,'السيارة غير موجودة في حسابك')
    old=c.execute('SELECT q.customer_id,m.vehicle_id,q.connector_type FROM ev2.queue_entries q LEFT JOIN ev2.mobile_queue_vehicles113 m ON m.queue_id=q.id WHERE q.request_id=%s',(data.request_id,)).fetchone()
    if old and (old['customer_id']!=person['id'] or old['vehicle_id']!=data.vehicle_id or old['connector_type']!=data.connector_type):
        raise HTTPException(409,'معرف الحجز مستخدم لسيارة أو موصل آخر')
    try:row=join(c,data.request_id,data.connector_type,'customer:'+str(person['id']),customer_id=person['id'])
    except OperationError as exc:raise HTTPException(409,str(exc))
    c.execute('INSERT INTO ev2.mobile_queue_vehicles113(queue_id,vehicle_id,connector_type) VALUES(%s,%s,%s) ON CONFLICT(queue_id) DO NOTHING',(row['id'],data.vehicle_id,data.connector_type))
    # Pure metadata: no commands, qr starts, connector reservations, balances or session changes.
    c.execute('INSERT INTO ev2.mobile_vehicle_connectors113(vehicle_id,connector_type) VALUES(%s,%s) ON CONFLICT(vehicle_id) DO UPDATE SET connector_type=excluded.connector_type,updated_at=now()',(data.vehicle_id,data.connector_type))
    return {'id':row['id'],'ticket_number':row['ticket_number'],'state':row['state'],'vehicle_id':data.vehicle_id,'connector_type':data.connector_type,'advisory_only':True}


def attach_mobile113(app):
    @app.get('/customer/mobile/vehicle-connectors')
    def vehicles(person=Depends(customer_authenticated)):
        return app.state.store.query("""SELECT v.id AS vehicle_id,v.plate_number,m.connector_type
          FROM ev2.vehicles v LEFT JOIN ev2.mobile_vehicle_connectors113 m ON m.vehicle_id=v.id
          WHERE v.archived_at IS NULL AND (v.customer_id=%s OR EXISTS(
           SELECT 1 FROM ev2.fleet_vehicle_assignments fa JOIN ev2.fleet_members fm
            ON fm.company_id=fa.company_id AND fm.customer_id=fa.customer_id AND fm.active AND fm.member_role='driver'
           JOIN ev2.fleet_companies f ON f.id=fa.company_id AND f.active
           JOIN ev2.fleet_vehicles fv ON fv.company_id=fa.company_id AND fv.vehicle_id=fa.vehicle_id AND fv.active
           WHERE fa.vehicle_id=v.id AND fa.customer_id=%s AND fa.ends_at IS NULL)) ORDER BY v.id""",(person['id'],person['id']))

    @app.post('/customer/mobile/queue',dependencies=[Depends(require_write)])
    def add(data:VehicleQueue113,person=Depends(customer_authenticated)):
        with app.state.store.pool.connection() as c:return join_vehicle_queue113(c,data,person)

    @app.get('/customer/mobile/queue')
    def own(person=Depends(customer_authenticated)):
        with app.state.store.pool.connection() as c:
            rows=c.execute("""SELECT q.id,q.ticket_number,q.business_day,q.connector_type,q.state,q.created_at,m.vehicle_id,m.call_deadline,v.plate_number
              FROM ev2.queue_entries q LEFT JOIN ev2.mobile_queue_vehicles113 m ON m.queue_id=q.id LEFT JOIN ev2.vehicles v ON v.id=m.vehicle_id
              WHERE q.customer_id=%s AND q.state IN ('waiting','called','admitted','paused') ORDER BY q.id""",(person['id'],)).fetchall()
            ranked=waiting22(c)
            for row in rows:
                same=[q for q in ranked if q['state']=='waiting' and q['connector_type']==row['connector_type']]
                row['ahead']=next((i for i,q in enumerate(same) if q['id']==row['id']),0) if row['state']=='waiting' else 0
                row['wait_estimate']=queue_estimate113(c,row['connector_type'],row['ahead']) if row['state']=='waiting' else None
            types=c.execute('SELECT DISTINCT m.type FROM ev2.connector_metadata m JOIN ev2.chargers ch ON ch.id=m.charger_id WHERE ch.enabled AND m.connector_id>0 ORDER BY m.type').fetchall()
            return {'items':rows,'available_types':[r['type'] for r in types],'advisory_only':True}

    @app.post('/customer/mobile/queue/{queue_id}/{action}',dependencies=[Depends(require_write)])
    def customer_queue_action(queue_id:int,action:Literal['accept','pause','resume'],person=Depends(customer_authenticated)):
        with app.state.store.pool.connection() as c:
            lock(c)
            row=c.execute('SELECT q.* FROM ev2.queue_entries q WHERE q.id=%s AND q.customer_id=%s FOR UPDATE',(queue_id,person['id'])).fetchone()
            if not row:raise HTTPException(404,'الدور غير موجود في حسابك')
            if action=='accept':
                if row['state']=='admitted':return {'ok':True,'advisory_only':True}
                if row['state']!='called':raise HTTPException(409,'يمكن تأكيد الحضور بعد النداء فقط')
                c.execute("UPDATE ev2.queue_entries SET state='admitted',charger_id=NULL,connector_id=NULL,expires_at=NULL WHERE id=%s",(queue_id,))
            elif action=='pause':
                if row['state']=='paused':return {'ok':True,'advisory_only':True}
                if row['state'] not in ('waiting','called','admitted'):raise HTTPException(409,'الدور منتهٍ')
                c.execute("UPDATE ev2.queue_entries SET state='paused',charger_id=NULL,connector_id=NULL,expires_at=NULL WHERE id=%s",(queue_id,))
            else:
                if row['state']!='paused':raise HTTPException(409,'الدور ليس مؤجلًا')
                c.execute("UPDATE ev2.queue_entries SET state='waiting',priority_at=now() WHERE id=%s",(queue_id,))
            c.execute('UPDATE ev2.mobile_queue_vehicles113 SET call_deadline=NULL,last_called_at=NULL WHERE queue_id=%s',(queue_id,))
            audit(c,'customer:'+str(person['id']),'mobile_queue_'+action,str(queue_id),{'advisory_only':True})
            return {'ok':True,'advisory_only':True}

    @app.get('/owner/mobile/settings')
    def settings(person=Depends(principal)):
        require_role(person,'owner')
        return app.state.store.query('SELECT queue_grace_minutes FROM ev2.mobile_settings113 WHERE id=1')[0]

    @app.put('/owner/mobile/settings',dependencies=[Depends(require_write)])
    def save_settings(data:QueueSettings113,person=Depends(principal)):
        require_role(person,'owner')
        with app.state.store.pool.connection() as c:
            recheck(c,person)
            c.execute('UPDATE ev2.mobile_settings113 SET queue_grace_minutes=%s WHERE id=1',(data.queue_grace_minutes,))
            audit(c,person['actor'],'mobile_queue_grace_changed','mobile_settings',{'minutes':data.queue_grace_minutes})
        return {'ok':True}

    previous_lifespan=app.router.lifespan_context
    @asynccontextmanager
    async def lifespan(application):
        async with previous_lifespan(application):
            task=asyncio.create_task(queue_deadline_worker113(application.state.store))
            try:yield
            finally:
                task.cancel()
                try:await task
                except asyncio.CancelledError:pass
    app.router.lifespan_context=lifespan


def expire_mobile_calls113(c):
    """Expire mobile call acknowledgements only. Never affects physical charging."""
    lock(c)
    c.execute("""UPDATE ev2.mobile_queue_vehicles113 m SET last_called_at=q.called_at,
      call_deadline=coalesce(q.called_at,now())+make_interval(mins=>cfg.queue_grace_minutes)
      FROM ev2.queue_entries q,ev2.mobile_settings113 cfg
      WHERE cfg.id=1 AND m.queue_id=q.id AND q.state='called'
        AND (m.call_deadline IS NULL OR m.last_called_at IS DISTINCT FROM q.called_at)""")
    expired=c.execute("""UPDATE ev2.queue_entries q SET state='paused',charger_id=NULL,connector_id=NULL,expires_at=NULL
      FROM ev2.mobile_queue_vehicles113 m WHERE m.queue_id=q.id AND q.state='called'
      AND m.call_deadline<=now() RETURNING q.id""").fetchall()
    for row in expired:audit(c,'system','mobile_queue_call_timed_out',str(row['id']),{'advisory_only':True})
    return len(expired)


async def queue_deadline_worker113(store):
    def tick():
        with store.pool.connection() as c:expire_mobile_calls113(c)
    while True:
        try:await asyncio.to_thread(tick)
        except asyncio.CancelledError:raise
        except Exception:logging.getLogger('altartory').exception('Mobile queue deadline tick failed')
        await asyncio.sleep(15)


def queue_estimate113(c,kind,ahead):
    from operations import _type_capacity
    historical=c.execute("""SELECT count(*) AS count,percentile_cont(0.5) WITHIN GROUP(ORDER BY minutes) AS median
      FROM (SELECT extract(epoch FROM(s.stopped_at-s.started_at))/60 AS minutes
       FROM ev2.sessions s JOIN ev2.connector_metadata m ON m.charger_id=s.charger_id AND m.connector_id=s.connector_id
       WHERE s.status='completed' AND s.stopped_at>s.started_at AND m.type=%s
         AND s.stopped_at-s.started_at BETWEEN interval '2 minutes' AND interval '3 hours'
       ORDER BY s.started_at DESC LIMIT 30) history""",(kind,)).fetchone()
    if not historical or historical['count']<5 or not historical['median']:return None
    _,free=_type_capacity(c,kind)
    busy=c.execute("""SELECT extract(epoch FROM(now()-s.started_at))/60 AS elapsed
      FROM ev2.sessions s JOIN ev2.connector_metadata m ON m.charger_id=s.charger_id AND m.connector_id=s.connector_id
      JOIN ev2.connections co ON co.charger_id=s.charger_id AND co.seen_at>now()-interval '15 seconds'
      WHERE s.status='active' AND m.type=%s""",(kind,)).fetchall()
    called=c.execute("SELECT count(*) AS count FROM ev2.queue_entries WHERE connector_type=%s AND state IN ('called','admitted')",(kind,)).fetchone()['count']
    return estimate_wait113(ahead+called,free,[float(r['elapsed']) for r in busy],float(historical['median']),historical['count'])


def estimate_wait113(ahead,free,elapsed,median,samples):
    import math
    if samples<5 or median<=0:return None
    slots=[0.0]*free+[max(2,median-e) if e<median else median/2 for e in elapsed]
    if not slots:return None
    for _ in range(min(ahead,1000)):
        i=min(range(len(slots)),key=lambda x:slots[x]);slots[i]+=median
    wait=min(slots)
    return {'low_minutes':max(0,math.floor(wait*0.5)), 'high_minutes':max(0,math.ceil(wait*1.5)),
      'samples':samples,'note':'تقدير حسب جلسات سابقة وحالة المحطة، وليس موعدًا محجوزًا'}
