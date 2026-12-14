import copy
from datetime import datetime,timedelta,timezone
import sys
from pathlib import Path
import unittest
sys.path.insert(0,str(Path(__file__).resolve().parent/'files'))
from policy126_core import defaults,clean_config,telemetry,limit_reason,low_current,stop_label

NOW=datetime(2026,10,20,tzinfo=timezone.utc)


class CoreTests(unittest.TestCase):
    def test_defaults_are_off_and_ccs_requires_mapping(self):
        c=defaults();self.assertEqual(clean_config(c),c)
        self.assertTrue(all(not p['limits_enabled'] and not p['low_enabled'] for p in c['groups'].values()))
        self.assertIsNone(c['mapping']['CCS1']);self.assertIsNone(c['mapping']['CCS2'])
        c['groups']['korean']['limits_enabled']=True
        with self.assertRaises(ValueError):clean_config(c)
        c['mapping']['CCS2']='korean';clean_config(c)

    def test_invalid_and_noninteger_settings(self):
        for key,value in [('soc_limit',101),('minutes_limit',0),('low_seconds',0),('amps_limit',True),('limits_enabled',1)]:
            c=defaults();c['groups']['chinese'][key]=value
            with self.subTest(key=key),self.assertRaises(ValueError):clean_config(c)

    def test_valid_telemetry_units_location_and_freshness(self):
        def r(sample,seconds=0):return {'sampled_at':NOW-timedelta(seconds=seconds),'sample':sample}
        current={'measurand':'Current.Import','value':'25000','unit':'mA','location':'Outlet'}
        soc={'measurand':'SoC','value':'80','unit':'Percent'}
        out=telemetry([r(current),r(soc)],NOW-timedelta(hours=1),NOW)
        self.assertEqual(out['current_a']['value'],25)
        self.assertEqual(out['soc_percent']['value'],80)
        for sample in [{**current,'phase':'L1'},{**current,'location':'Inlet'},
                       {**current,'value':'NaN'},{**current,'value':'-1'},
                       {**current,'unit':'W'},{**soc,'value':'101'}]:
            self.assertEqual(telemetry([r(sample)],NOW-timedelta(hours=1),NOW),{})
        self.assertEqual(telemetry([r(current,31)],NOW-timedelta(hours=1),NOW),{})
        self.assertEqual(telemetry([r(current,-1)],NOW-timedelta(hours=1),NOW),{})

    def test_limit_modes_thresholds_and_unknown_soc(self):
        p={**defaults()['groups']['chinese'],'limits_enabled':True}
        for mode,elapsed,soc,expected in [('soc',100,79,None),('soc',100,80,'limit_soc'),
           ('soc',1900,None,None),('time',1799,90,None),('time',1800,None,'limit_time'),
           ('either',1900,90,'limit_soc'),('either',1800,None,'limit_time')]:
            p['mode']=mode;r={} if soc is None else {'soc_percent':{'value':soc}}
            self.assertEqual(limit_reason(p,r,NOW-timedelta(seconds=elapsed),NOW),expected)
        p['limits_enabled']=False
        self.assertIsNone(limit_reason(p,{'soc_percent':{'value':100}},NOW-timedelta(hours=5),NOW))

    def test_low_current_continuity_dedup_and_recovery(self):
        p={**defaults()['groups']['chinese'],'low_enabled':True};state={};events=[]
        started=NOW-timedelta(seconds=60)
        def advance(seconds,value):
            nonlocal state
            at=NOW+timedelta(seconds=seconds)
            state,event=low_current(p,state,{'current_a':{'value':value,'at':at.isoformat()}},started,at,True)
            if event:events.append(event)
        for seconds in range(0,131,10):advance(seconds,25)
        self.assertEqual(events,['low_current']);self.assertTrue(state['active'])
        advance(130,25);self.assertEqual(events,['low_current'])
        for seconds in [140,150,160]:advance(seconds,32)
        self.assertTrue(state['active'])
        advance(170,32);self.assertFalse(state['active']);self.assertEqual(events,['low_current','current_recovered'])
        for seconds in range(180,301,10):advance(seconds,24)
        self.assertEqual(events.count('low_current'),2);self.assertEqual(state['episode'],2)

    def test_missing_paused_grace_and_gap_are_not_low_duration(self):
        p={**defaults()['groups']['chinese'],'low_enabled':True}
        r={'current_a':{'value':0,'at':NOW.isoformat()}}
        for started,charging,reading in [(NOW,True,r),(NOW-timedelta(hours=1),False,r),(NOW-timedelta(hours=1),True,{})]:
            state,event=low_current(p,{},reading,started,NOW,charging)
            self.assertIsNone(event);self.assertFalse(state['active'])
        old={'since':(NOW-timedelta(seconds=120)).isoformat(),'last':(NOW-timedelta(seconds=40)).isoformat(),'episode':0}
        state,event=low_current(p,old,r,NOW-timedelta(hours=1),NOW,True)
        self.assertIsNone(event);self.assertEqual(state['since'],NOW.isoformat())

    def test_unknown_stop_reason_not_inferred(self):
        self.assertEqual(stop_label('Other'),'غير محدد');self.assertEqual(stop_label(None),'غير محدد')
        self.assertNotEqual(stop_label('Local'),'غير محدد')


if __name__=='__main__':unittest.main(verbosity=2)
