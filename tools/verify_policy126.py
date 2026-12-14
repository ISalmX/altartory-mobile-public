from pathlib import Path
import subprocess,tempfile
r=Path(__file__).resolve().parents[1]
s=(r/'AlTartoryEV/MainView.swift').read_text()
def block(start):
 a=s.index(start);return s[a:s.index('\n}\n',a)+3]
helpers='\n'.join(block(x) for x in ['private func numeric(', 'private func lowAlertFresh126(', 'private struct PolicyGroup126:'])
checks='''
let now=Date(timeIntervalSince1970:1800000000)
let f=ISO8601DateFormatter()
let fresh=f.string(from:now.addingTimeInterval(-10))
let old=f.string(from:now.addingTimeInterval(-31))
var row:[String:Any]=["low_current":true,"_monitor_at":fresh,"telemetry":["current_a":["value":24,"at":fresh]]]
assert(lowAlertFresh126(row,now:now))
row["_monitor_at"]=old;assert(!lowAlertFresh126(row,now:now))
row["_monitor_at"]=fresh;row["telemetry"]=["current_a":["value":24,"at":old]];assert(!lowAlertFresh126(row,now:now))
row["low_current"]=false;assert(!lowAlertFresh126(row,now:now))
assert(!lowAlertFresh126([:],now:now))
var group=PolicyGroup126();assert(!group.limits_enabled && !group.low_enabled)
group.soc_limit=90;group.minutes_limit=45;group.amps_limit=25
let data=try JSONEncoder().encode(group)
let decoded=try JSONDecoder().decode(PolicyGroup126.self,from:data)
assert(decoded.soc_limit==90 && decoded.minutes_limit==45 && decoded.amps_limit==25)
let keys=Set((try JSONSerialization.jsonObject(with:data) as! [String:Any]).keys)
assert(keys==Set(["limits_enabled","mode","soc_limit","minutes_limit","low_enabled","amps_limit","low_seconds","startup_seconds"]))
print("PASS: native policy defaults, adjustable values and stale-alert rejection")
'''
with tempfile.TemporaryDirectory() as td:
 p=Path(td)/'policy126.swift'
 p.write_text('import Foundation\nfunc stationDate(_ v:Any?)->Date? { guard let x=v as? String else{return nil};return ISO8601DateFormatter().date(from:x) }\n'+helpers.replace('private ','')+checks)
 subprocess.run(['xcrun','swift',str(p)],check=True)
for name in ['PolicyDashboard126','PolicySettings126','PolicyDecisions126','PolicyFaults126']:
 assert 'struct '+name+':' in s
assert 'categoryMonitor126=[:]' in s.replace(' ','')
assert 'expected_version' in s and 'confirmed' in s and 'policy-low:' in s
assert 'while !Task.isCancelled' in s
