"""Exercise native credit payloads and history cursors; retain operational guards."""
from pathlib import Path
import json,hashlib,re,subprocess,tempfile,platform
root=Path(__file__).resolve().parents[1]
s=(root/'AlTartoryEV/MainView.swift').read_text()
for start,end,digest in json.loads((root/'tools/navigation128-guards.json').read_text()):
    a=s.index(start);b=s.index(end,a)
    assert hashlib.sha256(s[a:b].encode()).hexdigest()==digest, start
# The new screens use installed APIs, never substitute local invoice/credit maths.
new=s[s.index('// Parity135:'):s.index('// Navigation128 changes presentation only.')]
# Later screens (payroll/cheques) added their own PUTs; the credit-limit screen still has exactly one.
assert new.count('/staff/customer-credit129/\\(wallet)",method:"PUT"')==1
assert 'model.isOwner,let version' in new
assert 'canEdit && model.isOwner' in new
for path in ['/staff/customer-credit129','/customer/charging-credit129','/staff/accountant/overview130','/staff/accountant/shift-history130']:
    assert path in new
assert '"expected_version":version' in new and '"limit_jod":value' in new
assert 'data["items"] as? [[String:Any]]' in new
assert 'row["last_handover"] as? [String:Any]' in new
assert '(row["snapshot"] as? [String:Any])?["due_jod"]' in new
assert 'let decimal=Decimal(string:value' in new
assert 'Task.sleep' not in new and 'Timer' not in new
for old in ['charged_jod','topped_up_jod','handed_over_jod']:
    assert old not in new
a=s.index('            if model.role=="accountant"{');b=s.index('            }else{',a)
assert 'AccountantOverview135' in s[a:b] and 'AccountantHistory135' in s[a:b]
assert 'CustomerCredit135(model:model)' in s and 'CreditDirectory135(model:model)' in s
if platform.system()!='Darwin':
    print('PASS: protected charging/auth/catalog bytes unchanged, role gates and exact website routes; Swift execution pending macOS')
    raise SystemExit
def block(start):
    a=s.index(start);return s[a:s.index('\n}\n',a)+3]
code='import Foundation\nenum StationAPIError:Error {case message(String)}\n'
code+='\n'.join(block(x).replace('private ','') for x in ['private func nativeDigits(', 'private func stationDate(', 'private func parityQuery135(', 'private func creditPayload135(', 'private func shiftQuery135('])
code+=r'''
func rejects(_ work:()throws->Void){do{try work();assertionFailure("invalid input accepted")}catch{}}
let good=try creditPayload135(enabled:true,limit:"١٠٫١٢٥",version:7,reason:"سبب التعديل")
assert(good["limit_jod"] as? String == "10.125")
assert(good["enabled"] as? Bool == true)
assert(good["expected_version"] as? Int == 7)
assert(Set(good.keys)==Set(["enabled","limit_jod","expected_version","reason"]))
for value in ["-1","NaN","Infinity","1e2","1.0001","1000000000000","0",""] {
    rejects {_ = try creditPayload135(enabled:true,limit:value,version:1,reason:"valid reason")}
}
_ = try creditPayload135(enabled:false,limit:"0",version:0,reason:"تعطيل الصلاحية")
rejects {_ = try creditPayload135(enabled:true,limit:"10",version:-1,reason:"valid reason")}
rejects {_ = try creditPayload135(enabled:true,limit:"10",version:1,reason:"   ")}
let start=Date(timeIntervalSince1970:1800000000),end=start.addingTimeInterval(3600)
let id="00000000-0000-0000-0000-000000000123"
let before="2026-10-21T18:00:00.123456+03:00"
let path=try shiftQuery135(operatorID:"8",filterDates:true,start:start,end:end,cursor:["before":before,"before_id":id])
let parts=URLComponents(string:path)!
let items=Dictionary(uniqueKeysWithValues:parts.queryItems!.map{($0.name,$0.value!)})
assert(parts.path=="/staff/accountant/shift-history130")
assert(path.contains("%2B03"))
assert(items["operator_id"]=="8" && items["before"]==before && items["before_id"]==id)
assert(items["start"]!.hasSuffix("Z") && items["end"]!.hasSuffix("Z"))
let all=try shiftQuery135(operatorID:"",filterDates:false,start:end,end:start,cursor:nil)
assert(!all.contains("operator_id") && !all.contains("start="))
rejects {_ = try shiftQuery135(operatorID:"8",filterDates:true,start:end,end:start,cursor:nil)}
rejects {_ = try shiftQuery135(operatorID:"invalid",filterDates:false,start:start,end:end,cursor:nil)}
rejects {_ = try shiftQuery135(operatorID:"8",filterDates:false,start:start,end:end,cursor:["before":before])}
rejects {_ = try shiftQuery135(operatorID:"8",filterDates:false,start:start,end:end,cursor:["before":"bad","before_id":id])}
let search="وهبة & 123+"
let searched=parityQuery135("/staff/customer-credit129",[URLQueryItem(name:"q",value:search)])
assert(searched.contains("%2B"))
assert(URLComponents(string:searched)!.queryItems!.first!.value==search)
print("PASS: exact decimal Arabic credit limits, immutable CAS payload, invalid limits/reasons, Amman-aware history filters, complete cursor pairs and encoded search")
'''
with tempfile.TemporaryDirectory() as td:
    p=Path(td)/'parity.swift';p.write_text(code)
    subprocess.run(['xcrun','swift',str(p)],check=True)
