"""Exercise native registration validation offline; never create a real account."""
from pathlib import Path
import subprocess,tempfile
s=(Path(__file__).resolve().parents[1]/'AlTartoryEV/MainView.swift').read_text()
start=s.index('private func registrationProblem(')
end=s.index('@MainActor\nprivate struct RegistrationView:',start)
validation=s[start:end]
a=s.index('private func nativeDigits(');b=s.index('@MainActor\nprivate final class NativeForm:',a)
helpers=s[a:b]
checks='''
func check(_ phone:String="0791234567",_ code:String="12",_ plate:String="34567",_ password:String="Charge123!",_ confirmation:String="Charge123!") -> String? {
    registrationProblem(name:"محمد خالد",phone:phone,code:code,plate:plate,vehicle:"BYD",password:password,confirmation:confirmation)
}
assert(check() == nil)
assert(check("٠٧٩١٢٣٤٥٦٧", "١٢", "٣٤٥٦٧") == nil)
assert(check("+962791234567") == nil)
assert(check("00962791234567") == nil)
assert(check("invalid") != nil)
assert(check("0791234567","1234") != nil)
assert(check("0791234567","12","ABC") != nil)
assert(check("0791234567","12","34567","password","password") != nil)
assert(check("0791234567","12","34567","Charge123!","different") != nil)
print("PASS: native registration matches phone, plate, password and confirmation policy")
'''
with tempfile.TemporaryDirectory() as tmp:
 p=Path(tmp)/'registration.swift';p.write_text('import Foundation\n'+helpers+validation+checks)
 subprocess.run(['xcrun','swift',str(p)],check=True)
assert 'result["status"] as? String == "pending"' in s
assert 'model.api("/auth/register", method: "POST"' in s
assert 'StationStyle.accent(_' not in s
assert 'static func accent(_ role: String) -> Color { brand }' in s
assert 'if model.restoringSession' in s
for role in ('customer','owner','staff'): assert f'tartory.{role}.selected-tab' in s
assert 'StationBrandMark(size: 84)' in s
print('PASS: pending approval contract, unified brand, logo and restored primary tabs')
