"""Navigation-only update: preserve money/charging/authorization and account coverage."""
from pathlib import Path
import hashlib, json, platform, re, subprocess, tempfile
root=Path(__file__).resolve().parents[1]
s=(root/'AlTartoryEV/MainView.swift').read_text()
guards=json.loads((root/'tools/navigation128-guards.json').read_text())
for start,end,digest in guards:
 a=s.index(start);b=s.index(end,a)
 assert hashlib.sha256(s[a:b].encode()).hexdigest()==digest, 'Non-navigation contract changed: '+start
raw=re.search(r'Data\(#"""\s*(\[.*?\])\s*"""#',s,re.S).group(1)
rows=json.loads(raw)
assert len(rows)==187 and len({r['id'] for r in rows})==187
# No network or writes belong in the navigation layer: it only selects existing screens.
nav=s[s.index('// Navigation128 changes presentation only.'):]
for forbidden in ['model.api(', 'URLSession', '.task', '.onAppear', 'Task {', 'Task{']:
 assert forbidden not in nav, forbidden
assert 'model.serviceVisible($0) && navigationArea128($0)==section' in nav
assert 'Set(services.map(\\.group)).subtracting(serviceGroupOrder)' in nav
# Fleet load must remain reachable independently of a failed cached membership request.
a=s.index('private struct CustomerAccount:');b=s.index('private struct OwnerHome:',a)
assert 'FleetInvoices120(model:model)' in s[a:b] and 'if model.hasFleet' not in s[a:b]
assert s[a:b].count('CustomerWallet113(model:model)')==1
# Compile and execute the real routing function and visibility rules on macOS CI.
if platform.system()!='Darwin':
 print('PASS: 187 contracts and protected source unchanged; Swift routing execution requires macOS CI')
 raise SystemExit
code=s[s.index('private struct NativeField:'):s.index('private func serviceIcon(')]
code+=s[s.index('private let nativeServiceCatalog:'):s.index('// Account-scoped local event inbox.')]
code+=s[s.index('private enum NavigationArea128:'):s.index('@MainActor\nprivate struct NavigationSection128:')]
checks=r'''
let all=Set(nativeServiceCatalog.map(\.id))
let grouped=NavigationArea128.allCases.flatMap { area in nativeServiceCatalog.filter{navigationArea128($0)==area}.map(\.id) }
assert(grouped.count==all.count && Set(grouped)==all)
for role in ["owner","manager","attendant","accountant","customer","customer_vip","guest"] {
 let allowed=nativeServiceCatalog.filter{nativeServiceVisible($0,role:role)}
 let actual=NavigationArea128.allCases.flatMap{area in allowed.filter{navigationArea128($0)==area}.map(\.id)}
 assert(Set(actual)==Set(allowed.map(\.id)) && actual.count==allowed.count)
}
private func area(_ id:String)->NavigationArea128 {navigationArea128(nativeServiceCatalog.first{$0.id==id}!)}
assert(area("api.chargers") == .operations)
assert(area("accounting_api.topup") == .finance)
assert(area("loyalty25.adjust_points") == .customers)
assert(area("accounting_api.customer_password") == .settings)
assert(!nativeServiceCatalog.filter{navigationArea128($0) == .team}.contains{$0.roles.contains("customer")})
private let unknown=NativeService(id:"future",title:"future",group:"future group",path:"/future",method:"GET",roles:["owner"],parameters:[],fields:[],file:false)
assert(navigationArea128(unknown) == .settings)
print("PASS: every role retains exactly its allowed services; unknown future services have a destination; money, points, password and operations routing exercised")
'''
with tempfile.TemporaryDirectory() as td:
 p=Path(td)/'navigation.swift';p.write_text('import Foundation\n'+code+checks)
 subprocess.run(['xcrun','swift',str(p)],check=True)
