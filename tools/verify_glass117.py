"""Protect operational contracts during a presentation-only redesign; exercise queue labels."""
from pathlib import Path
import hashlib,json,subprocess,tempfile
r=Path(__file__).resolve().parents[1];s=(r/'AlTartoryEV/MainView.swift').read_text()
GUARDS117=[["@MainActor\nprivate final class StationAppModel:", "private enum StationStyle {", "900cf5c0c660ac516adcfe0945b1163c40083f31578465a2ae767303784bc03b"], ["private let nativeServiceCatalog:", "// Account-scoped local event inbox.", "6f55def4623856c5940e9b2f094e1c82855f065bf8785d6b25ffdfac29413c52"], ["@MainActor\nprivate struct CustomerQueue:", "@MainActor\nprivate struct CustomerAccount:", "5a0bd173cedffe353ec0a101754d4336bfff357bfe28d6601c38948d1caf97a0"], ["@MainActor private struct CustomerRequestComposer113:", "@MainActor private struct CustomerSessionHistory113:", "324794d5875063de6259a99ea8e4487b18878c6b059e0a4fa86fc7a1e4075f4a"]]
# 125 explicitly retires rescue creation; the composer guard hash includes that single allowlist guard.
# 120 changes only the two named visual button styles within protected screens.
# Canonicalize those exact modifiers; every action and operational byte remains guarded.
guard_source=s.replace('.buttonStyle(StationPrimary120())','.buttonStyle(.borderedProminent)').replace('.buttonStyle(StationSecondary120())','.buttonStyle(.bordered)')
for start,end,expected in GUARDS117:
 a=guard_source.index(start);b=guard_source.index(end,a)
 assert hashlib.sha256(guard_source[a:b].encode()).hexdigest()==expected, 'Protected operational source changed: '+start

def block(start):
 a=s.index(start);return s[a:s.index('\n}\n',a)+3]
helpers=block('private func textValue(')+block('private func numeric(')+block('private func statusLabel(')+block('private func glassQueueDetail117(')
checks='''
assert(glassQueueDetail117([],vehicleID:"9")=="احجز دورك")
assert(glassQueueDetail117([["vehicle_id":9,"state":"waiting","ahead":2]],vehicleID:"9")=="قدامك سيارتين")
assert(glassQueueDetail117([["vehicle_id":10,"state":"waiting","ahead":2]],vehicleID:"9")=="عندك دور لسيارة أخرى")
assert(glassQueueDetail117([["vehicle_id":9,"state":"waiting","ahead":0]],vehicleID:"9")=="بانتظار النداء")
assert(glassQueueDetail117([["vehicle_id":9,"state":"waiting","ahead":NSNull()]],vehicleID:"9")=="بانتظار النداء")
assert(glassQueueDetail117([["vehicle_id":9,"state":"called","ahead":0]],vehicleID:"9")=="حان دورك · أكّد حضورك")
assert(glassQueueDetail117([["vehicle_id":9,"state":"paused","ahead":2]],vehicleID:"9")=="دورك مؤجّل")
print("PASS: queue card shows the selected car, distinguishes a call from zero ahead, and never invents unknown counts")
'''
with tempfile.TemporaryDirectory() as td:
 p=Path(td)/'glass-labels.swift';p.write_text('import Foundation\n'+helpers+checks);subprocess.run(['xcrun','swift',str(p)],check=True)
print('PASS: version116 account, network, money, queue and native-service contracts are unchanged')

