"""Disposable PostgreSQL integration suite. Refuses production DB/hosts."""
import os,sys,types,copy,unittest
from pathlib import Path
from contextlib import contextmanager
from datetime import datetime,timedelta,timezone
from urllib.parse import urlparse
from uuid import uuid4
from concurrent.futures import ThreadPoolExecutor

DSN=os.getenv('TEST_DATABASE_URL','')
parsed=urlparse(DSN)
if (os.getenv('EV09_ISOLATED_TESTS')!='1' or parsed.hostname not in ('localhost','127.0.0.1') or parsed.path!='/mobile_test'):
    raise RuntimeError('Only explicitly isolated localhost/mobile_test is permitted')
import psycopg
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb
from fastapi import HTTPException,FastAPI
from fastapi.testclient import TestClient
sys.path.insert(0,str(Path(__file__).resolve().parent/'files'))
import policy126 as policy
from policy126_core import defaults

operations=types.ModuleType('operations')
operations.lock=lambda c:c.execute('SELECT pg_advisory_xact_lock(13102026)')
staff=types.ModuleType('staff19')
def principal():return {'role':'owner','actor':'owner:test','id':None}
def require_role(person,*roles):
    if person['role'] not in roles:raise HTTPException(403,'forbidden')
staff.principal=principal;staff.require_role=require_role;staff.recheck=lambda c,p:None
admin=types.ModuleType('admin_api');admin.require_write=lambda:None
control=types.ModuleType('control');control.ControlError=type('ControlError',(ValueError,),{})
sys.modules.update({'operations':operations,'staff19':staff,'admin_api':admin,'control':control})

SCHEMA='''DROP SCHEMA IF EXISTS ev2 CASCADE; CREATE SCHEMA ev2;
CREATE TABLE ev2.chargers(id text PRIMARY KEY,enabled boolean DEFAULT true);
CREATE TABLE ev2.charger_metadata(charger_id text PRIMARY KEY,display_name text,is_test boolean DEFAULT false);
CREATE TABLE ev2.connector_metadata(charger_id text,connector_id int,type text,display_name text,PRIMARY KEY(charger_id,connector_id));
CREATE TABLE ev2.connectors(charger_id text,connector_id int,status text,observed_at timestamptz DEFAULT now(),PRIMARY KEY(charger_id,connector_id));
CREATE TABLE ev2.sessions(id int PRIMARY KEY,charger_id text,connector_id int,status text,started_at timestamptz,stopped_at timestamptz,stop_reason text);
CREATE TABLE ev2.meter_values(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,charger_id text,connector_id int,transaction_id int,sampled_at timestamptz,sample jsonb);
CREATE TABLE ev2.connections(charger_id text PRIMARY KEY,token uuid,seen_at timestamptz DEFAULT now());
CREATE TABLE ev2.commands(id uuid PRIMARY KEY,charger_id text,connection_token uuid,action text,payload jsonb,status text DEFAULT 'pending',detail text,created_at timestamptz DEFAULT now(),finished_at timestamptz,expires_at timestamptz DEFAULT now()+interval '30 seconds');
CREATE TABLE ev2.audit(id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,actor text,action text,entity text,details jsonb,at timestamptz DEFAULT now());
CREATE TABLE ev2.events(charger_id text,message_id text,action text,request jsonb,response jsonb DEFAULT '{}',received_at timestamptz DEFAULT now(),PRIMARY KEY(charger_id,message_id));
'''


@contextmanager
def connection():
    with psycopg.connect(DSN,row_factory=dict_row) as c:yield c


class PGTests(unittest.TestCase):
    def setUp(self):
        with connection() as c:
            c.execute(SCHEMA)
            c.execute((Path(__file__).parent/'files/migrations/068-policy126.sql').read_text())
            policy.initialize(c)
            c.execute("INSERT INTO ev2.chargers VALUES('TEST_EVSE',true)")
            c.execute("INSERT INTO ev2.charger_metadata VALUES('TEST_EVSE','Test charger',false)")
            c.execute("INSERT INTO ev2.connector_metadata VALUES('TEST_EVSE',1,'GBT','Test port')")
            c.execute("INSERT INTO ev2.connectors(charger_id,connector_id,status) VALUES('TEST_EVSE',1,'Charging')")
            c.execute("INSERT INTO ev2.connections(charger_id,token) VALUES('TEST_EVSE',%s)",(uuid4(),))

    def enable(self,mode='either',soc=80,minutes=30,low=False):
        with connection() as c:
            c.execute('UPDATE ev2.policy_meta126 SET dispatcher_ready=true')
            config=defaults();p=config['groups']['chinese'];p.update(limits_enabled=True,mode=mode,soc_limit=soc,minutes_limit=minutes,low_enabled=low)
            return policy.save(c,config,policy.latest(c)['id'],True,principal())

    def session(self,id=1001,seconds=0,at=None):
        at=at or datetime.now(timezone.utc)-timedelta(seconds=seconds)
        with connection() as c:c.execute("INSERT INTO ev2.sessions(id,charger_id,connector_id,status,started_at) VALUES(%s,'TEST_EVSE',1,'active',%s)",(id,at))
        return at

    def sample(self,id=1001,measurand='SoC',value='80',at=None,connector=1):
        at=at or datetime.now(timezone.utc)
        sample={'measurand':measurand,'value':value,'unit':'Percent' if measurand=='SoC' else 'A'}
        with connection() as c:c.execute("INSERT INTO ev2.meter_values(charger_id,connector_id,transaction_id,sampled_at,sample) VALUES('TEST_EVSE',%s,%s,%s,%s)",(connector,id,at,Jsonb(sample)))

    def tick(self):
        with connection() as c:policy.tick(c)

    def test_defaults_no_commands_and_no_existing_session_retrofit(self):
        self.session(seconds=120);self.sample();self.enable();self.tick()
        with connection() as c:
            self.assertEqual(c.execute('SELECT count(*) AS n FROM ev2.commands').fetchone()['n'],0)
            self.assertEqual(c.execute('SELECT count(*) AS n FROM ev2.policy_sessions126').fetchone()['n'],0)

    def test_soc_threshold_and_concurrent_ticks_queue_exactly_once(self):
        self.enable();self.session();self.sample()
        with ThreadPoolExecutor(max_workers=3) as pool:list(pool.map(lambda _:self.tick(),range(3)))
        self.tick()
        with connection() as c:
            rows=c.execute('SELECT * FROM ev2.commands').fetchall();self.assertEqual(len(rows),1)
            self.assertEqual(rows[0]['action'],'stop');self.assertEqual(rows[0]['payload']['transaction_id'],1001)
            self.assertIn('_policy126',rows[0]['payload'])
            policy.validate_policy(c,'TEST_EVSE',rows[0]['payload'])

    def test_disabled_before_dispatch_expires_pending_and_blocks_reenable_existing(self):
        self.enable();self.session();self.sample();self.tick()
        with connection() as c:
            cmd=c.execute('SELECT * FROM ev2.commands').fetchone()
            policy.save(c,defaults(),policy.latest(c)['id'],False,principal())
            self.assertEqual(c.execute('SELECT status FROM ev2.commands').fetchone()['status'],'expired')
            with self.assertRaises(control.ControlError):policy.validate_policy(c,'TEST_EVSE',cmd['payload'])
        self.enable();self.tick()
        with connection() as c:self.assertEqual(c.execute('SELECT count(*) AS n FROM ev2.commands').fetchone()['n'],1)

    def test_stale_wrong_transaction_and_wrong_connector_not_used(self):
        self.enable();self.session();self.sample(id=2);self.sample(connector=2);self.sample(at=datetime.now(timezone.utc)-timedelta(seconds=40));self.tick()
        with connection() as c:self.assertEqual(c.execute('SELECT count(*) AS n FROM ev2.commands').fetchone()['n'],0)

    def test_offline_or_other_command_never_queues_stop(self):
        self.enable();self.session();self.sample()
        with connection() as c:c.execute('DELETE FROM ev2.connections')
        self.tick()
        with connection() as c:self.assertEqual(c.execute('SELECT count(*) AS n FROM ev2.commands').fetchone()['n'],0)
        with connection() as c:
            token=uuid4();c.execute("INSERT INTO ev2.connections VALUES('TEST_EVSE',%s,now())",(token,))
            c.execute("INSERT INTO ev2.commands(id,charger_id,connection_token,action,payload) VALUES(%s,'TEST_EVSE',%s,'get_configuration','{}')",(uuid4(),token))
        self.tick()
        with connection() as c:self.assertEqual(c.execute("SELECT count(*) AS n FROM ev2.commands WHERE action='stop'").fetchone()['n'],0)

    def test_policy_snapshot_keeps_old_threshold_after_edit(self):
        self.enable(soc=90);self.session();self.sample(value='85');self.tick()
        self.enable(soc=80);self.tick()
        with connection() as c:
            self.assertEqual(c.execute('SELECT policy FROM ev2.policy_sessions126').fetchone()['policy']['soc_limit'],90)
            self.assertEqual(c.execute('SELECT count(*) AS n FROM ev2.commands').fetchone()['n'],0)

    def test_time_limit_without_soc(self):
        self.enable(mode='time',minutes=5)
        # Set an immutable policy in the past in this disposable fixture only.
        with connection() as c:
            c.execute("UPDATE ev2.policy_meta126 SET installed_at=now()-interval '1 hour'")
            c.execute("UPDATE ev2.policy_versions126 SET effective_at=now()-interval '1 hour' WHERE id=(SELECT max(id) FROM ev2.policy_versions126)")
        self.session(seconds=301);self.tick()
        with connection() as c:
            self.assertEqual(c.execute('SELECT kind FROM ev2.policy_events126').fetchone()['kind'],'limit_time')

    def test_low_current_episode_dedup_is_alert_only(self):
        self.enable(soc=100,low=True);self.session();self.sample(measurand='Current.Import',value='24')
        self.tick()
        with connection() as c:
            started=datetime.now(timezone.utc)-timedelta(minutes=5)
            c.execute('UPDATE ev2.sessions SET started_at=%s',(started,))
            c.execute("UPDATE ev2.policy_meta126 SET installed_at=now()-interval '1 hour'")
            state={'since':(datetime.now(timezone.utc)-timedelta(seconds=125)).isoformat(),'last':(datetime.now(timezone.utc)-timedelta(seconds=10)).isoformat(),'active':False,'episode':0}
            c.execute('UPDATE ev2.policy_sessions126 SET low_state=%s',(Jsonb(state),))
        self.sample(measurand='Current.Import',value='24');self.tick();self.tick()
        with connection() as c:
            self.assertEqual(c.execute("SELECT count(*) AS n FROM ev2.policy_events126 WHERE kind='low_current'").fetchone()['n'],1)
            self.assertEqual(c.execute('SELECT count(*) AS n FROM ev2.commands').fetchone()['n'],0)
            view=policy.monitor(c);self.assertTrue(view['items'][0]['low_current']);self.assertEqual(len(view['alerts']),1)

    def test_dispatch_requires_same_session_current_condition_and_ready(self):
        self.enable();self.session();self.sample();self.tick()
        with connection() as c:
            p=c.execute('SELECT payload FROM ev2.commands').fetchone()['payload']
            for altered in [{**p,'transaction_id':999},{**p,'_policy126':str(uuid4())}]:
                with self.assertRaises(control.ControlError):policy.validate_policy(c,'TEST_EVSE',altered)
            c.execute('UPDATE ev2.policy_meta126 SET dispatcher_ready=false')
            with self.assertRaises(control.ControlError):policy.validate_policy(c,'TEST_EVSE',p)

    def test_faults_count_transitions_and_separate_unknown_and_short_sessions(self):
        now=datetime.now(timezone.utc);start=now-timedelta(hours=1)
        with connection() as c:
            for i,(status,at) in enumerate([('Faulted',start-timedelta(seconds=5)),('Faulted',start+timedelta(seconds=2)),('Available',start+timedelta(seconds=3)),('Faulted',start+timedelta(seconds=4)),('Faulted',start+timedelta(seconds=5))]):
                c.execute("INSERT INTO ev2.events(charger_id,message_id,action,request,received_at) VALUES('TEST_EVSE',%s,'StatusNotification',%s,%s)",(str(i),Jsonb({'connector_id':1,'status':status}),at))
            for status in ['rejected','unknown','expired','accepted']:
                c.execute("INSERT INTO ev2.commands(id,charger_id,action,payload,status) VALUES(%s,'TEST_EVSE','start',%s,%s)",(uuid4(),Jsonb({'connector_id':1}),status))
            c.execute("INSERT INTO ev2.sessions VALUES(1001,'TEST_EVSE',1,'completed',%s,%s,'Local')",(now-timedelta(seconds=40),now-timedelta(seconds=1)))
            result=policy.faults(c,start,now+timedelta(seconds=1))['items'][0]
            self.assertEqual(result['fault_episodes'],1);self.assertEqual(result['rejected_starts'],1)
            self.assertEqual(result['unconfirmed_starts'],2);self.assertEqual(result['short_sessions'],1)
            detail=policy.decisions(c);self.assertEqual(detail['stopped'][0]['stop_label'],'إيقاف محلي من الماكينة')

    def test_optimistic_version_confirmation_mapping_and_dispatch_readiness(self):
        with connection() as c:
            version=policy.latest(c)['id'];config=defaults();config['groups']['chinese']['limits_enabled']=True
            with self.assertRaises(HTTPException):policy.save(c,config,version,False,principal())
            with self.assertRaises(HTTPException):policy.save(c,config,version,True,principal())
            policy.save(c,defaults(),version,False,principal())
            with self.assertRaises(HTTPException) as conflict:policy.save(c,defaults(),version,False,principal())
            self.assertEqual(conflict.exception.status_code,409)

    def test_roles_reject_customer_and_manager_settings_write(self):
        class Pool:
            connection=staticmethod(connection)
        app=FastAPI();app.state.store=types.SimpleNamespace(pool=Pool());policy.attach_policy126(app)
        for role in ['customer','accountant','manager','attendant']:
            app.dependency_overrides[principal]=lambda role=role:{'role':role,'actor':'test'}
            with TestClient(app) as client:
                settings_response=client.get('/owner/policy126/settings');self.assertEqual(settings_response.status_code,403)
                monitor_response=client.get('/staff/policy126/monitor')
                self.assertEqual(monitor_response.status_code,200 if role in ('manager','attendant') else 403)


if __name__=='__main__':unittest.main(verbosity=2)
