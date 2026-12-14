"""Exercise exact telemetry formatting, stop contracts and account-scoped deduplication offline."""
from pathlib import Path
import platform,subprocess,tempfile
r=Path(__file__).resolve().parents[1];s=(r/'AlTartoryEV/MainView.swift').read_text()
start=s.index('// Live139:');end=s.index('// Parity135:',start);live=s[start:end]
assert live.count('model.api(')==1
assert 'model.isCustomer ? list(model.portal["active"]):list(model.staff["active"])' in live
assert 'rows.contains(where:' in live and 'model.noticeScope' in live
assert 'pending.insert(token);model.busy=true' in live
assert 'if case StationAPIError.http(let code,_) = error, (400..<500).contains(code)' in live
assert 'if model.designPreview' not in live # guard is part of the preflight condition
assert '!model.designPreview' in live
assert 'LiveChargingCard139(model:model,session:session)' in s
assert s.count('LiveChargingCard139(model:model,session:row)')>=4
assert 'Task.sleep' not in live and 'Timer' not in live
assert 'Task.sleep(nanoseconds:10_000_000_000)' in s
assert 'ProgressView(value:min(max(soc,0),100),total:100)' in live
assert '.confirmationDialog("إيقاف جلسة #' in live
if platform.system()!='Darwin':
 print('PASS: role/active/account guards, shared cards and one refresh loop; Swift execution requires macOS')
 raise SystemExit

def block(start):
 a=s.index(start);return s[a:s.index('\n}\n',a)+3]
helpers='\n'.join(block(x) for x in ['private func numeric(', 'private func decimal(', 'private func liveReading139(', 'private func liveStopRequest139('])
checks=r'''
assert(liveReading139([:],key:"soc_percent",digits:0,unit:"%") == "غير متاحة")
assert(liveReading139(["telemetry":["soc_percent":["value":NSNull()]]],key:"soc_percent",digits:0,unit:"%") == "غير متاحة")
assert(liveReading139(["telemetry":["soc_percent":["value":0]]],key:"soc_percent",digits:0,unit:"%") == "0 %")
assert(liveReading139(["telemetry":["current_a":["value":133,"stale":true]]],key:"current_a",digits:1,unit:"A").contains("قراءة قديمة"))
for role in ["customer","customer_vip","owner","manager","attendant"] {
 let(path,body)=try liveStopRequest139(role:role,id:3127)
 let customer=["customer","customer_vip"].contains(role)
 assert(path == (customer ? "/customer/sessions/3127/stop":"/staff/orders/3127/stop"))
 assert(body.count==1)
 assert(UUID(uuidString:body[customer ? "command_id":"request_id"] as! String) != nil)
}
for role in ["accountant","guest",""] {do{_ = try liveStopRequest139(role:role,id:1);assertionFailure("unauthorized")}catch{}}
do{_ = try liveStopRequest139(role:"owner",id:0);assertionFailure("bad id")}catch{}
print("PASS: actual telemetry and exact customer/staff stop payloads")
'''
store=live[live.index('@MainActor private final class LiveStopStore139:'):live.index('private struct LiveReadings139:')]
mock=r'''
private func list(_ value:Any?)->[[String:Any]]{value as? [[String:Any]] ?? []}
private func stationWriteFailure(_ error:Error)->String{"uncertain"}
@MainActor private final class StationAppModel {
 var noticeScope="customer:1",role="customer",busy=false,designPreview=false,message:String?
 var isCustomer:Bool{["customer","customer_vip"].contains(role)}
 var portal:[String:Any]=["active":[["id":3127]]],staff:[String:Any]=[:]
 var requests:[(String,[String:Any])]=[],failure:Error?
 func api(_ path:String,method:String,body:[String:Any])async throws->Any{requests.append((path,body));if let failure{throw failure};return [:]}
 func refreshAfterWrite()async{}
}
@main struct Run {
 @MainActor static func main()async throws {
 let store=LiveStopStore139(),model=StationAppModel()
 await store.send(model,3127);await store.send(model,3127)
 assert(model.requests.count==1 && store.pending.contains(store.key(model,3127)))
 model.noticeScope="customer:2";await store.send(model,3127);assert(model.requests.count==2)
 let count=model.requests.count;await store.send(model,999);assert(model.requests.count==count)
 model.noticeScope="customer:3";model.failure=URLError(.timedOut);await store.send(model,3127);await store.send(model,3127);assert(model.requests.count==count+1)
 model.noticeScope="customer:4";model.failure=StationAPIError.http(403,"forbidden");await store.send(model,3127);assert(!store.pending.contains(store.key(model,3127)))
 model.noticeScope="accountant:1";model.role="accountant";model.staff=["active":[["id":3127]]];model.failure=nil
 let before=model.requests.count;await store.send(model,3127);assert(model.requests.count==before)
 print("PASS: active/account scope, accepted duplicate stops, uncertain transport and definitive rejection")
 }
}
'''
with tempfile.TemporaryDirectory() as td:
 p=Path(td)/'readings.swift';p.write_text('import Foundation\nenum StationAPIError:Error{case message(String);case http(Int,String)}\n'+helpers+checks)
 subprocess.run(['xcrun','swift',str(p)],check=True)
 p=Path(td)/'stop.swift';exe=Path(td)/'stop'
 p.write_text('import Foundation\nimport Combine\nenum StationAPIError:Error{case message(String);case http(Int,String)}\n'+helpers+store+mock)
 subprocess.run(['xcrun','swiftc','-parse-as-library',str(p),'-o',str(exe)],check=True)
 subprocess.run([str(exe)],check=True)
