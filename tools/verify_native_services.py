"""Run the real native form codec against the website contracts, without network."""
from pathlib import Path
import re, subprocess, tempfile
root=Path(__file__).resolve().parents[1]
s=(root/'AlTartoryEV/MainView.swift').read_text()
types=s[s.index('private struct NativeField:'):s.index('private let serviceGroupOrder')]
visibility=s[s.index('// These customer endpoints'):s.index('private func serviceIcon')]
form=s[s.index('private final class NativeForm:'):s.index('@MainActor\nprivate struct NativeServicesHome:')]
form=form.replace(': ObservableObject','').replace('@Published ','')
form=re.sub(r'    func binding\([^\n]*\n','',form)
form=re.sub(r'    func boolean\([^\n]*\n','',form)
digits=s[s.index('private func nativeDigits('):s.index('@MainActor\nprivate final class NativeForm:')]
helper=s[s.index('private func textValue('):s.index('private func statusLabel(')]
catalog=s[s.index('private let nativeServiceCatalog:'):s.index('// Account-scoped local event inbox.')]
checks='''
assert(nativeServiceCatalog.count == 187, "A malformed contract must never silently hide services")
assert(Set(nativeServiceCatalog.map(\\.id)).count == nativeServiceCatalog.count)
assert(nativeServiceCatalog.first { $0.id == "staff19.staff_wallet_topup" }!.roles == ["attendant"])
assert(nativeServiceCatalog.first { $0.id == "loyalty25.adjust_points" }!.roles == ["owner"])
assert(!nativeServiceCatalog.contains { $0.path.contains("push-subscriptions") })
let hiddenCustomerIDs: Set<String> = ["accounting_api.portal","accounting_api.customer_invoice","enterprise_api.customer_invoice_print","qr_api.stop","qr_api.status","queue22.public","enterprise_api.booking_capacity","loyalty25.points","loyalty25.request_reward"]
assert(hiddenCustomerIDs == customerHiddenServiceIDs)
assert(nativeServiceCatalog.filter { nativeServiceVisible($0,role:"customer") }.allSatisfy { !hiddenCustomerIDs.contains($0.id) })
assert(nativeServiceVisible(nativeServiceCatalog.first { $0.id == "accounting_api.customer_ledger" }!,role:"customer"))
assert(nativeServiceVisible(nativeServiceCatalog.first { $0.id == "enterprise_api.my_bookings" }!,role:"customer"))
assert(nativeServiceVisible(nativeServiceCatalog.first { $0.id == "api.chargers" }!,role:"owner"))
let form = NativeForm()
let op=nativeServiceCatalog.first { $0.id == "accounting_api.topup" }!
form.initialize(op.fields,body:true)
let uuid=form.values["request_id"]!
form.values["amount_jod"]="4.002"; form.values["reference"]="تسوية تجريبية"; form.values["collector_operator_id"]="3"
let topup=try form.payload(op.fields)
assert(topup["amount_jod"] as? String == "4.002")
assert(topup["collector_operator_id"] as? Int == 3)
assert(topup["request_id"] as? String == uuid)
assert(form.values["request_id"] == uuid, "Encoding a retry must preserve the operation UUID")
let changePassword=nativeServiceCatalog.first { $0.id == "accounting_api.customer_password" }!
let passwordForm=NativeForm();passwordForm.initialize(changePassword.fields)
passwordForm.values["current_password"]="  OldPass123! ";passwordForm.values["new_password"]=" NewPass123! ";passwordForm.values["confirmation"]=" NewPass123! "
let passwordPayload=try passwordForm.payload(changePassword.fields)
assert(passwordPayload["new_password"] as? String == " NewPass123! ", "Never trim or alter a password")
let report=nativeServiceCatalog.first { $0.id == "operations_api.report" }!
form.initialize(report.parameters)
let query=try form.payload(report.parameters)
assert(query["limit"] as? Int == 50)
assert(query["offset"] as? Int == 0)
let rating=nativeServiceCatalog.first { $0.id == "load_api96.rating" }!
form.initialize(rating.fields);form.values["rated_kw"]="١٨٠"
assert(try form.payload(rating.fields)["rated_kw"] as? Double == 180)
form.values["rated_kw"]="NaN"
do { _=try form.payload(rating.fields);fatalError("Nonfinite values must fail") } catch {}
let device=nativeServiceCatalog.first { $0.id == "load_api96.device" }!
form.initialize(device.fields,seed:["physically_verified":true,"exclusive_control":true,"rated_kw":150],body:true)
assert(form.values["physically_verified"] == "false")
assert(form.values["exclusive_control"] == "false")
let tariff=nativeServiceCatalog.first { $0.id == "admin_api.add_tariff" }!
form.initialize(tariff.fields);form.values["name"]="تعرفة اختبار";form.counts["periods"]=1
form.values["periods.0.start_minute"]="0";form.values["periods.0.end_minute"]="1440";form.values["periods.0.price_jod"]="0.190"
let encoded=try form.payload(tariff.fields)
let periods=encoded["periods"] as! [[String:Any]]
assert(periods[0]["price_jod"] as? String == "0.190")
assert(periods[0]["end_minute"] as? Int == 1440)
let enabled=nativeServiceCatalog.first { $0.id == "staff19.enabled" }!
form.initialize(enabled.fields,seed:["enabled":true,"version":7])
assert(try form.payload(enabled.fields)["expected_version"] as? Int == 7)
print("PASS: 187 native contracts; exact money, nested tariffs, Arabic digits, validation, confirmation reset, role gates, optimistic versions and idempotency IDs")
'''
contextStart=s.index('private func nativeRecordContext(')
contextCode=s[contextStart:s.index('\n}\n',contextStart)+3]
invoiceStart=s.index('private func fleetInvoiceReady120(')
invoiceCode=s[invoiceStart:s.index('\n}\n',invoiceStart)+3]
checks+='''
assert(fleetInvoiceReady120(["start_method":"card"]))
assert(fleetInvoiceReady120(["start_method":"qr","invoice_status":"approved"]))
assert(!fleetInvoiceReady120(["start_method":"qr","invoice_status":"pending"]))
assert(!fleetInvoiceReady120(["start_method":"qr","invoice_status":"rejected"]))
assert(!fleetInvoiceReady120(["start_method":"qr"]))
assert(!fleetInvoiceReady120([:]))
assert(!fleetInvoiceReady120(["start_method":NSNull()]))
print("PASS: fleet invoice readiness preserves QR approval and does not infer a missing start method")
'''
checks+='''
let registry=nativeServiceCatalog.first{$0.path=="/api/vehicle-registry"}!
let registryContext=nativeRecordContext(["record_id":"V:7","vehicle_id":7,"fleet_id":3,"wallet_id":9,"customer_id":53],service:registry,inherited:[:])
assert(registryContext["vehicle_id"] as? Int == 7)
assert(registryContext["company_id"] as? Int == 3)
let wallets=nativeServiceCatalog.first{$0.path=="/api/wallets"}!
assert(nativeRecordContext(["id":8],service:wallets,inherited:[:])["wallet_id"] as? Int == 8)
assert(nativeRecordContext(["id":"ledger-row","wallet_id":8],service:wallets,inherited:[:])["wallet_id"] as? Int == 8)
print("PASS: linked records preserve explicit vehicle/wallet IDs and fleet ownership context")
'''
checks=checks.replace('assert(try form.payload(rating.fields)["rated_kw"] as? Double == 180)','let ratedPayload=try form.payload(rating.fields); assert(ratedPayload["rated_kw"] as? Double == 180)')
checks=checks.replace('assert(try form.payload(enabled.fields)["expected_version"] as? Int == 7)','let enabledPayload=try form.payload(enabled.fields); assert(enabledPayload["expected_version"] as? Int == 7)')
with tempfile.TemporaryDirectory() as tmp:
 p=Path(tmp)/'native-services.swift'
 extracted=helper+types+visibility+digits+form+catalog+contextCode+invoiceCode
 p.write_text('import Foundation\nenum StationAPIError: Error { case message(String) }\n'+extracted.replace('private ','')+checks)
 subprocess.run(['xcrun','swift',str(p)],check=True)


