"""Execute the production fleet loader independently of the personal portal/cache."""
from pathlib import Path
import subprocess,tempfile
r=Path(__file__).resolve().parents[1]
s=(r/'AlTartoryEV/MainView.swift').read_text()
def block(start):
 a=s.index(start)
 return s[a:s.index('\n}\n',a)+3]
code='\n'.join(block(x) for x in ['private func stationCancelled(', 'private struct FleetSnapshot121 {','private struct FleetLoad121 {','private func fetchFleet121('])
checks=r'''
let cars:[[String:Any]]=[["id":7,"plate_number":"12-34567"],["id":8,"plate_number":"12-76543"]]
let manager:[String:Any]=["fleet":["id":3,"name":"test","member_role":"manager"],"vehicles":cars]
var calls:[String]=[]
let fetched=try await fetchFleet121 { path in
 calls.append(path)
 if path=="/customer/fleet" {return manager}
 if path=="/customer/fleet/sessions" {return [["id":42,"vehicle_id":7,"start_method":"card"]] as [[String:Any]]}
 fatalError("Must not read the personal portal or owner fleet endpoints")
}
assert(calls==["/customer/fleet","/customer/fleet/sessions"])
assert(fetched.snapshot.isManager && fetched.snapshot.vehicles.count==2 && fetched.rows.count==1)
assert(fetched.rows[0]["id"] as? Int==42 && fetched.historyError==nil)
let driver:[String:Any]=["fleet":["id":3,"member_role":"driver"],"vehicles":[cars[0]]]
var driverCalls:[String]=[]
let driverResult=try await fetchFleet121{path in driverCalls.append(path);return driver}
assert(driverCalls==["/customer/fleet"] && !driverResult.snapshot.isManager && driverResult.rows.isEmpty)
var unlinkedCalls:[String]=[]
let unlinked=try await fetchFleet121{path in unlinkedCalls.append(path);return ["fleet":NSNull()] as [String:Any]}
assert(unlinkedCalls==["/customer/fleet"] && unlinked.snapshot.fleet==nil && unlinked.rows.isEmpty)
let invalidPayloads:[Any]=[[:], ["fleet":42], ["fleet":["member_role":"manager"]], ["fleet":["member_role":"manager"],"vehicles":"invalid"]]
for payload in invalidPayloads {
 do {_ = try FleetSnapshot121(payload);fatalError("Malformed data must not look like no membership or no vehicles")}catch{}
}
enum TestFailure:Error {case forbidden,connection}
do {_ = try await fetchFleet121{_ in throw TestFailure.connection};fatalError("Membership errors must propagate")}catch TestFailure.connection{}
let denied=try await fetchFleet121{path in
 if path=="/customer/fleet" {return manager}
 throw TestFailure.forbidden
}
assert(denied.snapshot.isManager && denied.snapshot.vehicles.count==2 && denied.historyError != nil)
let malformed=try await fetchFleet121{path in path=="/customer/fleet" ? manager:["unexpected":true]}
assert(malformed.historyError != nil)
let empty=try await fetchFleet121{path in
 if path=="/customer/fleet" {return manager}
 return [] as [[String:Any]]
}
assert(empty.rows.isEmpty && empty.historyError==nil)
do {
 _ = try await fetchFleet121{path in
  if path=="/customer/fleet" {return manager}
  throw URLError(.cancelled)
 }
 fatalError("Cancellation must not be rendered as an empty successful history")
}catch {assert(stationCancelled(error))}
print("PASS: fleet membership and all returned vehicles load independently; manager history uses only authenticated customer endpoints; drivers/unlinked cannot request history; errors and cancellation remain distinct")
'''
with tempfile.TemporaryDirectory() as td:
 p=Path(td)/'fleet121.swift'
 p.write_text('import Foundation\nenum StationAPIError:Error{case message(String)}\n'+code.replace('private ','')+checks)
 subprocess.run(['xcrun','swift',str(p)],check=True)
