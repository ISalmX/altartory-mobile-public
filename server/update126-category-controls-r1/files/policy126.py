"""Opt-in category limits, current warnings and evidence-based diagnostics.

Runs in API. Stops use the existing one-shot command worker, with a dispatch-time
guard in control.py. Never changes fees, balances, connector availability or FIFO.
"""
import asyncio
import logging
from contextlib import asynccontextmanager
from datetime import datetime, timezone, timedelta
from uuid import UUID, uuid4
from psycopg.types.json import Jsonb
from policy126_core import defaults,clean_config,telemetry,limit_reason,low_current,stop_label

LOG=logging.getLogger('altartory.policy126')


def initialize(c):
    from operations import lock
    lock(c)
    if not c.execute('SELECT id FROM ev2.policy_versions126 LIMIT 1').fetchone():
        c.execute("""INSERT INTO ev2.policy_versions126(effective_at,config,actor)
          SELECT installed_at,%s,'system:disabled-defaults' FROM ev2.policy_meta126 WHERE id=1""",(Jsonb(defaults()),))


def latest(c):
    return c.execute('SELECT * FROM ev2.policy_versions126 ORDER BY id DESC LIMIT 1').fetchone()


def samples(c,s,now):
    return c.execute("""SELECT sampled_at,sample FROM ev2.meter_values
      WHERE charger_id=%s AND connector_id=%s AND transaction_id=%s
        AND sampled_at>=%s AND sampled_at>=%s AND sampled_at<=%s
      ORDER BY sampled_at DESC,id DESC LIMIT 300""",
      (s['charger_id'],s['connector_id'],s['id'],s['started_at'],now-timedelta(seconds=90),now)).fetchall()


def snapshot(c,s):
    old=c.execute('SELECT * FROM ev2.policy_sessions126 WHERE session_id=%s',(s['id'],)).fetchone()
    if old:return old
    version=c.execute('SELECT * FROM ev2.policy_versions126 WHERE effective_at<=%s ORDER BY effective_at DESC,id DESC LIMIT 1',(s['started_at'],)).fetchone()
    if not version:return None
    group=version['config']['mapping'].get(s.get('connector_type'))
    policy=version['config']['groups'].get(group,{})
    return c.execute("""INSERT INTO ev2.policy_sessions126(session_id,version_id,connector_type,category,policy)
      VALUES(%s,%s,%s,%s,%s) ON CONFLICT(session_id) DO UPDATE SET session_id=excluded.session_id RETURNING *""",
      (s['id'],version['id'],s.get('connector_type'),group,Jsonb(policy))).fetchone()


def validate_policy(c,charger,p):
    """Re-check at actual command dispatch, not only when the API queues it."""
    from control import ControlError
    try:decision_id=UUID(str(p['_policy126']))
    except (KeyError,ValueError,TypeError):raise ControlError('مرجع قرار الحد غير صالح')
    row=c.execute("""SELECT e.*,s.charger_id,s.connector_id,s.status,s.started_at,
      x.policy,x.category,x.limits_cancelled FROM ev2.policy_events126 e JOIN ev2.sessions s ON s.id=e.session_id
      JOIN ev2.policy_sessions126 x ON x.session_id=s.id WHERE e.id=%s""",(decision_id,)).fetchone()
    meta=c.execute('SELECT dispatcher_ready FROM ev2.policy_meta126 WHERE id=1').fetchone()
    cfg=latest(c)
    if (not row or row['charger_id']!=charger or row['session_id']!=p.get('transaction_id') or
        row['status']!='active' or row['limits_cancelled'] or not meta or not meta['dispatcher_ready'] or
        row['kind'] not in ('limit_soc','limit_time') or
        not cfg['config']['groups'].get(row['category'],{}).get('limits_enabled')):
        raise ControlError('أُلغي حد الشحن أو لم تعد الجلسة مؤهلة')
    now=c.execute('SELECT clock_timestamp() AS at').fetchone()['at']
    session={'id':row['session_id'],'charger_id':charger,'connector_id':row['connector_id'],'started_at':row['started_at']}
    reading=telemetry(samples(c,session,now),row['started_at'],now)
    reason=limit_reason(row['policy'],reading,row['started_at'],now)
    if reason!=row['kind']:raise ControlError('لم يعد شرط الحد مؤكدًا بقراءات حديثة')


def queue_stop(c,s,snap,reading,reason,now):
    """One automatic attempt per session. Never retry rejected/unknown commands."""
    if c.execute("SELECT id FROM ev2.policy_events126 WHERE session_id=%s AND kind IN ('limit_soc','limit_time')",(s['id'],)).fetchone():return
    # Do not contend with a manual/budget stop, or replay on a replaced connection.
    if c.execute("SELECT id FROM ev2.commands WHERE charger_id=%s AND (status IN ('pending','sending') OR (action='stop' AND payload->>'transaction_id'=%s))",(s['charger_id'],str(s['id']))).fetchone():return
    live=c.execute("SELECT token FROM ev2.connections WHERE charger_id=%s AND seen_at>now()-interval '15 seconds'",(s['charger_id'],)).fetchone()
    if not live:return
    command_id=uuid4();decision_id=uuid4()
    details={'policy_version':snap['version_id'],'category':snap['category'],'limits':snap['policy'],
             'telemetry':reading,'elapsed_seconds':int((now-s['started_at']).total_seconds())}
    c.execute("INSERT INTO ev2.policy_events126(id,session_id,kind,command_id,details) VALUES(%s,%s,%s,%s,%s)",
              (decision_id,s['id'],reason,command_id,Jsonb(details)))
    payload={'transaction_id':s['id'],'_policy126':str(decision_id)}
    validate_policy(c,s['charger_id'],payload)
    c.execute("INSERT INTO ev2.commands(id,charger_id,connection_token,action,payload) VALUES(%s,%s,%s,'stop',%s)",
              (command_id,s['charger_id'],live['token'],Jsonb(payload)))
    c.execute("INSERT INTO ev2.audit(actor,action,entity,details) VALUES('system:policy126','policy_stop_requested',%s,%s)",
              (str(s['id']),Jsonb({'decision_id':str(decision_id),'command_id':str(command_id),**details,'reason':reason})))


def tick(c):
    from operations import lock
    if not c.execute('SELECT pg_try_advisory_xact_lock(1262027) AS locked').fetchone()['locked']:return
    lock(c)
    now=c.execute('SELECT clock_timestamp() AS at').fetchone()['at']
    meta=c.execute('SELECT * FROM ev2.policy_meta126 WHERE id=1').fetchone()
    config=latest(c)['config']
    sessions=c.execute("""SELECT s.*,m.type AS connector_type FROM ev2.sessions s
      LEFT JOIN ev2.connector_metadata m ON m.charger_id=s.charger_id AND m.connector_id=s.connector_id
      WHERE s.status='active' AND s.started_at>=%s ORDER BY s.charger_id,s.id""",(meta['installed_at'],)).fetchall()
    for s in sessions:
        # Same lock order as the existing command dispatcher. StopTransaction on
        # this charger finishes before we re-read the session and decide anything.
        c.execute('SELECT id FROM ev2.chargers WHERE id=%s FOR UPDATE',(s['charger_id'],))
        s=c.execute("SELECT s.*,m.type AS connector_type FROM ev2.sessions s LEFT JOIN ev2.connector_metadata m ON m.charger_id=s.charger_id AND m.connector_id=s.connector_id WHERE s.id=%s AND s.status='active'",(s['id'],)).fetchone()
        if not s:continue
        snap=snapshot(c,s)
        if not snap:continue
        current=config['groups'].get(snap['category'],{})
        reading=telemetry(samples(c,s,now),s['started_at'],now)
        port=c.execute('SELECT status,observed_at FROM ev2.connectors WHERE charger_id=%s AND connector_id=%s',(s['charger_id'],s['connector_id'])).fetchone()
        charging=bool(port and port['status']=='Charging')
        low_policy={**snap['policy'],'low_enabled':bool(not snap['alerts_cancelled'] and snap['policy'].get('low_enabled') and current.get('low_enabled'))}
        state,event=low_current(low_policy,snap['low_state'],reading,s['started_at'],now,charging)
        c.execute('UPDATE ev2.policy_sessions126 SET low_state=%s WHERE session_id=%s',(Jsonb(state),s['id']))
        if event:
            c.execute("""INSERT INTO ev2.policy_events126(id,session_id,kind,episode,details)
              VALUES(%s,%s,%s,%s,%s) ON CONFLICT DO NOTHING""",
              (uuid4(),s['id'],event,state['episode'],Jsonb({'category':snap['category'],'policy_version':snap['version_id'],
               'current_a':reading.get('current_a'),'amps_limit':snap['policy'].get('amps_limit'),
               'low_seconds':snap['policy'].get('low_seconds')})))
        reason=limit_reason(snap['policy'],reading,s['started_at'],now)
        if reason and not snap['limits_cancelled'] and meta['dispatcher_ready'] and current.get('limits_enabled'):
            queue_stop(c,s,snap,reading,reason,now)
    c.execute('UPDATE ev2.policy_meta126 SET worker_seen_at=%s WHERE id=1',(now,))


async def worker(store):
    while True:
        try:
            def run():
                with store.pool.connection() as c:tick(c)
            await asyncio.to_thread(run)
        except asyncio.CancelledError:raise
        except Exception:LOG.exception('Category monitor tick failed; no inferred current and no automatic command retries')
        await asyncio.sleep(5)


def settings(c):
    row=latest(c)
    meta=c.execute('SELECT * FROM ev2.policy_meta126 WHERE id=1').fetchone()
    outlets=c.execute("""SELECT m.charger_id,m.connector_id,m.type,coalesce(m.display_name,m.connector_id::text) AS connector_name,
      coalesce(n.display_name,m.charger_id) AS charger_name FROM ev2.connector_metadata m
      JOIN ev2.chargers ch ON ch.id=m.charger_id LEFT JOIN ev2.charger_metadata n ON n.charger_id=m.charger_id
      WHERE ch.enabled AND m.connector_id>0 AND NOT coalesce(n.is_test,false) ORDER BY m.charger_id,m.connector_id""").fetchall()
    return {'version':row['id'],'config':row['config'],'effective_at':row['effective_at'],
            'dispatcher_ready':meta['dispatcher_ready'],'worker_seen_at':meta['worker_seen_at'],'outlets':outlets,
            'new_sessions_only':True,'poll_seconds':5,'telemetry_max_age_seconds':30}


def save(c,config,expected_version,confirmed,person):
    from operations import lock
    from staff19 import recheck
    from fastapi import HTTPException
    lock(c);recheck(c,person)
    try:config=clean_config(config)
    except (ValueError,TypeError,KeyError) as exc:raise HTTPException(422,str(exc))
    old=latest(c)
    if old['id']!=expected_version:raise HTTPException(409,'الإعدادات تغيّرت؛ أعد تحميلها قبل الحفظ')
    enabling=any((p['limits_enabled'] or p['low_enabled']) for p in config['groups'].values())
    if enabling and not confirmed:raise HTTPException(422,'أكد توزيع الفئات وإعدادات الحدود والتنبيهات')
    meta=c.execute('SELECT dispatcher_ready FROM ev2.policy_meta126 WHERE id=1').fetchone()
    if any(p['limits_enabled'] for p in config['groups'].values()) and not meta['dispatcher_ready']:
        raise HTTPException(409,'فعّل خدمة تنفيذ الحدود وقت فراغ المحطة أولًا؛ تنبيه الأمبير متاح مستقلًا')
    row=c.execute('INSERT INTO ev2.policy_versions126(config,actor) VALUES(%s,%s) RETURNING *',(Jsonb(config),person['actor'])).fetchone()
    disabled=[key for key,p in config['groups'].items() if not p['limits_enabled']]
    if disabled:
        c.execute('UPDATE ev2.policy_sessions126 SET limits_cancelled=true WHERE category=ANY(%s)',(disabled,))
        c.execute("""UPDATE ev2.commands cmd SET status='expired',finished_at=now(),detail='category limit disabled before dispatch'
          FROM ev2.policy_events126 e JOIN ev2.policy_sessions126 s ON s.session_id=e.session_id
          WHERE cmd.id=e.command_id AND cmd.status='pending' AND s.category=ANY(%s)""",(disabled,))
    quiet=[key for key,p in config['groups'].items() if not p['low_enabled']]
    if quiet:c.execute("UPDATE ev2.policy_sessions126 SET alerts_cancelled=true,low_state='{}' WHERE category=ANY(%s)",(quiet,))
    c.execute("INSERT INTO ev2.audit(actor,action,entity,details) VALUES(%s,'category_policy_changed','policy126',%s)",
              (person['actor'],Jsonb({'old_version':old['id'],'version':row['id'],'before':old['config'],'after':config,'new_sessions_only':True})))
    return settings(c)


def monitor(c):
    now=c.execute('SELECT clock_timestamp() AS at').fetchone()['at']
    meta=c.execute('SELECT dispatcher_ready,worker_seen_at FROM ev2.policy_meta126 WHERE id=1').fetchone()
    healthy=bool(meta['worker_seen_at'] and (now-meta['worker_seen_at']).total_seconds()<=20)
    rows=c.execute("""SELECT s.id,s.charger_id,s.connector_id,s.started_at,x.category,x.policy,x.low_state,x.limits_cancelled,x.alerts_cancelled,
      coalesce(n.display_name,s.charger_id) AS charger_name,m.type AS connector_type
      FROM ev2.sessions s LEFT JOIN ev2.policy_sessions126 x ON x.session_id=s.id
      LEFT JOIN ev2.charger_metadata n ON n.charger_id=s.charger_id
      LEFT JOIN ev2.connector_metadata m ON m.charger_id=s.charger_id AND m.connector_id=s.connector_id
      WHERE s.status='active' ORDER BY s.started_at DESC LIMIT 100""").fetchall()
    cfg=latest(c)['config']
    for row in rows:
        row['telemetry']=telemetry(samples(c,row,now),row['started_at'],now)
        state=row.pop('low_state') or {}
        row['low_current']=bool(healthy and not row['alerts_cancelled'] and state.get('active') and 'current_a' in row['telemetry'] and
                              cfg['groups'].get(row['category'],{}).get('low_enabled'))
        row['elapsed_seconds']=max(0,int((now-row['started_at']).total_seconds()))
    events=c.execute("""SELECT e.id,e.session_id,e.kind,e.details,e.at,s.charger_id,s.connector_id,
      coalesce(m.display_name,s.charger_id) AS charger_name FROM ev2.policy_events126 e
      JOIN ev2.sessions s ON s.id=e.session_id LEFT JOIN ev2.charger_metadata m ON m.charger_id=s.charger_id
      WHERE e.kind='low_current' AND e.at>now()-interval '24 hours' ORDER BY e.at DESC LIMIT 100""").fetchall()
    return {'items':rows,'alerts':events,'runtime':{**meta,'healthy':healthy},'at':now}


def decisions(c,session_id=None,offset=0):
    rows=c.execute("""SELECT e.id,e.session_id,e.kind,e.at,e.details,e.command_id,
      cmd.status AS command_status,cmd.detail AS command_detail,cmd.finished_at AS command_finished_at,
      s.charger_id,s.connector_id,s.status AS session_status,s.stop_reason,s.stopped_at,
      coalesce(m.display_name,s.charger_id) AS charger_name FROM ev2.policy_events126 e
      JOIN ev2.sessions s ON s.id=e.session_id LEFT JOIN ev2.commands cmd ON cmd.id=e.command_id
      LEFT JOIN ev2.charger_metadata m ON m.charger_id=s.charger_id
      WHERE (%s::int IS NULL OR e.session_id=%s) ORDER BY e.at DESC,e.id DESC LIMIT 50 OFFSET %s""",
      (session_id,session_id,offset)).fetchall()
    stopped=c.execute("""SELECT s.id AS session_id,s.charger_id,s.connector_id,s.stopped_at,s.stop_reason,
      coalesce(m.display_name,s.charger_id) AS charger_name,
      log.action AS recorded_action,log.actor AS recorded_actor,log.details AS recorded_details
      FROM ev2.sessions s LEFT JOIN ev2.charger_metadata m ON m.charger_id=s.charger_id
      LEFT JOIN LATERAL (SELECT a.action,a.actor,a.details FROM ev2.audit a
        WHERE ((a.entity=s.id::text AND a.action IN ('wallet_stop','policy_stop_requested')) OR
          (a.action='remote_command' AND a.entity=s.charger_id AND a.details->>'action'='stop'
           AND a.details->>'transaction_id'=s.id::text))
          AND a.at BETWEEN s.started_at AND s.stopped_at+interval '10 seconds'
        ORDER BY a.at DESC LIMIT 1) log ON true
      WHERE s.stopped_at IS NOT NULL AND (%s::int IS NULL OR s.id=%s)
      ORDER BY s.stopped_at DESC,s.id DESC LIMIT 50 OFFSET %s""",(session_id,session_id,offset)).fetchall()
    for row in stopped:row['stop_label']=stop_label(row['stop_reason'])
    return {'items':rows,'stopped':stopped,'offset':offset,'limit':50,
            'note':'قبول أمر الإيقاف لا يثبت التوقف الفعلي؛ سبب الماكينة والطلب المسجل معروضان كلٌ على حدة.'}


def faults(c,start,end):
    # Count transitions into Faulted, not repeated copies of one continuing fault.
    faults=c.execute("""WITH raw AS (
      SELECT charger_id,received_at,message_id,request->>'status' AS status,
       CASE WHEN coalesce(request->>'connector_id',request->>'connectorId','') ~ '^[0-9]{1,4}$'
        THEN coalesce(request->>'connector_id',request->>'connectorId')::int ELSE NULL END AS connector_id,
       request->>'info' AS info,coalesce(request->>'vendor_error_code',request->>'vendorErrorCode') AS vendor_error
      FROM ev2.events WHERE action='StatusNotification' AND received_at<%s),
      prior AS (SELECT DISTINCT ON(charger_id,connector_id) * FROM raw WHERE received_at<%s ORDER BY charger_id,connector_id,received_at DESC,message_id DESC),
      chosen AS (SELECT * FROM raw WHERE received_at>=%s UNION ALL SELECT * FROM prior),
      ordered AS (SELECT *,lag(status) OVER(PARTITION BY charger_id,connector_id ORDER BY received_at,message_id) AS previous FROM chosen)
      SELECT charger_id,connector_id,count(*) AS fault_episodes,max(received_at) AS latest_fault
      FROM ordered WHERE received_at>=%s AND status='Faulted' AND previous IS DISTINCT FROM 'Faulted'
      GROUP BY charger_id,connector_id""",(end,start,start,start)).fetchall()
    starts=c.execute("""SELECT charger_id,
      CASE WHEN payload->>'connector_id' ~ '^[0-9]{1,4}$' THEN (payload->>'connector_id')::int ELSE NULL END AS connector_id,
      count(*) FILTER(WHERE status='rejected') AS rejected_starts,
      count(*) FILTER(WHERE status IN ('unknown','expired')) AS unconfirmed_starts
      FROM ev2.commands WHERE action='start' AND created_at>=%s AND created_at<%s
      GROUP BY charger_id,connector_id""",(start,end)).fetchall()
    short=c.execute("""SELECT charger_id,connector_id,count(*) AS short_sessions
      FROM ev2.sessions WHERE stopped_at>=%s AND stopped_at<%s
        AND stopped_at>=started_at AND stopped_at-started_at<=interval '60 seconds'
      GROUP BY charger_id,connector_id""",(start,end)).fetchall()
    names=c.execute('SELECT charger_id,display_name FROM ev2.charger_metadata').fetchall()
    names={r['charger_id']:r['display_name'] for r in names}
    merged={}
    for collection in (faults,starts,short):
        for row in collection:
            key=(row['charger_id'],row['connector_id'])
            merged.setdefault(key,{'charger_id':key[0],'connector_id':key[1],'charger_name':names.get(key[0],key[0]),
              'fault_episodes':0,'rejected_starts':0,'unconfirmed_starts':0,'short_sessions':0}).update(row)
    items=sorted(merged.values(),key=lambda r:(-r['fault_episodes'],-r['rejected_starts'],r['charger_id'],r['connector_id'] or 0))
    return {'items':items,'start':start,'end':end,
            'note':'الأعطال تُعدّ حسب الانتقال إلى Faulted. الأوامر غير المؤكدة والجلسات القصيرة مؤشرات مستقلة وليست أعطالًا مؤكدة.'}


def attach_policy126(app):
    from fastapi import Depends,HTTPException,Query
    from pydantic import BaseModel,Field
    from admin_api import require_write
    from staff19 import principal,require_role

    class SettingsBody126(BaseModel):
        expected_version:int=Field(ge=1)
        confirmed:bool=False
        config:dict

    @app.get('/owner/policy126/settings')
    def get_settings(person=Depends(principal)):
        require_role(person,'owner')
        with app.state.store.pool.connection() as c:return settings(c)

    @app.put('/owner/policy126/settings',dependencies=[Depends(require_write)])
    def put_settings(data:SettingsBody126,person=Depends(principal)):
        require_role(person,'owner')
        with app.state.store.pool.connection() as c:return save(c,data.config,data.expected_version,data.confirmed,person)

    @app.get('/staff/policy126/monitor')
    def get_monitor(person=Depends(principal)):
        require_role(person,'owner','manager','attendant')
        with app.state.store.pool.connection() as c:return monitor(c)

    @app.get('/staff/policy126/decisions')
    def get_decisions(session_id:int|None=Query(None,ge=1),offset:int=Query(0,ge=0,le=10000),person=Depends(principal)):
        require_role(person,'owner','manager','attendant')
        with app.state.store.pool.connection() as c:return decisions(c,session_id,offset)

    @app.get('/staff/policy126/faults')
    def get_faults(days:int=Query(7,ge=1,le=31),person=Depends(principal)):
        require_role(person,'owner','manager')
        end=datetime.now(timezone.utc)
        with app.state.store.pool.connection() as c:return faults(c,end-timedelta(days=days),end)

    previous=app.router.lifespan_context
    @asynccontextmanager
    async def lifespan(application):
        async with previous(application):
            with application.state.store.pool.connection() as c:initialize(c)
            task=asyncio.create_task(worker(application.state.store))
            try:yield
            finally:
                task.cancel()
                try:await task
                except asyncio.CancelledError:pass
    app.router.lifespan_context=lifespan
