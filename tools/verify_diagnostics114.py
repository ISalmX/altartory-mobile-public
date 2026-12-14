from pathlib import Path
import subprocess,tempfile,shutil
root=Path(__file__).resolve().parents[1]
s=(root/'AlTartoryEV/MainView.swift').read_text()
a=s.index('private enum StationDiagnostics114 {');b=s.index('@MainActor\nprivate final class StationAppModel:',a)
code=s[a:b].replace('private ','')
assert s.count('session.data(for:')==1,'Every HTTP call must use the logger wrapper'
assert s.count('diagnosticData114(for:')==3
assert 'sheet(isPresented:$showDiagnostics114)' in s
assert 'No request/response content' in code
assert 'suffix(200)' in code
assert 'httpBody' not in code and 'allHTTPHeaderFields' not in code and 'localizedDescription' not in code
assert 'هذه الخدمة تحتاج تحديث السيرفر 113' in s
if not shutil.which('xcrun'):
 print('PASS: diagnostics integration/static privacy checks; Swift checks require macOS')
 raise SystemExit
fixture='''
let url=URL(string:"https://manage.altartoryev.com/customer/mobile/sessions/2198/detail?phone=962791234567&token=secret")!
assert(StationDiagnostics114.route(url)=="/customer/mobile/sessions/:value/detail")
assert(!StationDiagnostics114.route(URL(string:"https://manage.altartoryev.com/cards/private-card-123")!).contains("private-card"))
var request=URLRequest(url:url);request.httpMethod="POST";request.httpBody=Data("password=supersecret".utf8);request.setValue("credential-cookie",forHTTPHeaderField:"Cookie")
StationDiagnostics114.clear()
StationDiagnostics114.record(request,status:404,milliseconds:23,outcome:"http_error")
var text=StationDiagnostics114.snapshot()
for secret in ["supersecret","credential-cookie","962791234567","token=","2198"] {assert(!text.contains(secret))}
assert(text.contains("http_error") && text.contains("404"))
for _ in 0..<205 {StationDiagnostics114.record(request,status:200,milliseconds:1,outcome:"ok")}
let json=try JSONSerialization.jsonObject(with:Data(StationDiagnostics114.snapshot().utf8)) as! [String:Any]
assert((json["requests"] as! [[String:Any]]).count==200)
StationDiagnostics114.clear()
print("PASS: production Swift diagnostics redacts identifiers/queries/secrets, caps history and exports valid JSON")
'''
with tempfile.TemporaryDirectory() as tmp:
 p=Path(tmp)/'logs.swift';p.write_text('import Foundation\n'+code+fixture)
 exe=Path(tmp)/'logs';subprocess.run(['xcrun','swiftc',str(p),'-o',str(exe)],check=True);subprocess.run([str(exe)],check=True)
