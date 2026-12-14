"""Exercise actual Foundation helpers offline, including event transition policy."""
from pathlib import Path
import tempfile,subprocess
root=Path(__file__).resolve().parents[1]
s=(root/'AlTartoryEV/MainView.swift').read_text()
helpers=s[s.index('private func textValue('):s.index('private func localDate(')]
checks=r'''
assert(sessionMinutes(["started_at":"2026-10-18T10:00:00Z","stopped_at":"2026-10-18T10:31:00.000Z","status":"completed"]) == "31")
assert(sessionMinutes(["started_at":"2026-10-18T10:00:00Z","status":"active"],now:stationDate("2026-10-18T10:05:00Z")!) == "5")
assert(sessionMinutes(["status":"completed","started_at":"invalid"]) == "—")
assert(sessionMinutes(["status":"completed","started_at":"2026-10-18T10:00:00Z"]) == "—")
assert(sessionMinutes(["started_at":"2026-10-18T10:00:00Z","stopped_at":"2026-10-18T09:59:00Z"]) == "—")
assert(sessionMinutes(["elapsed_seconds":120]) == "2")
assert(vehicleName(["vehicle_type":"id-4"]) == "Volkswagen ID.4")
assert(vehicleName(["vehicle_type":"BYD Song L"]) == "BYD Song L")
func change(_ baseline:Bool=true,_ old:String?="active",_ value:String="completed",_ kind:String="sessions",_ key:String="session:1",_ permitted:[String]=["sessions"],_ enabled:Bool=true) -> Bool {
 shouldRecordNotice(hasBaseline:baseline,previous:old,value:value,kind:kind,key:key,permitted:permitted,enabled:enabled)
}
assert(change())
assert(!change(false))
assert(!change(true,"active","active"))
assert(!change(true,nil,"completed"))
assert(change(true,nil,"active"))
assert(!change(true,"active","completed","sessions","session:1",["sessions"],false))
assert(!change(true,"off","danger","load","load:mode",["sessions"]))
assert(!change(true,nil,"offline","chargers","connection:1",["chargers"]))
assert(change(true,"online","offline","chargers","connection:1",["chargers"]))
assert(change(true,"offline","online","chargers","connection:1",["chargers"]))
assert(!change(true,nil,"10","wallet","wallet:1",["wallet"]))
assert(!change(true,nil,"normal","chargers","fault:1",["chargers"]))
assert(change(true,"normal","fault","chargers","fault:1",["chargers"]))
assert(sessionNoticeText(state:"completed",id:"100").title == "انتهى شحن مركبتك")
assert(sessionNoticeText(state:"active",id:"100").body.contains("بدأت"))
assert(sessionNoticeText(state:"needs_review",id:"100").body.contains("مراجعة"))
assert(queueNoticeText(state:"called",number:7,ahead:0).title == "حان دورك للشحن")
assert(queueNoticeText(state:"waiting",number:7,ahead:0).title != "حان دورك للشحن")
assert(queueNoticeText(state:"waiting",number:7,ahead:2).body.contains("سيارتان"))
assert(queueNoticeText(state:"waiting",number:7,ahead:3).body.contains("3 سيارات"))
assert(queueNoticeText(state:"waiting",number:7,ahead:NSNull()).body.contains("غير متوفر"))
assert(!change(true,"normal","normal","wallet","low-wallet:40",["wallet"]))
assert(change(true,"normal","low","wallet","low-wallet:40",["wallet"]))
print("PASS: real duration/date/model formatting + silent initial baseline, dedup, role gates, disabled categories and reconnect transitions")
'''
with tempfile.TemporaryDirectory() as tmp:
 p=Path(tmp)/'review.swift';p.write_text('import Foundation\n'+helpers+'\n'+checks)
 subprocess.run(['xcrun','swift',str(p)],check=True)
