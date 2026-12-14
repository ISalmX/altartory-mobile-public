"""Exercise the actual Foundation presentation and merge helpers used by SwiftUI."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[1]
s=(root/'AlTartoryEV/MainView.swift').read_text()
helpers=s[s.index('private func textValue('):s.index('private func statusLabel(')]
checks='''
assert(decimal("18.71717413778745") == "18.7")
assert(decimal(NSNull()) == "—")
assert(textValue(["L1":270.15]) == "—")
assert(numeric("NaN") == nil)
let merged = mergeSessions([["id": 1, "customer_name":"محمد", "energy_kwh":NSNull()]], updates:[["id":1,"customer_name":NSNull(),"delivered_kwh":"18.42","billing":["amount_jod":"3.500"]]])
assert(merged.count == 1)
assert(textValue(merged[0]["customer_name"]) == "محمد")
assert(decimal(merged[0]["delivered_kwh"], digits:2) == "18.42")
assert(amount((merged[0]["billing"] as? [String:Any])?["amount_jod"]) == "3.500 د.أ")
assert(validValue(NSNull(), "4.002") as? String == "4.002")
print("PASS: exact native formatting, missing values, dictionary rejection and live/history merge")
'''
with tempfile.TemporaryDirectory() as tmp:
 p=Path(tmp)/'native-data.swift';p.write_text('import Foundation\n'+helpers+'\n'+checks)
 subprocess.run(['xcrun','swift',str(p)],check=True)
