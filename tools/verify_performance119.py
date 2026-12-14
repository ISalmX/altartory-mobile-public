"""Exercise the production diagnostics queue under contention and flush/clear ordering."""
from pathlib import Path
import shutil,subprocess,tempfile

root=Path(__file__).resolve().parents[1]
s=(root/'AlTartoryEV/MainView.swift').read_text()
a=s.index('private enum StationDiagnostics114 {')
b=s.index('@MainActor\nprivate final class StationAppModel:',a)
code=s[a:b].replace('private ','')
def function119(name):
    start=s.index('private func '+name+'(')
    return s[start:s.index('\n}',start)+2].replace('private ','')
code+='\n'+function119('stationDate')+'\n'+function119('localDate')+'\n'
assert '.ultraThinMaterial' not in s and '.blur(' not in s
assert 'if phase == .background {StationDiagnostics114.flush119()}' in s
if not shutil.which('xcrun'):
    print('PASS: performance integration; contention tests require macOS')
    raise SystemExit

# Retain production ordering, but keep the timed flush pending until explicitly
# flushed so the test makes no assumption about machine speed or timer timing.
code=code.replace('deadline:.now()+1,execute:work','deadline:.now()+60,execute:work')
fixture=r'''
var request=URLRequest(url:URL(string:"https://manage.altartoryev.com/customer/sessions/987/detail?token=secret")!)
request.httpMethod="GET"
assert(stationDate("2026-10-19T12:30:00Z")==stationDate("2026-10-19T15:30:00.000+03:00"))
assert(stationDate("bad-date")==nil && stationDate(NSNull())==nil)
let expectedLabel="19/10/2026 · 3:30 م"
for _ in 0..<1000{assert(localDate("2026-10-19T12:30:00Z")==expectedLabel)}
assert(localDate("bad-date")=="—" && localDate(NSNull())=="—")
StationDiagnostics114.clear()
let gate=DispatchSemaphore(value:0),started=DispatchSemaphore(value:0)
StationDiagnostics114.io119.async{started.signal();gate.wait()}
started.wait()
// Watchdog prevents a broken synchronous logger from deadlocking this test.
DispatchQueue.global().asyncAfter(deadline:.now()+2){gate.signal()}
let at=Date()
StationDiagnostics114.record(request,status:200,milliseconds:17,outcome:"ok")
assert(Date().timeIntervalSince(at)<1,"UI logging must not wait for blocked diagnostics I/O")
gate.signal()
func entries119()->[[String:Any]]{
    let text=StationDiagnostics114.snapshot()
    assert(!text.contains("987") && !text.contains("token=") && !text.contains("secret"))
    let json=try! JSONSerialization.jsonObject(with:Data(text.utf8)) as! [String:Any]
    return json["requests"] as! [[String:Any]]
}
assert(entries119().count==1,"Immediate export must include previously submitted records")
DispatchQueue.concurrentPerform(iterations:500){i in
    StationDiagnostics114.record(request,status:200,milliseconds:i,outcome:"ok")
}
assert(entries119().count==200)
StationDiagnostics114.flush119()
StationDiagnostics114.io119.sync{}
let persisted=try! JSONSerialization.jsonObject(with:Data(contentsOf:StationDiagnostics114.file)) as! [[String:Any]]
assert(persisted.count==200)
StationDiagnostics114.io119.sync{StationDiagnostics114.cachedRows119=nil}
assert(entries119().count==200,"Persisted capped logs must reload correctly")
StationDiagnostics114.record(request,status:404,milliseconds:23,outcome:"http_error")
StationDiagnostics114.clear()
StationDiagnostics114.flush119()
StationDiagnostics114.io119.sync{}
assert(entries119().isEmpty,"Clear must not resurrect queued or previously persisted rows")
StationDiagnostics114.clear()
print("PASS: nonblocking record under I/O contention, concurrent bounded history, private export, durable flush and ordered clear")
'''
with tempfile.TemporaryDirectory() as tmp:
    p=Path(tmp)/'performance.swift';p.write_text('import Foundation\n'+code+fixture)
    executable=Path(tmp)/'performance'
    subprocess.run(['xcrun','swiftc',str(p),'-o',str(executable)],check=True)
    subprocess.run([str(executable)],check=True,timeout=20)
