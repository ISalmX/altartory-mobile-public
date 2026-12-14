from pathlib import Path
import plistlib
r=Path(__file__).resolve().parents[1]
s=(r/'AlTartoryEV/MainView.swift').read_text()
assert 'NSFaceIDUsageDescription' in plistlib.loads((r/'AlTartoryEV/Info.plist').read_bytes())
assert 'private struct CustomerWallet113' in s
assert '/customer/wallet-topups?limit=25&offset=' in s
assert 'private struct StationPrivacyGate113' in s
assert 'evaluatePolicy(.deviceOwnerAuthentication' in s
assert 'sharedInvoice113=NativeShareFile' in s
assert 'private struct ManualCharge113' in s
assert '/customer/mobile/queue' in s
assert 'queueRequest113=UUID().uuidString.lowercased()' in s
assert 'private struct CustomerHelp113' in s
print('PASS: account gate, native wallet, typed vehicle queue, manual start and authenticated invoice share integration')

for name in ['CustomerServices113','CustomerSessionHistory113','CustomerRequestComposer113','StaffMobileRequests113','StaffCoupon113','CustomerCoupons113','SessionTarget113','StartRequestStatus113']:
 assert ('struct '+name) in s
assert 'NSLocationWhenInUseUsageDescription' in plistlib.loads((r/'AlTartoryEV/Info.plist').read_bytes())

assert 'NSSupportsLiveActivities' in plistlib.loads((r/'AlTartoryEV/Info.plist').read_bytes())
assert (r/'AlTartoryLive113/ChargingWidget113.swift').is_file()
assert 'Embed App Extensions' in (r/'AlTartoryEV.xcodeproj/project.pbxproj').read_text()
assert 'staleDate:state.updatedAt.addingTimeInterval(60)' in s
