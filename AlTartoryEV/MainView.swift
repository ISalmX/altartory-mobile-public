import SwiftUI
import Foundation
import Combine
import UIKit
import CoreFoundation
import UserNotifications
import LocalAuthentication
import ActivityKit
import PhotosUI
import CoreLocation
import MapKit
import CoreImage.CIFilterBuiltins
import Security
import WebKit

private enum StationAPIError: LocalizedError {
    case message(String)
    case http(Int, String)
    var errorDescription: String? {
        if case .message(let text) = self { return text }
        if case .http(_, let text) = self { return text }
        return "تعذّر الاتصال بالخادم"
    }
}

// Normal view/task cancellation is not a failed read. Writes still report an
// uncertain outcome because the server may already have accepted the command.
private func stationCancelled(_ error: Error) -> Bool {
    if error is CancellationError { return true }
    let e=error as NSError
    return e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled
}
private func stationReadFailure(_ error: Error) -> String? {
    if stationCancelled(error) { return nil }
    let e=error as NSError
    if e.domain == NSURLErrorDomain {
        if e.code == NSURLErrorNotConnectedToInternet { return "الاتصال بالإنترنت مقطوع. البيانات السابقة ما زالت ظاهرة؛ حاول التحديث بعد عودة الاتصال." }
        if e.code == NSURLErrorTimedOut { return "تأخر رد الخادم. احتفظنا بالبيانات السابقة؛ جرّب التحديث مرة ثانية." }
        return "تعذّر الاتصال بالخادم. البيانات السابقة ما زالت ظاهرة؛ حاول مجددًا."
    }
    return error.localizedDescription
}
private func stationWriteFailure(_ error: Error) -> String {
    if stationCancelled(error) || (error as NSError).domain == NSURLErrorDomain {
        return "لم يصل تأكيد نهائي من الخادم. قد يكون الطلب وصل؛ حدّث حالته قبل إرسال عملية جديدة."
    }
    return error.localizedDescription
}
@MainActor
private final class StationRefreshCoordinator {
    private var running: (id: UUID, task: Task<Void, Never>)?
    func run(_ operation: @escaping @MainActor () async -> Void) async {
        if let current=running { await current.task.value; return }
        let id=UUID()
        let task=Task { await operation() }
        running=(id,task)
        await task.value
        if running?.id == id { running=nil }
    }
    func cancel() { running?.task.cancel(); running=nil }
}

// Bounded, local diagnostics. Never records bodies, query values, cookies,
// response text, names, phones, coordinates or account identifiers.
private enum StationDiagnostics114 {
    // Serialize diagnostics away from the UI. Only redacted rows enter this queue.
    private static let io119=DispatchQueue(label:"com.altartoryev.diagnostics",qos:.utility)
    private static var cachedRows119:[[String:Any]]?
    private static var flushWork119:DispatchWorkItem?
    private static let formatter119=ISO8601DateFormatter()
    private static let allowed:Set<String> = Set(["detail", "estimate", "photo", "review", "accept", "pause", "resume", "access-attempts", "accounts", "activate", "active", "adjust", "announcements", "api", "archive", "audit", "auth", "availability", "billing-review", "bind", "booking-capacity", "bookings", "call", "cancel", "card-counters", "cards", "cashback", "change-password", "chargers", "claim", "close", "complete-password-reset", "config", "configuration", "connector-details", "connectors", "consume", "control", "counter-history", "coupons", "customer", "customer-feedback", "customer-registration-requests", "customers", "dashboard", "deduct", "devices", "driver", "enabled", "equipment", "evening-drink", "export", "faults", "feedback", "finance", "fleet", "fleet-invoice-requests", "fleet-vehicle-options", "fleets", "guest", "handovers", "invoice-requests", "invoices", "ledger", "live", "load-control", "load-monitor", "logout", "mac", "mac-vehicles", "maintenance", "me", "members", "meter-interval", "mobile", "notifications", "offers", "operators", "orders", "overview", "owner", "password-reset-status", "pause", "points", "portal", "print", "products", "profile-change-requests", "promotions", "public", "qr-connectors", "qr-requests", "qr-scan", "queue", "queue-ticket", "rating", "read", "register", "report", "requests", "resend", "reset", "reset-daily", "reset-password", "restore", "resume", "reverse", "review", "rewards", "role", "sessions", "set", "settings", "shifts", "sign-in", "staff", "start", "statements", "station", "status", "stop", "svg", "tariffs", "test", "topup", "transfer", "trend", "unlock", "update", "vehicle-change-requests", "vehicle-connectors", "vehicle-registry", "vehicles", "wallet-cashback", "wallet-topups", "wallets", "welcome-bonus"])
    private static var file:URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("AlTartory-diagnostics114.json")
    }
    static func route(_ url:URL?) -> String {
        guard let url else { return "/unknown" }
        return "/" + url.path.split(separator:"/").map { allowed.contains(String($0)) ? String($0) : ":value" }.joined(separator:"/")
    }
    static func record(_ request:URLRequest,status:Int?,milliseconds:Int,outcome:String) {
        let method=request.httpMethod ?? "GET",path=route(request.url),at=Date()
        io119.async {
            load119()
            let row:[String:Any] = ["time":formatter119.string(from:at),"method":method,"route":path,"http":status ?? 0,"duration_ms":milliseconds,"outcome":outcome]
            cachedRows119?.append(row)
            cachedRows119=Array((cachedRows119 ?? []).suffix(200))
            guard flushWork119 == nil else {return}
            let work=DispatchWorkItem{flushWork119=nil;persist119()}
            flushWork119=work
            io119.asyncAfter(deadline:.now()+1,execute:work)
        }
    }
    private static func load119(){
        if cachedRows119 != nil{return}
        let rows=(try? Data(contentsOf:file)).flatMap {try? JSONSerialization.jsonObject(with:$0) as? [[String:Any]]} ?? []
        cachedRows119=Array(rows.suffix(200))
    }
    private static func persist119(){
        guard let rows=cachedRows119 else{return}
        try? FileManager.default.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        if let data=try? JSONSerialization.data(withJSONObject:rows,options:[.sortedKeys]) {try? data.write(to:file,options:.atomic)}
    }
    static func flush119(){io119.async {flushWork119?.cancel();flushWork119=nil;persist119()}}
    static func snapshot() -> String {
        io119.sync {
        load119()
        let rows=cachedRows119 ?? []
        let bundle=Bundle.main
        let report:[String:Any] = ["format":"AlTartory diagnostics 114","app_version":bundle.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "unknown","build":bundle.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "unknown","exported_at":ISO8601DateFormatter().string(from:Date()),"privacy":"No request/response content, credentials, query values or customer identifiers","requests":rows]
        guard let data=try? JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]),let text=String(data:data,encoding:.utf8) else {return "{}"};return text
        }
    }
    static func clear(){io119.sync{flushWork119?.cancel();flushWork119=nil;cachedRows119=[];try? FileManager.default.removeItem(at:file)}}
}

@MainActor
private final class StationAppModel: ObservableObject {
    private let base = URL(string: "https://manage.altartoryev.com")!
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = .shared
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 35
        return URLSession(configuration: config)
    }()

    @Published var notices: [StationNotice] = []
    @Published var showNoticeInbox = false
    @Published var noticePermission = "لم يُطلب الإذن بعد"
    @Published var queueSummary: [String:Any] = [:]
    @Published var fleetAccount: [String:Any] = [:]
    @Published var serverNotices: [String:Any] = [:]
    @Published var categoryMonitor126: [String:Any] = [:]
    @Published var fleetRequests: [[String:Any]] = []
    private var noticeAccount = ""
    var hasFleet: Bool { fleetAccount["fleet"] is [String:Any] }
    var isFleetManager: Bool { (fleetAccount["fleet"] as? [String:Any])?["member_role"] as? String == "manager" }
    func serviceVisible(_ service: NativeService) -> Bool {
        guard nativeServiceVisible(service,role:person == nil ? "guest" : role) else { return false }
        if isCustomer && service.group == "الشركات والأساطيل" {
            guard hasFleet else { return false }
            if ["enterprise_api.customer_fleet_sessions","enterprise_api.customer_fleet_report","enterprise_api.customer_fleet_invoice_print"].contains(service.id) && !isFleetManager { return false }
        }
        return true
    }
    @Published var privacyLocked = false
    @Published var unlocking = false
    @Published var unlockIssue: String?
    @Published var restoringSession = true
    @Published var person: [String: Any]?
    @Published var busy = false
    @Published var passwordResetRequired = false
    @Published var message: String?
    @Published var portal: [String: Any] = [:]
    @Published var points: [String: Any] = [:]
    @Published var customerQueue: [String: Any] = [:]
    @Published var staff: [String: Any] = [:]
    @Published var staffWallets: [String: Any] = [:]
    @Published var staffQueue: [String: Any] = [:]
    @Published var staffOrders: [String: Any] = [:]
    @Published var shifts: [String: Any] = [:]
    @Published var overview: [String: Any] = [:]
    @Published var equipment: [[String: Any]] = []
    @Published var connectors: [[String: Any]] = []
    @Published var sessions: [[String: Any]] = []
    @Published var loadMonitor: [String: Any] = [:]
    @Published var loadControl: [String: Any] = [:]
    @Published var pointCustomers: [[String: Any]] = []
    @Published var pointCustomerDetail: [String: Any] = [:]
    @Published var pendingOutlet: [String: Any]?
    @Published var customerSearch = ""
    @Published var controlState: [String: Any] = [:]
    @Published var lastRefreshed: Date?
    @Published var isRefreshing = false
    @Published var refreshIssue: String?
    @Published var serviceRequests113:[[String:Any]]=[]
    @Published var qrRequests113:[[String:Any]]=[]
    @Published var announcements113:[[String:Any]]=[]
    private let refreshCoordinator = StationRefreshCoordinator()
    private var refreshCycle: UUID?
    var designPreview = false

    var machines: [[String: Any]] {
        equipment.filter { !isTestMachine($0) }.sorted { machineRank(textValue($0["id"])) < machineRank(textValue($1["id"])) }
    }
    func connected(_ id: String) -> Bool {
        if let row = list(controlState["connections"]).first(where: { textValue($0["id"]) == id }) { return row["connected"] as? Bool == true }
        return machines.first(where: { textValue($0["id"]) == id })?["recent_contact"] as? Bool == true
    }
    func chargerName(_ id: String) -> String {
        if let row = equipment.first(where: { textValue($0["id"]) == id }), let name = row["display_name"] as? String, !name.isEmpty { return name }
        return machineNames[id] ?? id
    }
    func enrichedSession(_ row: [String: Any]) -> [String: Any] {
        var result = row
        let id = textValue(row["charger_id"])
        result["charger_name"] = chargerName(id)
        if var policy=list(categoryMonitor126["items"]).first(where:{textValue($0["id"])==textValue(row["id"])}) {
            policy["_monitor_at"]=categoryMonitor126["at"];result["policy126"]=policy
        }
        return result
    }
    func refreshControl() async {
        if designPreview { return }
        do { controlState = try await api("/api/control") as? [String: Any] ?? [:] }
        catch { if let text=stationReadFailure(error) { message=text } }
    }
    func readAllConfigurations() async {
        guard !busy else { return }; busy=true
        defer { busy=false }
        var sent=0; var failed=0
        for charger in machines {
            let id=textValue(charger["id"])
            guard connected(id) else { continue }
            do { _ = try await api("/api/control/\(id)/configuration",method:"POST",body:["command_id":UUID().uuidString.lowercased(),"keys":NSNull()]); sent += 1 }
            catch { failed += 1 }
        }
        await refreshControl()
        message="أُرسل طلب القراءة إلى \(sent) ماكينات؛ طلبات تعذر إرسالها: \(failed). افتح الماكينة وتابع آخر رد بعد التحديث."
    }
    func readConfiguration(_ id: String) async {
        do {
            _ = try await api("/api/control/\(id)/configuration", method: "POST", body: ["command_id": UUID().uuidString.lowercased(), "keys": NSNull()])
            message = "أُرسل طلب قراءة الإعدادات. اضغط تحديث لمتابعة رد الماكينة."
            await refreshControl()
        } catch { message = stationWriteFailure(error) }
    }
    func saveConfiguration(_ id: String, key: String, value: String) async {
        do {
            _ = try await api("/api/control/\(id)/configuration/set", method: "POST", body: ["command_id": UUID().uuidString.lowercased(), "key": key, "value": value, "confirmed": true])
            message = "أُرسل التعديل. أعد قراءة الإعدادات بعد قبول الماكينة للتحقق من القيمة."
            await refreshControl()
        } catch { message = stationWriteFailure(error) }
    }


    var role: String { person?["role"] as? String ?? "customer" }
    var displayName: String { person?["full_name"] as? String ?? person?["username"] as? String ?? "حسابك" }
    var isCustomer: Bool { role == "customer" || role == "customer_vip" }
    var isOwner: Bool { role == "owner" }

    private func diagnosticData114(for request:URLRequest) async throws -> (Data,URLResponse) {
        let start=Date()
        do {
            let result=try await session.data(for:request)
            let http=(result.1 as? HTTPURLResponse)?.statusCode
            StationDiagnostics114.record(request,status:http,milliseconds:Int(Date().timeIntervalSince(start)*1000),outcome:(http ?? 0)>=400 ? "http_error":"ok")
            return result
        } catch {
            let code=(error as NSError).code
            StationDiagnostics114.record(request,status:nil,milliseconds:Int(Date().timeIntervalSince(start)*1000),outcome:stationCancelled(error) ? "cancelled":"network_error_\(code)")
            throw error
        }
    }

    func api(_ path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> Any {
        if designPreview { throw StationAPIError.message("معاينة تصميم فقط؛ الأوامر والاتصال بالخادم معطلان.") }
        guard path.hasPrefix("/"), !path.hasPrefix("//"), let url = URL(string: path, relativeTo: base)?.absoluteURL, url.scheme == "https", url.host == base.host else {
            throw StationAPIError.message("عنوان الطلب غير صالح")
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("dashboard", forHTTPHeaderField: "X-EV-Request")
        request.setValue(stationDeviceID147, forHTTPHeaderField: "X-EV-Device")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.fragmentsAllowed])
        }
        if method == "GET" { try Task.checkCancellation() }
        let (data, response) = try await diagnosticData114(for: request)
        if method == "GET" { try Task.checkCancellation() }
        guard let http = response as? HTTPURLResponse,
              let finalURL = response.url,
              finalURL.scheme == "https", finalURL.host == base.host else {
            throw StationAPIError.message("الخادم أعاد عنوانًا غير موثوق")
        }
        guard (200..<300).contains(http.statusCode) else {
            let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            let validation = (payload?["detail"] as? [[String:Any]])?.compactMap { $0["msg"] as? String }.joined(separator: "\n")
            let detail = payload?["detail"] as? String ?? payload?["message"] as? String ?? validation
            let unavailable = http.statusCode == 404 && path.hasPrefix("/customer/mobile/") || http.statusCode == 404 && path.hasPrefix("/staff/mobile/") || http.statusCode == 404 && path.hasPrefix("/owner/mobile/")
            let parityUnavailable116 = http.statusCode == 404 && (path.hasPrefix("/staff/service-center116") || path.hasPrefix("/staff/coupon-history116") || path.hasPrefix("/api/vehicle-registry/vehicles/"))
            let message = parityUnavailable116 ? "هذه الخدمة تحتاج تحديث الموقع 116. شارك سجل التشخيص إذا استمرت المشكلة بعد التركيب." : unavailable ? "هذه الخدمة تحتاج تحديث السيرفر 113. أرسل سجل التشخيص للمسؤول لتأكيد تركيب التحديث." : detail == "Not Found" ? "الخدمة أو السجل غير موجود (404). تستطيع مشاركة سجل التشخيص من زر الأدوات أعلى التطبيق." : detail ?? "تعذّر تنفيذ الطلب (\(http.statusCode))؛ راجع البيانات والصلاحيات"
            throw StationAPIError.http(http.statusCode, message)
        }
        if data.isEmpty { return [String: Any]() }
        return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    func resume() async {
        defer { restoringSession = false }
        guard person == nil else { return }
        do {
            person = try await api("/staff/me") as? [String: Any]
            privacyLocked = biometricEnabled
            if privacyLocked { await unlockAccount() }
            await refresh()
        } catch {
            // An unauthenticated start is expected; show the native sign-in screen.
        }
    }

    func signIn(identifier: String, password: String, remember: Bool) async {
        busy = true; message = nil
        defer { busy = false }
        do {
            let result = try await api("/auth/sign-in", method: "POST", body: [
                "identifier": identifier, "password": password, "remember": remember
            ]) as? [String: Any] ?? [:]
            if result["password_reset_required"] as? Bool == true {
                passwordResetRequired = true
                return
            }
            person = try await api("/staff/me") as? [String: Any]
            await refreshAfterWrite()
        } catch {
            message = stationWriteFailure(error)
        }
    }

    func signOut() async {
        refreshCoordinator.cancel()
        refreshCycle=nil; isRefreshing=false
        busy = true
        defer { busy = false }
        do { _ = try await api("/auth/logout", method: "POST", body: [:]) } catch {}
        // Local sign-out must also work when the server cannot be reached.
        if let storage=session.configuration.httpCookieStorage {
            for cookie in storage.cookies(for:base) ?? [] {storage.deleteCookie(cookie)}
        }
        await endLiveActivities113()
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        notices=[]; noticeAccount=""; showNoticeInbox=false
        queueSummary=[:]; fleetAccount=[:]; serverNotices=[:]; fleetRequests=[];categoryMonitor126=[:]
        privacyLocked=false; unlockIssue=nil
        person = nil
        portal = [:]; points = [:]; staff = [:]; sessions = [];serviceRequests113=[];qrRequests113=[];announcements113=[]
        staffWallets=[:]; staffQueue=[:]; staffOrders=[:]; shifts=[:]
        customerQueue=[:]; equipment=[]; connectors=[]; controlState=[:]
        pointCustomers=[]; pointCustomerDetail=[:]; pendingOutlet=nil
        lastRefreshed=nil; refreshIssue=nil; message=nil
        loadControl = [:]; loadMonitor = [:]; overview = [:]
    }

    func refresh() async {
        guard person != nil, !privacyLocked, !designPreview else { return }
        await refreshCoordinator.run { [weak self] in await self?.performRefresh() }
    }

    func refreshAfterWrite() async {
        // A completed write must not join an older pre-write snapshot.
        refreshCoordinator.cancel()
        await refresh()
    }

    private func performRefresh() async {
        guard person != nil else { return }
        let cycle=UUID(); refreshCycle=cycle; isRefreshing=true
        defer { if refreshCycle == cycle { isRefreshing=false } }
        var warnings: [String] = []
        // Optional sections keep their last good value on temporary failure.
        func optional(_ path: String, current: [String:Any]) async throws -> [String:Any] {
            do { return try await api(path) as? [String:Any] ?? current }
            catch {
                if stationCancelled(error) { throw error }
                warnings.append(path); return current
            }
        }
        func optionalList113(_ path:String,current:[[String:Any]]) async throws -> [[String:Any]] {
            do{return list(try await api(path))}catch{if stationCancelled(error){throw error};warnings.append(path);return current}
        }
        do {
            var next: [String:Any] = [:]
            if isCustomer {
                next["portal"] = try await api("/customer/portal")
                next["serviceRequests113"]=try await optionalList113("/customer/mobile/requests",current:serviceRequests113)
                next["qrRequests113"]=try await optionalList113("/customer/qr-requests",current:qrRequests113)
                next["announcements113"]=try await optionalList113("/customer/announcements",current:announcements113)
                next["points"] = try await optional("/customer/points",current:points)
                do { next["customerQueue"] = try await api("/customer/mobile/queue") }
                catch { if stationCancelled(error) { throw error };next["customerQueue"] = try await optional("/customer/queue",current:customerQueue) }
                next["queueSummary"] = try await optional("/public/queue",current:queueSummary)
                next["fleetAccount"] = try await optional("/customer/fleet",current:fleetAccount)
                if (next["fleetAccount"] as? [String:Any])?["fleet"] is [String:Any] {
                    do { next["fleetRequests"] = try await api("/customer/fleet-invoice-requests") }
                    catch { if stationCancelled(error) { throw error }; warnings.append("fleet-requests") }
                }
            } else {
                let dashboard=try await api("/staff/dashboard") as? [String:Any] ?? [:]
                next["staff"]=dashboard
                next["shifts"]=try await optional("/staff/shifts",current:shifts)
                if ["owner","manager","attendant"].contains(role) {
                    next["categoryMonitor126"]=try await optional("/staff/policy126/monitor",current:categoryMonitor126)
                    next["staffQueue"]=try await optional("/staff/queue22",current:staffQueue)
                    next["serviceRequests113"]=try await optionalList113("/staff/mobile/requests",current:serviceRequests113)
                }
                if isOwner {
                    next["serverNotices"]=try await optional("/staff/notifications",current:serverNotices)
                    next["overview"]=try await api("/api/overview")
                    next["equipment"]=try await api("/api/equipment")
                    next["connectors"]=try await api("/api/connector-details")
                    let baseSessions=try await api("/api/sessions?limit=80") as? [[String:Any]] ?? []
                    let live=try await api("/api/live") as? [[String:Any]] ?? []
                    let orders=try await api("/staff/orders") as? [String:Any] ?? [:]
                    next["staffOrders"]=orders
                    next["controlState"]=try await api("/api/control")
                    next["sessions"]=mergeSessions(baseSessions,updates:list(orders["items"])+live)
                    next["loadMonitor"]=try await api("/api/load-monitor")
                    next["loadControl"]=try await api("/api/load-control")
                } else {
                    next["sessions"]=list(dashboard["active"])
                    if role == "accountant" { next["staffOrders"]=try await api("/staff/orders?status=completed") }
                }
            }
            // Publish one coherent refresh only after all required reads succeed.
            // Sign-out cancels the coordinator, preventing a late response from
            // repopulating a logged-out account.
            try Task.checkCancellation()
            guard person != nil else { return }
            if let value=next["portal"] as? [String:Any] { portal=value }
            if let value=next["points"] as? [String:Any] { points=value }
            if let value=next["customerQueue"] as? [String:Any] { customerQueue=value }
            if let value=next["staff"] as? [String:Any] { staff=value }
            if let value=next["shifts"] as? [String:Any] { shifts=value }
            if let value=next["staffQueue"] as? [String:Any] { staffQueue=value }
            if let value=next["overview"] as? [String:Any] { overview=value }
            if let value=next["equipment"] as? [[String:Any]] { equipment=value }
            if let value=next["connectors"] as? [[String:Any]] { connectors=value }
            if let value=next["sessions"] as? [[String:Any]] { sessions=value }
            if let value=next["staffOrders"] as? [String:Any] { staffOrders=value }
            if let value=next["controlState"] as? [String:Any] { controlState=value }
            if let value=next["loadMonitor"] as? [String:Any] { loadMonitor=value }
            if let value=next["loadControl"] as? [String:Any] { loadControl=value }
            if let value=next["queueSummary"] as? [String:Any] { queueSummary=value }
            if let value=next["fleetAccount"] as? [String:Any] { fleetAccount=value }
            if let value=next["serverNotices"] as? [String:Any] { serverNotices=value }
            if let value=next["categoryMonitor126"] as? [String:Any] { categoryMonitor126=value }
            if let value=next["fleetRequests"] as? [[String:Any]] { fleetRequests=value }
            if let value=next["serviceRequests113"] as? [[String:Any]] {serviceRequests113=value}
            if let value=next["qrRequests113"] as? [[String:Any]] {qrRequests113=value}
            if let value=next["announcements113"] as? [[String:Any]]{announcements113=value}
            processNoticeSignals(collectNoticeSignals())
            await syncLiveActivities113()
            try Task.checkCancellation()
            guard person != nil,refreshCycle==cycle else{return}
            if warnings.isEmpty { lastRefreshed=Date(); refreshIssue=nil }
            else { refreshIssue="تم تحديث البيانات الأساسية؛ بعض الأقسام لم تتحدث وبقيت آخر بياناتها محفوظة. اسحب للتحديث مجددًا." }
        } catch {
            if let text=stationReadFailure(error) { refreshIssue=text }
        }
    }

    func loadWallets() async {
        if designPreview { return }
        do { staffWallets = try await api("/staff/wallets") as? [String: Any] ?? [:] }
        catch { if let text=stationReadFailure(error) { message=text } }
    }

    func scanCharger(_ code: String) async {
        busy = true; message = nil
        defer { busy = false }
        do {
            let scanned = try await api("/customer/qr-scan", method: "POST", body: ["code": code])
            guard let token = (scanned as? [String: Any])?["token"] as? String else {
                throw StationAPIError.message("لم يرجع الخادم رمز منفذ صالحًا")
            }
            var outlet = try await api("/customer/qr/\(token)") as? [String: Any] ?? [:]
            outlet["token"] = token
            pendingOutlet = outlet
        } catch { message = stationWriteFailure(error) }
    }

    func startScannedCharge(vehicleID: Int) async {
        guard let token = pendingOutlet?["token"] as? String else { return }
        busy = true; message = nil
        defer { busy = false }
        do {
            _ = try await api("/customer/qr/\(token)/start", method: "POST", body: [
                "request_id": UUID().uuidString.lowercased(), "vehicle_id": vehicleID, "confirmed": true
            ])
            pendingOutlet = nil
            message = "أُرسل طلب التشغيل. انتظر تأكيد الشاحن وظهور الجلسة."
            await refreshAfterWrite()
        } catch { message = stationWriteFailure(error) }
    }

    func stopSession(_ id: Int) async {
        busy = true; message = nil
        defer { busy = false }
        do {
            _ = try await api(isCustomer ? "/customer/sessions/\(id)/stop" : "/staff/orders/\(id)/stop", method: "POST", body: [isCustomer ? "command_id" : "request_id": UUID().uuidString.lowercased()])
            message = "أُرسل طلب الإيقاف. انتظر تأكيد الشاحن."
            await refreshAfterWrite()
        } catch { message = stationWriteFailure(error) }
    }

    func topup(walletID: Int, amount: String, reference: String) async {
        busy = true; message = nil
        defer { busy = false }
        do {
            _ = try await api("/staff/wallets/\(walletID)/topup", method: "POST", body: [
                "request_id": UUID().uuidString.lowercased(), "amount_jod": amount, "reference": reference
            ])
            message = "تم تسجيل شحن الرصيد."
            await loadWallets()
        } catch { message = stationWriteFailure(error) }
    }

    func closeShift(operatorID: Int, reference: String) async {
        busy = true; message = nil
        defer { busy = false }
        do {
            _ = try await api("/staff/shifts/\(operatorID)/close", method: "POST", body: [
                "request_id": UUID().uuidString.lowercased(), "reference": reference, "auto_handover": false
            ])
            message = "تم إغلاق الشفت وحفظ ملخصه."
            await refreshAfterWrite()
        } catch { message = stationWriteFailure(error) }
    }

    func refreshPointsCustomers(query: String) async {
        guard isOwner, !designPreview else { return }
        customerSearch = query
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        do { pointCustomers = (try await api("/owner/points/customers?q=\(encoded)&limit=50&offset=0") as? [String: Any])?["items"] as? [[String: Any]] ?? [] }
        catch { if let text=stationReadFailure(error) { message=text } }
    }

    func loadPointCustomer(customerID: Int) async {
        guard isOwner else { return }
        pointCustomerDetail = [:]
        do { pointCustomerDetail = try await api("/owner/points/customers/\(customerID)") as? [String: Any] ?? [:] }
        catch { if let text=stationReadFailure(error) { message=text } }
    }

    func adjustPoints(customerID: Int, direction: String, points: String, reason: String) async {
        busy = true; message = nil
        defer { busy = false }
        do {
            _ = try await api("/owner/points/customers/\(customerID)/adjust", method: "POST", body: [
                "adjustment_id": UUID().uuidString.lowercased(), "direction": direction,
                "points": points, "reason": reason
            ])
            message = direction == "add" ? "تمت إضافة النقاط." : "تم خصم النقاط."
            await refreshPointsCustomers(query: customerSearch)
        } catch { message = stationWriteFailure(error) }
    }

    func setAutomaticLoadControl(_ enabled: Bool) async {
        guard var config = loadControl["config"] as? [String: Any],
              let revision = loadControl["revision"] as? Int else {
            message = "تعذّر قراءة إعداد التحكم الحالية."
            return
        }
        config["revision"] = revision
        config["enabled"] = enabled
        busy = true; message = nil
        defer { busy = false }
        do {
            _ = try await api("/api/load-control/config", method: "PUT", body: config)
            message = enabled ? "تم تفعيل التحكم التلقائي." : "تم إيقاف التحكم التلقائي وطلب استعادة القيم."
            loadControl = try await api("/api/load-control") as? [String: Any] ?? [:]
        } catch { message = stationWriteFailure(error) }
    }

    func restoreLoadControl() async {
        busy = true; message = nil
        defer { busy = false }
        do {
            _ = try await api("/api/load-control/restore", method: "POST", body: [:])
            message = "أُرسل طلب استعادة الحدود الطبيعية. تابع حالة الأوامر حتى تأكيد الشواحن."
            loadControl = try await api("/api/load-control") as? [String: Any] ?? [:]
        } catch { message = stationWriteFailure(error) }
    }

    func callNextQueue(_ type: String) async {
        busy = true; message = nil
        defer { busy = false }
        do {
            _ = try await api("/staff/queue22/call", method: "POST", body: [
                "connector_type": type, "request_id": UUID().uuidString.lowercased()
            ])
            message = "تم استدعاء الدور التالي."
            staffQueue = try await api("/staff/queue22") as? [String: Any] ?? [:]
        } catch { message = stationWriteFailure(error) }
    }
}

private enum StationStyle {
    static let ink = Color(red:0.08,green:0.08,blue:0.09)
    static let brand = Color(red:0.68,green:0.24,blue:0.00)
    static let gold = Color(red:1.00,green:0.88,blue:0.00)
    static let green = Color(red:0.03,green:0.47,blue:0.34)
    static let orange = Color(red:0.81,green:0.35,blue:0.04)
    static let blue = brand
    static let bg = Color(red:0.98,green:0.96,blue:0.93)
    static func accent(_ role: String) -> Color { brand }
}

private let machineNames = ["BYDC202408201112":"أسود داخلي", "BYDC202411281506":"أبيض داخلي", "BYDC202408201113":"أسود 1 و2", "BYDC202408201121":"أسود 3 و4", "BYDC202408201119":"أسود 5 و6", "BYDC202411281495":"أبيض 9 و10", "BYDC202312050299":"أبيض 11 و12", "BYDC202411281500":"أبيض 13 و14"]
private let machineOrder = ["BYDC202408201112", "BYDC202411281506", "BYDC202408201113", "BYDC202408201121", "BYDC202408201119", "BYDC202411281495", "BYDC202312050299", "BYDC202411281500"]
private func machineRank(_ id: String) -> Int { machineOrder.firstIndex(of: id) ?? 999 }
private func isTestMachine(_ row: [String: Any]) -> Bool {
    let id = textValue(row["id"] ?? row["charger_id"])
    return row["is_test"] as? Bool == true || id == "ALTARTORY_TEST_001" || id.hasPrefix("BILL_TEST_")
}
private func textValue(_ value: Any?, fallback: String = "—") -> String {
    guard let value, !(value is NSNull) else { return fallback }
    if let string = value as? String { return string.isEmpty ? fallback : string }
    if let number = value as? NSNumber { return number.stringValue }
    return fallback // Objects must be presented as structured fields, never raw dictionaries.
}
private func numeric(_ value: Any?) -> Double? {
    guard let value, !(value is NSNull) else { return nil }
    let n = (value as? NSNumber)?.doubleValue ?? Double(value as? String ?? "")
    guard let n, n.isFinite else { return nil }; return n
}
private func decimal(_ value: Any?, digits: Int = 1) -> String {
    guard let n = numeric(value) else { return "—" }
    return String(format: "%.*f", locale: Locale(identifier: "en_US_POSIX"), digits, n)
}
private func amount(_ value: Any?, unit: String = "د.أ") -> String {
    guard numeric(value) != nil else { return "غير متوفر" }
    return "\(decimal(value, digits: 3)) \(unit)"
}
private func list(_ object: Any?) -> [[String: Any]] { object as? [[String: Any]] ?? [] }
private func validValue(_ values: Any?...) -> Any? { values.first { $0 != nil && !($0 is NSNull) } ?? nil }
private func mergeSessions(_ base: [[String: Any]], updates: [[String: Any]]) -> [[String: Any]] {
    var rows = base
    for update in updates {
        let id = textValue(update["id"])
        if let index = rows.firstIndex(where: { textValue($0["id"]) == id }) {
            for (key, value) in update where !(value is NSNull) { rows[index][key] = value }
        } else { rows.append(update) }
    }
    return rows.sorted { (numeric($0["id"]) ?? 0) > (numeric($1["id"]) ?? 0) }
}
private func stationDate(_ value: Any?) -> Date? {
    guard let raw=value as? String else { return nil }
    enum Cache119 {static let dates:NSCache<NSString,NSDate> = {let c=NSCache<NSString,NSDate>();c.countLimit=600;return c}()}
    if let cached=Cache119.dates.object(forKey:raw as NSString){return cached as Date}
    let iso=ISO8601DateFormatter(); iso.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
    let date=iso.date(from:raw) ?? ISO8601DateFormatter().date(from:raw)
    if let date{Cache119.dates.setObject(date as NSDate,forKey:raw as NSString)}
    return date
}
private func sessionMinutes(_ row: [String:Any], now: Date = Date()) -> String {
    if let minutes=numeric(row["duration_minutes"]), minutes >= 0 { return decimal(minutes,digits:0) }
    if let seconds=numeric(row["elapsed_seconds"]), seconds >= 0 { return decimal(seconds/60,digits:0) }
    guard let start=stationDate(row["started_at"]) else { return "—" }
    let end=stationDate(row["stopped_at"]) ?? (textValue(row["status"]) == "active" ? now : nil)
    guard let end, end >= start else { return "—" }
    return decimal(end.timeIntervalSince(start)/60,digits:0)
}
private func vehicleName(_ car: [String:Any]) -> String {
    let raw=textValue(car["vehicle_type"],fallback:"سيارة")
    let known=["id-4":"Volkswagen ID.4","id4":"Volkswagen ID.4","id6":"Volkswagen ID.6","id-6":"Volkswagen ID.6"]
    return known[raw.lowercased()] ?? raw
}
private func shouldRecordNotice(hasBaseline: Bool, previous: String?, value: String, kind: String, key: String, permitted: [String], enabled: Bool) -> Bool {
    guard hasBaseline, previous != value, permitted.contains(kind), enabled else { return false }
    if previous == nil && (key.hasPrefix("connection:") || key.hasPrefix("wallet:")) { return false }
    if previous == nil && key.hasPrefix("session:") && value != "active" { return false }
    if previous == nil && key.hasPrefix("fault:") && value == "normal" { return false }
    if key.hasPrefix("low-wallet:") && value != "low" {return false}
    return true
}
private func sessionNoticeText(state: String, id: String) -> (title:String, body:String) {
    switch state {
    case "active": return ("بدأ شحن مركبتك", "بدأت جلسة الشحن #\(id). يمكنك متابعة الطاقة والتكلفة من التطبيق.")
    case "completed": return ("انتهى شحن مركبتك", "انتهت جلسة الشحن #\(id). يمكنك مراجعة الفاتورة والتوجه لمركبتك.")
    case "needs_review": return ("انتهى الشحن · الفاتورة قيد المراجعة", "انتهت جلسة الشحن #\(id)، ومبلغ الفاتورة يحتاج مراجعة من الموظف.")
    default: return ("تحديث جلسة الشحن", "تغيرت حالة جلسة الشحن #\(id).")
    }
}
private func queueNoticeText(state: String, number: Any?, ahead: Any?) -> (title:String, body:String) {
    let ticket=textValue(number)
    if state == "called" || state == "admitted" { return ("حان دورك للشحن", "تم استدعاء دورك رقم \(ticket). تفضل إلى موظف الساحة لتوجيهك إلى المنفذ.") }
    if state == "paused" { return ("دورك متوقف مؤقتًا", "دورك رقم \(ticket) متوقف مؤقتًا. راجع موظف الساحة.") }
    guard let n=numeric(ahead), n >= 0 else { return ("تحديث دورك", "رقم دورك \(ticket). عدد السيارات أمامك غير متوفر حاليًا.") }
    let count=Int(n)
    if count == 0 { return ("اقترب دورك للشحن", "لا توجد سيارات أمام دورك رقم \(ticket). انتظر إشعار الاستدعاء من موظف الساحة.") }
    let remaining=count == 1 ? "سيارة واحدة" : count == 2 ? "سيارتان" : count <= 10 ? "\(count) سيارات" : "\(count) سيارة"
    return ("تحديث دورك", "باقي أمامك \(remaining) · رقم دورك \(ticket).")
}
private func statusLabel(_ value: Any?) -> String {
    let raw = textValue(value)
    return ["active":"يشحن الآن", "completed":"مكتملة", "needs_review":"للمراجعة", "Available":"متاح", "Preparing":"بانتظار البدء", "Charging":"يشحن", "SuspendedEV":"السيارة أوقفت مؤقتًا", "SuspendedEVSE":"الشاحن متوقف مؤقتًا", "Finishing":"إنهاء الشحن", "Unavailable":"خارج الخدمة", "Faulted":"عطل", "Reserved":"محجوز", "accepted":"مقبول", "Accepted":"مقبول", "pending":"بانتظار الإرسال", "sending":"جارٍ الإرسال", "rejected":"مرفوض", "failed":"فشل", "expired":"انتهت المهلة", "unknown":"غير مؤكّد", "customer":"زبون", "customer_vip":"زبون VIP", "owner":"مالك المحطة", "manager":"مدير", "attendant":"موظف ساحة", "accountant":"محاسب", "off":"متوقف", "normal":"طبيعي", "danger":"خطر", "warning":"تنبيه", "restoring":"استعادة القدرة", "waiting":"بالانتظار", "called":"تم استدعاؤك", "admitted":"جاهز للشحن", "paused":"الدور متوقف مؤقتًا"][raw] ?? raw
}
private func localDate(_ value: Any?) -> String {
    guard let raw = value as? String else { return "—" }
    enum Cache119 {static let labels:NSCache<NSString,NSString> = {let c=NSCache<NSString,NSString>();c.countLimit=600;return c}()}
    if let cached=Cache119.labels.object(forKey:raw as NSString){return cached as String}
    let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let date = iso.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
    guard let date else { return "—" }
    let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "Asia/Amman")
    f.amSymbol="ص"; f.pmSymbol="م"; f.dateFormat = "dd/MM/yyyy · h:mm a"
    let label=f.string(from:date);Cache119.labels.setObject(label as NSString,forKey:raw as NSString);return label
}
private struct AccentKey: EnvironmentKey { static let defaultValue = StationStyle.brand }
private extension EnvironmentValues { var stationAccent: Color { get { self[AccentKey.self] } set { self[AccentKey.self] = newValue } } }

@MainActor
struct MainView: View {
    @StateObject private var model = StationAppModel()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(StationLang147.key) private var lang147 = "ar"
    var body: some View {
        Group {
            #if DEBUG
            if model.designPreview {
                DesignPreviewRoute(model: model)
            } else if model.restoringSession {
                SessionLoadingView()
            } else if model.person == nil {
                SignInView(model: model)
            } else if model.isCustomer { CustomerTabs(model: model) }
            else if model.isOwner { OwnerTabs(model: model) }
            else { StaffTabs(model: model) }
            #else
            if model.restoringSession {
                SessionLoadingView()
            } else if model.person == nil {
                SignInView(model: model)
            } else if model.isCustomer {
                CustomerTabs(model: model)
            } else if model.role == "owner" {
                OwnerTabs(model: model)
            } else {
                StaffTabs(model: model)
            }
            #endif
        }
        .accessibilityHidden(model.privacyLocked)
        .overlay { if model.privacyLocked && model.person != nil { StationPrivacyGate113(model:model) } }
        .onChange(of:scenePhase) { phase in
            if phase == .background {StationDiagnostics114.flush119()}
            if phase == .background && model.person != nil && model.biometricEnabled && !model.designPreview { model.privacyLocked=true }
            if phase == .active && model.privacyLocked { Task { await model.unlockAccount(); if !model.privacyLocked { await model.refresh() } } }
        }
        .environment(\.layoutDirection, StationLang.direction)
        .tint(StationStyle.accent(model.role))
        .environment(\.stationAccent, StationStyle.accent(model.role))
        .preferredColorScheme(.light)
        .environment(\.locale, StationLang.locale)
        .id(lang147)
        .sheet(isPresented:$model.showNoticeInbox) {
            NavigationStack {
                StationInbox(model:model)
                    .toolbar { ToolbarItem(placement:.cancellationAction) { Button("إغلاق") { model.showNoticeInbox=false } } }
            }.environment(\.layoutDirection, StationLang.direction).tint(StationStyle.brand)
        }
        .onReceive(NotificationCenter.default.publisher(for:Notification.Name("TartoryOpenInbox"))) { _ in
            if model.person != nil { model.showNoticeInbox=true }
        }
        .task(id: "\(scenePhase == .active)-\(model.person == nil ? "out" : model.noticeScope)") {
            guard scenePhase == .active, model.person != nil, !model.privacyLocked, !model.designPreview else { return }
            model.loadNoticeAccount()
            while !Task.isCancelled && model.person != nil {
                if !model.busy { await model.refresh() }
                do { try await Task.sleep(nanoseconds:10_000_000_000) } catch { return }
            }
        }
        .task {
            #if DEBUG
            if let route = ProcessInfo.processInfo.environment["TARTORY_DESIGN_SCREEN"], !route.isEmpty {
                model.installDesignFixture(route)
                return
            }
            #endif
            await model.resume()
        }
        .alert("الترتوري", isPresented: Binding(
            get: { model.message != nil },
            set: { if !$0 { model.message = nil } }
        )) {
            Button("حسنًا", role: .cancel) { model.message = nil }
        } message: { Text(model.message ?? "") }
    }
}

private struct SessionLoadingView: View {
    var body: some View {
        ZStack {
            StationStyle.bg.ignoresSafeArea()
            VStack(spacing: 22) {
                StationBrandMark(size: 84)
                Text("الترتوري").font(.largeTitle.bold()).foregroundStyle(StationStyle.ink)
                ProgressView("جارٍ فتح حسابك…").tint(StationStyle.brand)
            }
        }
    }
}
private struct StationBrandMark: View {
    var size:CGFloat=64
    var body:some View{
        Image("StationLogo").resizable().scaledToFit().frame(width:size,height:size).clipShape(Circle()).padding(4).background(Color.white.opacity(0.95),in:Circle()).overlay(Circle().stroke(Color.white,lineWidth:1)).accessibilityLabel("شعار الترتوري لشحن المركبات")
    }
}
private struct StationPrimaryButton: View {
    let title:String
    var loading=false
    var action:()->Void
    var body:some View{
        Button(action:action){HStack(spacing:9){if loading{ProgressView().tint(.white)};Text(title).font(.headline);if !loading{Image(systemName:"arrow.left").font(.subheadline)}}.frame(maxWidth:.infinity,minHeight:53)}.buttonStyle(GlassPrimary117()).disabled(loading)
    }
}

@MainActor
private struct SignInView: View {
    @ObservedObject var model: StationAppModel
    @State private var identifier = ""
    @State private var password = ""
    @State private var remember = true
    @State private var showRegistration = false
    @State private var registrationNotice: String?
    @State private var passwordVisible117=false
    @State private var recovery117=false
    @FocusState private var focus117:LoginField117?
    private enum LoginField117:Hashable{case identifier,password}
    private var canSubmit117:Bool{!model.busy && !identifier.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && !password.isEmpty}
    var body: some View {
        ZStack {
            GlassBackground117()
            ScrollView {
                VStack(spacing:0) {
                    GeometryReader { p in
                        Image("SportStation").resizable().scaledToFill().frame(width:p.size.width,height:170).clipped()
                            .overlay(alignment:.bottom){LinearGradient(colors:[.clear,Color.white.opacity(0.78)],startPoint:.top,endPoint:.bottom).frame(height:60)}
                    }.frame(height:170).accessibilityHidden(true)
                    VStack(spacing:12){
                        StationBrandMark(size: 72).padding(.top,-36)
                        VStack(spacing:6){Text("الترتوري").font(.system(size:23,weight:.heavy));Text("أهلًا بعودتك").font(.system(size:24,weight:.bold));Text("اشحن بثقة، وتابع كل تفاصيلك").font(.system(size:13)).foregroundStyle(StationStyle.ink.opacity(0.70))}
                        VStack(alignment:.leading,spacing:9){
                            loginIdentifier117
                            loginPassword117
                            HStack{
                                Toggle("ابقني مسجلًا",isOn:$remember).font(.system(size:12)).toggleStyle(.switch).controlSize(.mini).fixedSize()
                                Spacer(minLength:4)
                                Button("نسيت كلمة المرور؟"){recovery117=true}.font(.system(size:12,weight:.semibold)).frame(minHeight:44)
                            }
                            if let notice=registrationNotice{Label(notice,systemImage:"checkmark.circle.fill").font(.footnote).foregroundStyle(StationStyle.green)}
                            StationPrimaryButton(title:"تسجيل الدخول",loading:model.busy){submit117()}.disabled(!canSubmit117)
                            Button{showRegistration=true}label:{Label("إنشاء حساب جديد",systemImage:"person.badge.plus").frame(maxWidth:.infinity)}.buttonStyle(StationSecondary120()).disabled(model.busy)
                        }
                        Label("حسابك بأمان",systemImage:"checkmark.shield").font(.system(size:12)).foregroundStyle(StationStyle.blue)
                    }.foregroundStyle(StationStyle.ink).padding(.horizontal,22).padding(.bottom,20).frame(maxWidth:520).glass117(30).padding(.horizontal,16).padding(.top,-8)
                }.padding(.bottom,16).frame(maxWidth:560).frame(maxWidth:.infinity)
            }.scrollDismissesKeyboard(.interactively)
        }
        .overlay(alignment: .topTrailing) { StationLangButton147().labelStyle(.titleOnly).font(.system(size: 13, weight: .bold)).padding(.horizontal, 16).padding(.top, 6) }
        .sheet(isPresented:$recovery117){NavigationStack{ScreenBase("استعادة كلمة المرور"){
            NativeCard{Label("راجع إدارة المحطة",systemImage:"lock.shield").font(.headline);Text("تقدر إدارة المحطة تصدرلك كلمة مرور مؤقتة بعد التحقق من حسابك. ادخل فيها من هون، ورح يطلب منك تعيين كلمة مرور جديدة خاصة فيك.").font(.subheadline);Text("استخدم رقم الهاتف المسجّل بحسابك عند مراجعة المحطة.").font(.footnote).foregroundStyle(.secondary)}
            StationPrimaryButton(title:"العودة لتسجيل الدخول"){recovery117=false}
        }.toolbar{ToolbarItem(placement:.cancellationAction){Button("إغلاق"){recovery117=false}}}}.environment(\.layoutDirection, StationLang.direction).presentationDetents([.medium,.large])}
        .sheet(isPresented: $showRegistration) {
            NavigationStack {
                RegistrationView(model: model) { phone in
                    identifier = phone
                    registrationNotice = "تم إرسال طلبك. بعد موافقة المحطة ادخل برقم هاتفك وكلمة المرور."
                }
            }.environment(\.layoutDirection, StationLang.direction).tint(StationStyle.brand)
        }
        .sheet(isPresented: $model.passwordResetRequired) {
            NavigationStack {
                if let service = nativeServiceCatalog.first(where: { $0.id == "auth27.complete" }) { NativeServiceScreen(model: model, service: service) }
            }
        }
    }
    private var loginIdentifier117:some View{
        VStack(alignment:.leading,spacing:6){
            Text("رقم الهاتف أو اسم المستخدم").font(.system(size:12,weight:.medium))
            HStack{Image(systemName:"phone").foregroundStyle(StationStyle.blue);TextField("0791234567",text:$identifier).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled().focused($focus117,equals:.identifier).submitLabel(.next).onSubmit{focus117 = .password}}
                .padding(.horizontal,14).frame(minHeight:51).background(Color.white.opacity(0.72),in:RoundedRectangle(cornerRadius:15)).overlay(RoundedRectangle(cornerRadius:15).stroke(StationStyle.blue.opacity(0.18)))
        }
    }
    private var loginPassword117:some View{
        VStack(alignment:.leading,spacing:6){
            Text("كلمة المرور").font(.system(size:12,weight:.medium))
            HStack{
                Image(systemName:"lock").foregroundStyle(StationStyle.blue)
                Group{if passwordVisible117{TextField("أدخل كلمة المرور",text:$password)}else{SecureField("أدخل كلمة المرور",text:$password)}}.textContentType(.password).textInputAutocapitalization(.never).autocorrectionDisabled().focused($focus117,equals:.password).submitLabel(.go).onSubmit{submit117()}
                Button{passwordVisible117.toggle()}label:{Image(systemName:passwordVisible117 ? "eye.slash":"eye").frame(width:36,height:44)}.accessibilityLabel(passwordVisible117 ? "إخفاء كلمة المرور":"إظهار كلمة المرور")
            }.padding(.horizontal,14).frame(minHeight:51).background(Color.white.opacity(0.72),in:RoundedRectangle(cornerRadius:15)).overlay(RoundedRectangle(cornerRadius:15).stroke(StationStyle.blue.opacity(0.18)))
        }
    }
    private func submit117(){guard canSubmit117 else{return};focus117=nil;Task{await model.signIn(identifier:identifier.trimmingCharacters(in:.whitespacesAndNewlines),password:password,remember:remember)}}
}

private func registrationProblem(name: String, phone: String, code: String, plate: String, vehicle: String, password: String, confirmation: String) -> String? {
    let cleanPhone = nativeDigits(phone).filter { !" ()-".contains($0) }
    let phonePatterns = ["^07[0-9]{8}$", "^\\+9627[0-9]{8}$", "^009627[0-9]{8}$"]
    if name.trimmingCharacters(in: .whitespacesAndNewlines).count < 3 { return "اكتب اسمك الكامل" }
    if !phonePatterns.contains(where: { cleanPhone.range(of: $0, options: .regularExpression) != nil }) { return "أدخل رقم هاتف أردني مثل 0791234567" }
    if !code.isEmpty && (nativeDigits(code).range(of: "^[0-9]{1,3}$", options: .regularExpression) == nil) { return "ترميز اللوحة من خانة إلى ثلاث خانات بالأرقام" }
    if nativeDigits(plate).range(of: "^[0-9]{1,25}$", options: .regularExpression) == nil { return "أدخل أرقام لوحة السيارة فقط" }
    if vehicle.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 { return "أدخل نوع السيارة" }
    if password.count < 8 || password.count > 128 || !password.contains(where: { $0.isLetter }) || !password.contains(where: { $0.isNumber }) || !password.contains(where: { !$0.isLetter && !$0.isNumber && !$0.isWhitespace }) { return "كلمة المرور 8 خانات على الأقل وتحتوي حروفًا وأرقامًا ورمزًا مثل ! أو @" }
    if password != confirmation { return "كلمتا المرور غير متطابقتين" }
    return nil
}
@MainActor
private struct RegistrationView: View {
    @ObservedObject var model: StationAppModel
    var onRegistered: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var phone = ""
    @State private var code = ""
    @State private var plate = ""
    @State private var vehicle = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var submitting = false
    @State private var error: String?
    @State private var succeeded = false
    var body: some View {
        ScreenBase("إنشاء حساب جديد") {
            HStack(spacing: 12) {
                StationBrandMark(size: 42)
                VStack(alignment: .leading, spacing: 5) {
                    Text("حسابك مع الترتوري").font(.headline)
                    Text("تابع شحن سيارتك ورصيدك ونقاطك").font(.caption).foregroundStyle(.secondary)
                }
            }
            if succeeded {
                NativeCard {
                    VStack(alignment: .leading, spacing: 18) {
                        Label("تم إرسال طلب التسجيل", systemImage: "checkmark.circle.fill").font(.title3.bold()).foregroundStyle(StationStyle.green)
                        Text("حسابك بانتظار موافقة إدارة المحطة. بعد التفعيل بتقدر تدخل بنفس رقم الهاتف وكلمة المرور.").font(.subheadline)
                        Text("إذا كان الرقم مسجلًا من قبل، يبقى الحساب أو الطلب السابق كما هو.").font(.caption).foregroundStyle(.secondary)
                        StationPrimaryButton(title: "العودة لتسجيل الدخول") { dismiss() }
                    }
                }
            } else {
                NativeCard {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("بياناتك الشخصية", systemImage: "person.fill").font(.headline)
                        field("الاسم الكامل", hint: "اكتب اسمك الكامل", text: $name, type: .name)
                        field("رقم الهاتف", hint: "0791234567", text: $phone, keyboard: .phonePad, type: .telephoneNumber)
                    }
                }
                NativeCard {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("سيارتك", systemImage: "car.side.fill").font(.headline)
                        HStack(alignment: .top, spacing: 12) {
                            field("ترميز اللوحة", hint: "12", text: $code, keyboard: .numberPad)
                            field("رقم اللوحة", hint: "34567", text: $plate, keyboard: .numberPad)
                        }
                        field("نوع السيارة", hint: "الشركة والموديل", text: $vehicle)
                    }
                }
                NativeCard {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("حماية حسابك", systemImage: "lock.shield.fill").font(.headline)
                        Text("كلمة المرور").font(.caption.weight(.semibold))
                        SecureField("كلمة مرور جديدة", text: $password).textContentType(.newPassword).padding(14).background(StationStyle.bg, in: RoundedRectangle(cornerRadius: 12))
                        Text("تأكيد كلمة المرور").font(.caption.weight(.semibold))
                        SecureField("أعد كتابة كلمة المرور", text: $confirmation).textContentType(.newPassword).padding(14).background(StationStyle.bg, in: RoundedRectangle(cornerRadius: 12))
                        Text("8 خانات على الأقل: حروف وأرقام ورمز مثل ! أو @").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if let error { Label(error, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
                Text("التسجيل للزبائن. صلاحيات الموظفين والإدارة يحددها مالك المحطة.").font(.caption).foregroundStyle(.secondary)
                StationPrimaryButton(title: "إرسال طلب التسجيل", loading: submitting) { Task { await submit() } }.disabled(submitting)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button(succeeded ? "إغلاق" : "رجوع") { dismiss() }.disabled(submitting) } }
        .interactiveDismissDisabled(submitting)
    }
    private func field(_ label: String, hint: String, text: Binding<String>, keyboard: UIKeyboardType = .default, type: UITextContentType? = nil) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).font(.caption.weight(.semibold))
            TextField(hint, text: text).keyboardType(keyboard).textContentType(type).autocorrectionDisabled()
                .padding(14).background(StationStyle.bg, in: RoundedRectangle(cornerRadius: 12))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func submit() async {
        guard !submitting else { return }
        error = registrationProblem(name: name, phone: phone, code: code, plate: plate, vehicle: vehicle, password: password, confirmation: confirmation)
        guard error == nil else { return }
        submitting = true
        defer { submitting = false }
        do {
            let result = try await model.api("/auth/register", method: "POST", body: [
                "full_name": name.trimmingCharacters(in: .whitespacesAndNewlines),
                "phone": nativeDigits(phone).trimmingCharacters(in: .whitespacesAndNewlines),
                "plate_code": nativeDigits(code), "plate_number": nativeDigits(plate),
                "vehicle_type": vehicle.trimmingCharacters(in: .whitespacesAndNewlines),
                "password": password, "password_confirmation": confirmation
            ]) as? [String: Any] ?? [:]
            guard result["status"] as? String == "pending" else { throw StationAPIError.message("لم يصل تأكيد التسجيل. راجع المحطة قبل المحاولة مجددًا.") }
            password = ""; confirmation = ""
            succeeded = true
            onRegistered(phone)
        } catch { self.error = stationWriteFailure(error) }
    }
}

@MainActor
private struct AppTopBar: View {
    @ObservedObject var model: StationAppModel
    @State private var showDiagnostics114=false
    private var greeting117:String{model.isCustomer ? "أهلًا "+String(model.displayName.split(separator:" ").first ?? Substring(model.displayName)):"الترتوري"}
    var body: some View {
        VStack(spacing:3){
            HStack(spacing:10){
                StationBrandMark(size:35)
                VStack(alignment:.leading,spacing:3){Text(greeting117).font(.system(size:18,weight:.bold)).lineLimit(1);Text(model.isCustomer ? "معك في كل رحلة كهربائية":model.displayName).font(.system(size:11)).foregroundStyle(StationStyle.ink.opacity(0.65)).lineLimit(1)}
                Spacer(minLength:3)
                Button{model.loadNoticeAccount();model.showNoticeInbox=true}label:{
                    ZStack(alignment:.topTrailing){Image(systemName:"bell").font(.system(size:20)).frame(width:42,height:42).glass117(21);if model.unreadNotices>0{Text("\(min(model.unreadNotices,99))").font(.system(size:9,weight:.bold)).foregroundStyle(.white).padding(4).background(.red,in:Circle())}}
                }.buttonStyle(.plain).accessibilityLabel("الإشعارات، \(model.unreadNotices) غير مقروء")
                Menu{
                    Button{Task{await model.refresh()}}label:{Label("تحديث البيانات",systemImage:"arrow.clockwise")}.disabled(model.busy || model.isRefreshing)
                    Button{showDiagnostics114=true}label:{Label("سجل الأخطاء والتشخيص",systemImage:"wrench.and.screwdriver")}
                    StationLangButton147()
                    Button(role:.destructive){Task{await model.signOut()}}label:{Label("تسجيل الخروج",systemImage:"rectangle.portrait.and.arrow.right")}
                }label:{Image(systemName:"ellipsis").font(.system(size:20)).frame(width:40,height:42).glass117(21)}.accessibilityLabel("المزيد من خيارات الحساب")
            }
            if model.isRefreshing{HStack(spacing:6){ProgressView().controlSize(.mini);Text("جارٍ تحديث البيانات…");Spacer()}.font(.system(size:10)).foregroundStyle(StationStyle.blue)}
            else if let issue=model.refreshIssue{Label(issue,systemImage:"wifi.exclamationmark").font(.system(size:10)).foregroundStyle(Color(red:0.6,green:0.28,blue:0.03)).frame(maxWidth:.infinity,alignment:.leading)}
            else if let updated=model.lastRefreshed,!model.isCustomer{HStack(spacing:4){Image(systemName:"checkmark.circle");Text("آخر تحديث");Text(updated,style:.time);Spacer()}.font(.system(size:10)).foregroundStyle(.secondary)}
        }.padding(.horizontal,16).padding(.vertical,7).foregroundStyle(StationStyle.ink).tint(StationStyle.blue).background{GlassBackground117()}
        .sheet(isPresented:$showDiagnostics114){StationDiagnosticsView114()}
    }
}

@MainActor
private struct CustomerTabs: View {
    @ObservedObject var model: StationAppModel
    @SceneStorage("tartory.customer.selected-tab") private var selectedTab = 0
    var body: some View {
        VStack(spacing:0){
            AppTopBar(model:model)
            TabView(selection:$selectedTab){
                NavigationStack{CustomerHome(model:model).toolbar(.hidden,for:.tabBar)}.tabItem{Label("الرئيسية",systemImage:"house.fill")}.tag(0)
                NavigationStack{CustomerSessions(model:model).toolbar(.hidden,for:.tabBar)}.tabItem{Label("جلساتي",systemImage:"bolt.fill")}.tag(1)
                NavigationStack{CustomerBenefits128(model:model).toolbar(.hidden,for:.tabBar)}.tabItem{Label("المكافآت",systemImage:"star.fill")}.tag(2)
                NavigationStack{CustomerQueue(model:model).toolbar(.hidden,for:.tabBar)}.tabItem{Label("الدور",systemImage:"person.3.fill")}.tag(3)
                NavigationStack{CustomerAccount(model:model).toolbar(.hidden,for:.tabBar)}.tabItem{Label("حسابي",systemImage:"person.crop.circle.fill")}.tag(4)
            }.toolbar(.hidden,for:.tabBar).safeAreaInset(edge:.bottom,spacing:0){GlassTabBar117(selection:$selectedTab,items:[(0,"الرئيسية","house.fill"),(1,"جلساتي","doc.text"),(3,"الدور","person.3"),(2,"المكافآت","star.circle"),(4,"حسابي","person.crop.circle")])}
        }.background{GlassBackground117()}.task{await model.refresh()}
    }
}
@MainActor
private struct OwnerTabs: View {
    @ObservedObject var model: StationAppModel
    @SceneStorage("tartory.owner.selected-tab") private var selectedTab = 0
    var body: some View {
        VStack(spacing:0){
            AppTopBar(model:model)
            TabView(selection:$selectedTab){
                NavigationStack{OwnerHome(model:model).toolbar(.hidden,for:.tabBar)}.tabItem{Label("الرئيسية",systemImage:"house.fill")}.tag(0)
                NavigationStack{NavigationSection128(model:model,section:.operations).toolbar(.hidden,for:.tabBar)}.tabItem{Label("التشغيل",systemImage:"bolt.fill")}.tag(1)
                NavigationStack{NavigationSection128(model:model,section:.finance).toolbar(.hidden,for:.tabBar)}.tabItem{Label("المالية",systemImage:"wallet.bifold.fill")}.tag(2)
                NavigationStack{NavigationSection128(model:model,section:.customers).toolbar(.hidden,for:.tabBar)}.tabItem{Label("الزبائن",systemImage:"person.2.fill")}.tag(4)
                NavigationStack{ManagementHome(model:model).toolbar(.hidden,for:.tabBar)}.tabItem{Label("المزيد",systemImage:"square.grid.2x2.fill")}.tag(3)
            }.toolbar(.hidden,for:.tabBar).safeAreaInset(edge:.bottom,spacing:0){GlassTabBar117(selection:$selectedTab,items:[(0,"الرئيسية","house"),(1,"التشغيل","bolt"),(4,"الزبائن","person.2"),(2,"المالية","wallet.bifold"),(3,"المزيد","square.grid.2x2")])}
        }.background{GlassBackground117()}.task{await model.refresh()}
    }
}
@MainActor
private struct StaffTabs: View {
    @ObservedObject var model: StationAppModel
    @SceneStorage("tartory.staff.selected-tab") private var selectedTab = 0
    var body: some View {
        VStack(spacing:0){
            AppTopBar(model:model)
            if model.role=="accountant"{
                TabView(selection:$selectedTab){
                    NavigationStack{AccountantOverview135(model:model).toolbar(.hidden,for:.tabBar)}.tabItem{Label("الرئيسية",systemImage:"gauge.with.dots.needle.67percent")}.tag(0)
                    NavigationStack{AccountantOrders(model:model).toolbar(.hidden,for:.tabBar)}.tabItem{Label("الفواتير",systemImage:"doc.text.fill")}.tag(1)
                    NavigationStack{AccountantHistory135(model:model).toolbar(.hidden,for:.tabBar)}.tabItem{Label("الشفتات",systemImage:"clock.fill")}.tag(2)
                }.toolbar(.hidden,for:.tabBar).safeAreaInset(edge:.bottom,spacing:0){GlassTabBar117(selection:$selectedTab,items:[(0,"الرئيسية","house"),(1,"الفواتير","doc.text"),(2,"الشفتات","clock")])}
            }else{
                TabView(selection:$selectedTab){
                    NavigationStack{StaffHome(model:model).toolbar(.hidden,for:.tabBar)}.tabItem{Label("الرئيسية",systemImage:"gauge.with.dots.needle.67percent")}.tag(0)
                    NavigationStack{StaffSessions(model:model).toolbar(.hidden,for:.tabBar)}.tabItem{Label("الجلسات",systemImage:"bolt.fill")}.tag(1)
                    NavigationStack{StaffQueue(model:model).toolbar(.hidden,for:.tabBar)}.tabItem{Label("الدور",systemImage:"person.3.fill")}.tag(2)
                    NavigationStack{StaffWallets(model:model).toolbar(.hidden,for:.tabBar)}.tabItem{Label("أرصدة الزبائن",systemImage:"wallet.bifold.fill")}.tag(3)
                    NavigationStack{StaffShift(model:model).toolbar(.hidden,for:.tabBar)}.tabItem{Label("الشفت",systemImage:"clock.fill")}.tag(4)
                }.toolbar(.hidden,for:.tabBar).safeAreaInset(edge:.bottom,spacing:0){GlassTabBar117(selection:$selectedTab,items:[(0,"الرئيسية","house"),(1,"الجلسات","bolt"),(2,"الدور","person.3"),(3,"الأرصدة","wallet.bifold"),(4,"الشفت","clock")])}
            }
        }.background{GlassBackground117()}.task{await model.refresh()}
    }
}

// Shared station photo header, now styled with the approved Glass117 identity.
private struct SportDashboard<Content: View>: View {
    let image:String;let title:String;let subtitle:String;let content:Content
    init(image:String,title:String,subtitle:String,@ViewBuilder content:()->Content){self.image=image;self.title=title;self.subtitle=subtitle;self.content=content()}
    var body:some View{
        ScrollView{
            LazyVStack(alignment:.leading,spacing:14){
                GeometryReader{p in Image(image).resizable().scaledToFill().frame(width:p.size.width,height:170).clipped().clipShape(RoundedRectangle(cornerRadius:24))}.frame(height:170).accessibilityHidden(true)
                VStack(alignment:.leading,spacing:5){Text(title).font(.system(size:26,weight:.bold));Text(subtitle).font(.system(size:12)).foregroundStyle(.secondary)}.foregroundStyle(StationStyle.ink)
                content
            }.padding(16).padding(.bottom,12)
        }.background{GlassBackground117()}.navigationBarTitleDisplayMode(.inline)
    }
}

private struct SportAction: View {
    let title:String; let icon:String; var compact=false
    var body: some View {
        Group {
            if compact {
                VStack(spacing:8) {
                    Image(systemName:icon).font(.system(size:23,weight:.bold))
                    Text(title).font(.system(size:12,weight:.bold)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                }.padding(12).frame(maxWidth:.infinity,minHeight:82)
            } else {
                HStack(spacing:10) {
                    Image(systemName:icon).font(.system(size:30,weight:.bold))
                    Text(title).font(.system(size:17,weight:.bold)).fixedSize(horizontal:false,vertical:true)
                    Spacer(minLength:0)
                    Image(systemName:"arrow.left").font(.headline).padding(10).foregroundStyle(.white).background(Color.white.opacity(0.16),in:Circle())
                }.padding(16).frame(maxWidth:.infinity,minHeight:78,alignment:.leading)
            }
        }.foregroundStyle(.white).background(StationStyle.blue,in:RoundedRectangle(cornerRadius:18,style:.continuous)).overlay(RoundedRectangle(cornerRadius:18,style:.continuous).strokeBorder(Color.white.opacity(0.16)))
    }
}
private struct SportQuickLink: View {
    let title:String; let detail:String; let icon:String
    var body: some View {
        HStack(spacing:10) {
            Image(systemName:icon).font(.system(size:21,weight:.semibold)).foregroundStyle(StationStyle.blue).frame(width:42,height:42).background(StationStyle.blue.opacity(0.08),in:RoundedRectangle(cornerRadius:13,style:.continuous))
            VStack(alignment:.leading,spacing:5) {
                Text(title).font(.system(size:13,weight:.bold))
                Text(detail).font(.system(size:11)).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength:0)
            Image(systemName:"chevron.left").font(.caption2.bold()).foregroundStyle(StationStyle.blue).frame(width:24,height:32)
        }.padding(14).frame(maxWidth:.infinity,minHeight:78,alignment:.leading)
            .foregroundStyle(StationStyle.ink).glass117(20)
    }
}
private struct SportMachineRow: View {
    @ObservedObject var model:StationAppModel
    let charger:[String:Any]
    private var id:String { textValue(charger["id"]) }
    private var charging:Bool { model.connectors.contains { textValue($0["charger_id"]) == id && textValue($0["status"]) == "Charging" } }
    var body:some View {
        HStack(spacing:12) {
            Image(systemName:"ev.charger.fill").font(.system(size:27)).foregroundStyle(id.contains("202408") ? StationStyle.ink:Color.gray).frame(width:39,height:49).background(StationStyle.bg,in:RoundedRectangle(cornerRadius:10))
            VStack(alignment:.leading,spacing:4) {
                Text(model.chargerName(id)).font(.system(size:14,weight:.bold))
                Text(model.connected(id) ? "متصل بالنظام":"لا يوجد اتصال حديث").font(.system(size:10)).foregroundStyle(.secondary)
            }
            Spacer(minLength:0)
            StatusPill(label:model.connected(id) ? (charging ? "يشحن":"متصل") : "غير متصل",color:model.connected(id) ? StationStyle.green:.orange)
            Image(systemName:"chevron.left").font(.caption2).foregroundStyle(.secondary)
        }.padding(.vertical,10).contentShape(Rectangle())
    }
}

private struct NativeCard<Content: View>: View {
    @Environment(\.stationAccent) private var accent
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        VStack(alignment:.leading,spacing:10){content}.padding(15).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(StationStyle.ink).glass117(22)
    }
}
private struct MetricTile: View {
    let title: String; let value: String; let detail: String; let icon: String
    var tint: Color = StationStyle.brand
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Text(title).font(.caption).foregroundStyle(.secondary); Spacer(minLength: 0); Image(systemName: icon).font(.caption).foregroundStyle(tint) }
            Text(value).font(.system(size: 24, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(StationStyle.ink).lineLimit(1).minimumScaleFactor(0.6)
            if !detail.isEmpty { Text(detail).font(.system(size: 10)).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(13)
            .glass117(20)
    }
}
private struct HeroBanner: View {
    let title: String; let value: String; let detail: String
    var accent: Color = StationStyle.brand
    var icon = "bolt.fill"
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack { Text(title).font(.caption.weight(.medium)).opacity(0.9); Spacer(); Image(systemName: icon).font(.title3).opacity(0.8) }
            Text(value).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
            Text(detail).font(.system(size: 11)).opacity(0.88).fixedSize(horizontal: false, vertical: true)
        }.foregroundStyle(.white).padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(LinearGradient(colors: [Color(red:0.82,green:0.32,blue:0.02),StationStyle.blue], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 20))
    }
}
private struct StatusPill: View {
    let label: String
    var color: Color = StationStyle.green
    var body: some View { Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(color).padding(.horizontal, 10).padding(.vertical, 6).background(color.opacity(0.10), in: Capsule()) }
}
private struct SectionHeading: View {
    let title: String; var detail = ""
    var body: some View { HStack { Text(title).font(.system(size: 15, weight: .bold)); Spacer(); if !detail.isEmpty { Text(detail).font(.caption2).foregroundStyle(.secondary) } }.padding(.top, 5) }
}
private struct ValueLine: View {
    let title: String; let value: String
    var body: some View { HStack(alignment: .firstTextBaseline) { Text(title).font(.caption).foregroundStyle(.secondary); Spacer(); Text(value).font(.system(size: 13, weight: .semibold)).monospacedDigit().multilineTextAlignment(.trailing) }.padding(.vertical, 5) }
}
private struct ScreenBase<Content: View>: View {
    @Environment(\.stationAccent) private var accent
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented
    let title: String; let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text("الترتوري EV · عمّان").font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 3)
                Text(title).font(.system(size: 25, weight: .bold)).foregroundStyle(StationStyle.ink).padding(.bottom, 5)
                content
            }.padding(.horizontal, 18).padding(.bottom, 24)
        }.background{GlassBackground117()}.navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isPresented)
        .toolbar {
            if isPresented { ToolbarItem(placement:.navigationBarLeading) { Button { dismiss() } label: { Label("رجوع",systemImage:"chevron.right") } } }
        }
    }
}

@MainActor
private struct CustomerHome: View {
    @ObservedObject var model: StationAppModel
    @State private var scanner = false
    @State private var confirmVehicle = false
    @State private var selectedVehicle117=""
    private var wallets: [[String: Any]] { list(model.portal["wallets"]) }
    private var vehicles: [[String: Any]] { list(model.portal["vehicles"]) }
    private var active: [[String: Any]] { list(model.portal["active"]) }
    private var car117:[String:Any]?{vehicles.first{textValue($0["id"])==selectedVehicle117} ?? vehicles.first}
    private var carID117:String{textValue(car117?["id"],fallback:"")}
    private var confirmationVehicles117:[[String:Any]]{vehicles.filter{textValue($0["id"])==carID117}+vehicles.filter{textValue($0["id"]) != carID117}}
    private var available117:String{
        guard let groups=model.queueSummary["groups"] as? [String:Any],!groups.isEmpty else{return "غير متوفر حاليًا"}
        let values=groups.values.compactMap{($0 as? [String:Any]).flatMap{numeric($0["available"])}}
        guard values.count==groups.count else{return "غير متوفر حاليًا"}
        return "\(Int(values.reduce(0,+))) متاح"
    }
    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                LazyVStack(spacing:7){
                    Image("SportStation").resizable().scaledToFill().frame(width:max(0,geometry.size.width-32),height:min(150,max(105,geometry.size.height*0.19))).clipped().clipShape(RoundedRectangle(cornerRadius:24)).accessibilityLabel("محطة الترتوري لشحن المركبات")
                    balance117
                    vehicle117
                    NavigationLink{FleetInvoices120(model:model)}label:{GlassServiceTile117(title:"حساب الشركة والأسطول",detail:"السيارات والشحنات والفواتير",icon:"building.2.fill")}.buttonStyle(.plain)
                    Button{scanner=true}label:{GlassScan117(diameter:min(140,max(112,geometry.size.height*0.185)))}.buttonStyle(.plain).disabled(model.busy).accessibilityLabel("مسح رمز QR واختيار السيارة لتأكيد طلب الشحن")
                    services117
                    NavigationLink{ManualCharge113(model:model)}label:{Label("الرمز تالف؟ اختر الشاحن يدويًا",systemImage:"hand.tap").font(.system(size:12,weight:.medium)).frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.plain)
                    if let request=model.qrRequests113.first{StartRequestStatus113(model:model,row:request)}
                    if !active.isEmpty {
                        SectionHeading(title:"شحنك الآن")
                        ForEach(Array(active.enumerated()),id:\.offset){_,session in LiveChargingCard139(model:model,session:session)}
                    }
                    HStack(spacing:10){
                        NavigationLink{CustomerServices113(model:model)}label:{GlassServiceTile117(title:"كل خدماتي",detail:"العروض والكشوفات والطلبات",icon:"square.grid.2x2")}.buttonStyle(.plain)
                        NavigationLink{CustomerHelp113(model:model)}label:{GlassServiceTile117(title:"مساعدة المحطة",detail:"أرسل المشكلة وتابع الرد",icon:"bubble.left.and.bubble.right")}.buttonStyle(.plain)
                    }
                    if active.isEmpty{NativeCard{Label("ما عندك جلسة شحن نشطة",systemImage:"bolt.slash").font(.subheadline).foregroundStyle(.secondary)}}
                    if vehicles.count>1 {
                        NativeCard{Text("سياراتك").font(.headline);ForEach(Array(vehicles.enumerated()),id:\.offset){_,car in Label(textValue(car["plate_number"])+" · "+vehicleName(car),systemImage:"car.side")}}
                    }
                    if let groups=model.queueSummary["groups"] as? [String:Any]{
                        NativeCard{Text("التوفّر حسب الموصل").font(.headline);ForEach(["GBT","CCS1","CCS2","NACS","Type2"],id:\.self){type in
                            if let group=groups[type] as? [String:Any]{ValueLine(title:type,value:"\(textValue(group["available"])) متاح · \(textValue(group["waiting"])) بالانتظار")}
                        }}
                    }
                }.padding(.horizontal,16).padding(.top,6).padding(.bottom,20)
            }.background{GlassBackground117()}.refreshable{await model.refresh()}
        }.toolbar(.hidden,for:.navigationBar)
        .sheet(isPresented: $scanner) {
            QRScannerView(onCode: { code in
                scanner = false
                Task {
                    await model.scanCharger(code)
                    confirmVehicle = model.pendingOutlet != nil
                }
            }, onCancel: { scanner = false })
        }
        .confirmationDialog("اختَر السيارة لطلب الشحن", isPresented: $confirmVehicle, titleVisibility: .visible) {
            ForEach(Array(confirmationVehicles117.enumerated()), id: \.offset) { _, vehicle in
                Button("\(textValue(vehicle["plate_number"])) · \(textValue(vehicle["vehicle_type"]))") {
                    if let id = (vehicle["id"] as? NSNumber)?.intValue { Task { await model.startScannedCharge(vehicleID: id) } }
                }
            }
            Button("إلغاء", role: .cancel) { model.pendingOutlet = nil }
        } message: {
            Text("\(textValue(model.pendingOutlet?["display_name"])) · الفرد \(textValue(model.pendingOutlet?["connector_id"])) · \(tariffText113(model.portal)) · لن يبدأ الشحن إلا بعد تأكيد السيارة وإرسال الطلب.")
        }
    }
    private var balance117:some View{
        HStack(spacing:0){
            NavigationLink{CustomerWallet113(model:model)}label:{
                HStack(spacing:9){Image(systemName:"wallet.bifold").font(.system(size:25)).foregroundStyle(StationStyle.blue);VStack(alignment:.leading,spacing:5){Text("رصيدك").font(.system(size:12)).foregroundStyle(StationStyle.ink.opacity(0.7));Text(amount(wallets.first?["available_jod"])).font(.system(size:22,weight:.bold,design:.rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)}}.frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint("عرض سجل شحن الرصيد")
            Rectangle().fill(StationStyle.blue.opacity(0.18)).frame(width:1,height:39).padding(.horizontal,13)
            NavigationLink{CustomerPoints(model:model)}label:{HStack(spacing:8){Image(systemName:"star.circle.fill").font(.system(size:27)).foregroundStyle(Color(red:0.92,green:0.62,blue:0.05));VStack(alignment:.leading,spacing:5){Text("نقاطك").font(.system(size:12)).foregroundStyle(StationStyle.ink.opacity(0.7));Text(decimal(model.points["available"],digits:2)).font(.system(size:21,weight:.bold,design:.rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)}}}.buttonStyle(.plain)
        }.foregroundStyle(StationStyle.ink).padding(.horizontal,15).padding(.vertical,11).frame(maxWidth:.infinity).glass117(22)
    }
    private var vehicle117:some View{
        Menu {
            ForEach(Array(vehicles.enumerated()),id:\.offset){_,car in Button{selectedVehicle117=textValue(car["id"])}label:{Label(textValue(car["plate_number"])+" · "+vehicleName(car),systemImage:textValue(car["id"])==carID117 ? "checkmark.circle":"car.side")}}
        }label:{
            HStack(spacing:10){Image(systemName:"car.side.fill").font(.system(size:23)).foregroundStyle(StationStyle.blue).frame(width:37,height:37).background(StationStyle.blue.opacity(0.08),in:Circle());VStack(alignment:.leading,spacing:3){Text("سيارتي").font(.system(size:11)).foregroundStyle(.secondary);Text(textValue(car117?["plate_number"],fallback:"ما في سيارة مسجّلة")).font(.system(size:14,weight:.semibold))};Spacer();if let car=car117{Text(vehicleName(car)).font(.system(size:11)).foregroundStyle(.secondary).lineLimit(1)};Image(systemName:"chevron.down").font(.caption)}.foregroundStyle(StationStyle.ink).padding(.horizontal,13).padding(.vertical,6).glass117(19)
        }.disabled(vehicles.isEmpty).accessibilityLabel("اختيار السيارة، "+textValue(car117?["plate_number"]))
    }
    private var services117:some View{
        LazyVGrid(columns:[GridItem(.flexible(),spacing:8),GridItem(.flexible(),spacing:8)],spacing:8){
            NavigationLink{ManualCharge113(model:model)}label:{GlassServiceTile117(title:"المنافذ المتاحة",detail:available117,icon:"powerplug.fill",color:StationStyle.green)}.buttonStyle(.plain)
            NavigationLink{CustomerQueue(model:model)}label:{GlassServiceTile117(title:"الدور",detail:glassQueueDetail117(list(model.customerQueue["items"]),vehicleID:carID117),icon:"person.3.fill")}.buttonStyle(.plain)
            NavigationLink{CustomerRequestComposer113(model:model,kind:"help")}label:{GlassServiceTile117(title:"المساعدة",detail:"تواصل مع موظفي المحطة",icon:"bubble.left.and.bubble.right.fill",color:StationStyle.blue)}.buttonStyle(.plain)
            NavigationLink{CustomerCoupons113(model:model)}label:{GlassServiceTile117(title:"الكوبونات",detail:"عروضك ومكافآتك",icon:"ticket.fill",color:Color(red:0.84,green:0.48,blue:0.02))}.buttonStyle(.plain)
        }
    }
}

private struct ActiveSessionCard: View {
    let session: [String: Any]
    var body: some View { SessionSummary(session: session.merging(["status":"active"], uniquingKeysWith: { _, new in new })) }
}

@MainActor
private struct CustomerSessions: View {
    @ObservedObject var model:StationAppModel
    var body:some View { CustomerSessionHistory113(model:model) }
}

@MainActor
private struct CustomerPoints: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: StationAppModel
    var body: some View {
        ScreenBase("نقاطي") {
            NativeCard {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("رصيد النقاط").font(.subheadline).foregroundStyle(.secondary)
                        Text(decimal(model.points["balance"], digits: 2)).font(.largeTitle.bold())
                        Text("المتاح \(textValue(model.points["available"], fallback: "0")) · المحجوز \(textValue(model.points["held"], fallback: "0"))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "star.circle.fill").font(.system(size: 42)).foregroundStyle(StationStyle.green)
                }
            }
            Text("سجل النقاط").font(.headline)
            ForEach(Array(list(model.points["ledger"]).enumerated()), id: \.offset) { _, row in
                NativeCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(textValue(row["reason"])).font(.subheadline.weight(.semibold))
                            Text(localDate(row["at"])).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(((numeric(row["points"]) ?? 0) > 0 ? "+" : "") + decimal(row["points"], digits: 2)).font(.headline).foregroundStyle((numeric(row["points"]) ?? 0) < 0 ? Color.red : StationStyle.green).environment(\.layoutDirection,.leftToRight)
                    }
                }
            }
            Text("المكافآت المتاحة").font(.headline)
            ForEach(Array(list(model.points["rewards"]).enumerated()), id: \.offset) { _, reward in
                NativeCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(textValue(reward["name"])).font(.headline)
                            Text("التكلفة: \(textValue(reward["cost"])) نقطة").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("طلب") { Task { await requestReward(reward) } }
                            .buttonStyle(StationPrimary120()).tint(StationStyle.brand)
                    }
                }
            }
        }
    }
    private func requestReward(_ reward: [String: Any]) async {
        do {
            _ = try await model.api("/customer/points/requests", method: "POST", body: [
                "request_id": UUID().uuidString.lowercased(),
                "reward_id": (reward["id"] as? NSNumber)?.intValue ?? 0,
                "expected_cost": (reward["cost"] as? NSNumber)?.intValue ?? 0,
                "expected_version": (reward["version"] as? NSNumber)?.intValue ?? 1
            ])
            model.message = "تم إرسال طلب المكافأة للمراجعة."
            model.points = try await model.api("/customer/points") as? [String: Any] ?? [:]
        } catch { model.message = stationWriteFailure(error) }
    }
}

@MainActor
private struct CustomerQueue: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: StationAppModel
    @State private var selectedType = "GBT"
    @State private var selectedVehicle113 = ""
    @State private var joining113=false
    @State private var queueIssue113:String?
    @State private var queueRequest113=UUID().uuidString.lowercased()
    @State private var vehicleConnectors113:[[String:Any]]=[]
    private var vehicles113:[[String:Any]] { list(model.portal["vehicles"]) }

    private let types = ["GBT", "CCS1", "CCS2", "NACS", "Type2"]
    var body: some View {
        ScreenBase("الدور") {
            NativeCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("احجز دورًا للشحن").font(.headline)
                    Picker("السيارة",selection:$selectedVehicle113) {
                        Text("اختر سيارتك").tag("")
                        ForEach(Array(vehicles113.enumerated()),id:\.offset) { _,car in Text("\(textValue(car["plate_number"])) · \(vehicleName(car))").tag(textValue(car["id"])) }
                    }.pickerStyle(.menu)
                    Picker("نوع منفذ السيارة", selection: $selectedType) {
                        ForEach(types, id: \.self) { Text($0).tag($0) }
                    }.pickerStyle(.menu)
                    Text("تأكد من نوع مدخل سيارتك الفعلي. الدور للنداء فقط. بعد النداء أكد حضورك ضمن المهلة، أو أجّل دورك. العودة بعد التأجيل تكون لآخر فئة الأولوية ولا تحجز الماكينة.").font(.caption).foregroundStyle(.secondary)
                    if let issue=queueIssue113 { Text(issue).font(.caption).foregroundStyle(.red) }
                    Button(joining113 ? "جارٍ الحجز…":"تأكيد السيارة والمنفذ وحجز الدور") { Task { await joinQueue() } }.disabled(joining113 || selectedVehicle113.isEmpty)
                        .buttonStyle(StationPrimary120()).tint(StationStyle.brand)
                }
            }
            let rows = list(model.customerQueue["items"])
            if rows.isEmpty { NativeCard { Text("ما عندك دور حاليًا").foregroundStyle(.secondary) } }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                NativeCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("دور \(textValue(row["ticket_number"] ?? row["id"]))").font(.headline)
                            if let plate=row["plate_number"] as? String { Text("السيارة: " + plate).font(.subheadline) }
                            if let estimate=row["wait_estimate"] as? [String:Any] {
                                Text("انتظار تقديري: \(textValue(estimate["low_minutes"]))–\(textValue(estimate["high_minutes"])) دقيقة").font(.caption).foregroundStyle(.secondary)
                                Text("حسب جلسات سابقة؛ يتغير مع الإشغال").font(.caption2).foregroundStyle(.secondary)
                            }
                            if textValue(row["state"])=="called",let deadline=stationDate(row["call_deadline"]) {
                                HStack{Text("مهلة تأكيد الحضور:");Text(deadline,style:.timer).monospacedDigit()}.font(.caption).foregroundStyle(.orange)
                            }
                            Text("\(textValue(row["connector_type"])) · \(nativeChoice(textValue(row["state"]))) · أمامك \(textValue(row["ahead"]))").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(spacing:8){
                            if textValue(row["state"])=="called"{Button("أنا حاضر"){Task{await queueAction113(row,"accept")}}}
                            if textValue(row["state"])=="paused"{Button("العودة للدور"){Task{await queueAction113(row,"resume")}}}
                            else{Button("تأجيل دوري"){Task{await queueAction113(row,"pause")}}}
                            Button("إلغاء",role:.destructive) { Task { await cancelQueue(row) } }
                        }.buttonStyle(StationSecondary120())
                    }
                }
            }
            let groups = model.queueSummary["groups"] as? [String: Any] ?? [:]
            Text("الانتظار الحالي").font(.headline)
            ForEach(types, id: \.self) { type in
                let group = groups[type] as? [String: Any] ?? [:]
                NativeCard { HStack { Text(type).bold(); Spacer(); Text("\(textValue(group["waiting"], fallback: "—")) بالانتظار · \(textValue(group["available"], fallback: "—")) متاح") } }
            }
        }.task {
            #if DEBUG
            if model.designPreview { selectedVehicle113="1";return }
            #endif
            do { vehicleConnectors113=list(try await model.api("/customer/mobile/vehicle-connectors")) }
            catch { if let text=stationReadFailure(error) { queueIssue113=text } }
            if vehicles113.count==1 { selectedVehicle113=textValue(vehicles113[0]["id"]) }
        }.onChange(of:selectedVehicle113) { value in
            if let saved=vehicleConnectors113.first(where:{textValue($0["vehicle_id"])==value})?["connector_type"] as? String,types.contains(saved) {selectedType=saved}
            queueRequest113=UUID().uuidString.lowercased()
        }.onChange(of:selectedType) { _ in queueRequest113=UUID().uuidString.lowercased() }
    }
    private func joinQueue() async {
        guard !joining113,let vehicle=Int(selectedVehicle113) else { return }
        joining113=true;queueIssue113=nil;defer { joining113=false }
        do {
            _ = try await model.api("/customer/mobile/queue",method:"POST",body:["request_id":queueRequest113,"vehicle_id":vehicle,"connector_type":selectedType,"confirmed":true])
            queueRequest113=UUID().uuidString.lowercased()
            model.message="تم حجز دور سيارتك للمنفذ \(selectedType). الدور لا يبدأ الشحن ولا يمنع تشغيل الماكينة."
            model.customerQueue=try await model.api("/customer/mobile/queue") as? [String:Any] ?? [:]
        } catch { queueIssue113=stationWriteFailure(error) }
    }
    private func queueAction113(_ row:[String:Any],_ action:String) async {
        do{_=try await model.api("/customer/mobile/queue/\(textValue(row["id"]))/\(action)",method:"POST",body:[:]);model.customerQueue=try await model.api("/customer/mobile/queue") as? [String:Any] ?? [:]}
        catch{queueIssue113=stationWriteFailure(error)}
    }
    private func cancelQueue(_ row: [String: Any]) async {
        guard let id = row["id"] else { return }
        do {
            _ = try await model.api("/customer/queue/\(textValue(id))/cancel", method: "POST", body: [:])
            model.customerQueue = try await model.api("/customer/mobile/queue") as? [String: Any] ?? [:]
        } catch { model.message = stationWriteFailure(error) }
    }
}

@MainActor
private struct CustomerAccount: View {
    @ObservedObject var model: StationAppModel
    var body: some View {
        ScreenBase("حسابي") {
            let wallet = list(model.portal["wallets"]).first ?? [:]
            NavigationLink { CustomerWallet113(model:model) } label: { HeroBanner(title: "رصيد المحفظة المتاح", value: amount(wallet["available_jod"]), detail: "الرصيد وشحناته السابقة وحركاته", icon: "wallet.bifold.fill") }.buttonStyle(.plain)
            if model.isCustomer {
                NavigationLink{FleetInvoices120(model:model)}label:{SportQuickLink(title:"حساب الشركة والأسطول",detail:"السيارات والجلسات والفواتير حسب صلاحيتك",icon:"building.2.fill")}.buttonStyle(.plain)
            }
            NavigationLink{NavigationSection128(model:model,section:.customers)}label:{SportQuickLink(title:"سياراتي وبياناتي",detail:"المركبات وطلبات تعديل بيانات الحساب",icon:"car.2.fill")}.buttonStyle(.plain)
            NavigationLink{CustomerBenefits128(model:model)}label:{SportQuickLink(title:"النقاط والمكافآت",detail:"الرصيد والحركات والكوبونات والعروض",icon:"star.circle.fill")}.buttonStyle(.plain)
            NavigationLink{CustomerHelp113(model:model)}label:{SportQuickLink(title:"المساعدة والطلبات",detail:"تواصل مع المحطة وتابع الرد",icon:"bubble.left.and.bubble.right")}.buttonStyle(.plain)
            NavigationLink{StationSecurity113(model:model)}label:{SportQuickLink(title:"حماية الحساب",detail:"بصمة الوجه وإعدادات الحماية",icon:"faceid")}.buttonStyle(.plain)
            NavigationLink{NativeServicesHome(model:model)}label:{SportQuickLink(title:"الأقسام والخدمات",detail:"الخدمات المسموحة لحسابك في مكان واحد",icon:"square.grid.2x2.fill")}.buttonStyle(.plain)
            NativeCard {
                ValueLine(title:"الحساب",value:model.displayName)
                ValueLine(title:"الهاتف",value:textValue(model.person?["phone"]))
                ValueLine(title:"النوع",value:statusLabel(model.role))
                ValueLine(title:"المبلغ المحجوز للشحن",value:amount(wallet["held_jod"]))
            }
            PayrollMeLink147(model:model)
            NativeCard {
                Link("سياسة الخصوصية",destination:URL(string:"https://manage.altartoryev.com/privacy")!)
                Link("الدعم والتواصل",destination:URL(string:"https://manage.altartoryev.com/support")!)
                if model.role == "customer" { NavigationLink{DeleteAccount147(model:model)}label:{Text("طلب حذف حسابي").foregroundStyle(.red)} }
            }
            StationLangButton147().buttonStyle(StationSecondary120())
            Button("تسجيل الخروج",role:.destructive){Task{await model.signOut()}}.buttonStyle(StationSecondary120())
        }
    }
}
@MainActor
private struct OwnerHome: View {
    @ObservedObject var model: StationAppModel
    private var stats: [String: Any] { model.overview["stats"] as? [String: Any] ?? [:] }
    private var cfg: [String: Any] { model.loadControl["config"] as? [String: Any] ?? [:] }
    private var online: Int { model.machines.filter { model.connected(textValue($0["id"])) }.count }
    private var estimate:[String:Any] { model.loadControl["estimate"] as? [String:Any] ?? [:] }
    var body: some View {
        SportDashboard(image:"SportStation",title:"مركز المحطة",subtitle:"مراقبة فورية لأداء المحطة · \(model.displayName)") {
            NavigationLink { PolicyDashboard126(model:model) } label: { SportQuickLink(title:"حدود الشحن والتنبيهات",detail:"الفئات والأمبير وسجل القرارات والأعطال",icon:"slider.horizontal.3") }.buttonStyle(.plain)
            HStack(spacing:8) {
                MetricTile(title:"القدرة الحالية",value:decimal(model.loadMonitor["known_output_kw"]),detail:"kW · خرج الشواحن",icon:"bolt.fill")
                MetricTile(title:"نسبة الحمل",value:"\(decimal(estimate["load_pct"]))%",detail:"تقدير حمل المحول",icon:"chart.bar.fill")
                MetricTile(title:"جلسات نشطة",value:textValue(stats["active"]),detail:"جارية الآن",icon:"square.stack.3d.up.fill")
            }
            HStack(spacing:10) {
                NavigationLink { LoadControlView(model:model) } label: { SportAction(title:"الأحمال والطوارئ",icon:"waveform.path.ecg",compact:true) }.buttonStyle(.plain)
                NavigationLink { SessionList(model:model) } label: { SportAction(title:"الجلسات والفواتير",icon:"doc.text.fill",compact:true) }.buttonStyle(.plain)
            }
            HStack {
                SectionHeading(title:"حالة الماكينات",detail:"\(online) من \(model.machines.count) متصلة")
                NavigationLink { ChargerList(model:model) } label: { Text("عرض الكل").font(.caption.bold()) }
            }
            NativeCard {
                VStack(spacing:0) {
                    ForEach(Array(model.machines.prefix(4).enumerated()),id:\.offset) { index,row in
                        NavigationLink { ChargerControlScreen(model:model,charger:row) } label: { SportMachineRow(model:model,charger:row) }.buttonStyle(.plain)
                        if index < min(3,model.machines.count-1) { Divider() }
                    }
                }
            }
            NavigationLink{ActiveCharging139(model:model)}label:{SportQuickLink(title:"متابعة السيارات",detail:"البطارية والقدرة والأمبير وزر الإيقاف",icon:"bolt.car.fill")}.buttonStyle(.plain)
            HStack(spacing:10) {
                MetricTile(title:"طاقة اليوم",value:decimal(stats["energy_kwh"]),detail:"kWh · طاقة وليست قدرة",icon:"gauge.medium")
                MetricTile(title:"جلسات اليوم",value:textValue(stats["completed"]),detail:"مكتملة",icon:"checkmark.circle.fill")
            }
            NativeCard {
                Label(model.loadMonitor["complete"] as? Bool == true ? "مراقبة الحمل · القراءات مكتملة":"مراقبة الحمل · قراءات ناقصة أو قديمة",systemImage:"waveform.path.ecg")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }.refreshable { await model.refresh() }
    }
}

@MainActor
private struct MachineSummary: View {
    @ObservedObject var model: StationAppModel
    let charger: [String: Any]
    private var id: String { textValue(charger["id"]) }
    private var ports: [[String: Any]] { model.connectors.filter { textValue($0["charger_id"]) == id && (numeric($0["connector_id"]) ?? 0) > 0 } }
    var body: some View {
        NativeCard {
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: "bolt.fill").font(.title3).foregroundStyle(StationStyle.blue).frame(width: 38, height: 38).background(StationStyle.blue.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.chargerName(id)).font(.system(size: 15, weight: .bold))
                    ForEach(Array(ports.enumerated()), id: \.offset) { _, port in
                        Text("فرد \(textValue(port["connector_id"])) · \(statusLabel(port["status"]))").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 2)
                StatusPill(label: model.connected(id) ? "متصل" : "غير متصل", color: model.connected(id) ? StationStyle.green : .orange)
            }
        }
    }
}

@MainActor
private struct ChargerList: View {
    @ObservedObject var model: StationAppModel
    var body: some View {
        ScreenBase("الشواحن والتحكم") {
            Button { Task { await model.readAllConfigurations() } } label: { Label("قراءة إعدادات كل الماكينات المتصلة",systemImage:"arrow.down.doc") }.buttonStyle(StationSecondary120()).disabled(model.busy)
            HeroBanner(title: "ماكينات المحطة", value: "\(model.machines.count) ماكينات", detail: "كل ماكينة وأفرادها وإعداداتها في مكان واحد", accent: StationStyle.blue, icon: "bolt.car.fill")
            ForEach(Array(model.machines.enumerated()), id: \.offset) { _, charger in
                NavigationLink { ChargerControlScreen(model: model, charger: charger) } label: {
                    VStack(spacing: 0) {
                        MachineSummary(model: model, charger: charger)
                        HStack { Text("فتح التحكم والإعدادات"); Spacer(); Image(systemName: "chevron.left") }.font(.caption.weight(.semibold)).foregroundStyle(StationStyle.blue).padding(.horizontal, 15).padding(.vertical, 9)
                    }
                }.buttonStyle(.plain)
            }
        }.refreshable { await model.refresh() }
    }
}

@MainActor
private struct SessionList: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: StationAppModel
    @State private var selection = "active"
    @State private var query = ""
    private var rows: [[String: Any]] {
        model.sessions.filter { row in
            let status = textValue(row["status"])
            let matches = selection == "all" || (selection == "active" ? status == "active" : status != "active")
            let haystack = [textValue(row["id"]), model.chargerName(textValue(row["charger_id"])), textValue(row["customer_name"]), textValue(row["vehicle_plate"])].joined(separator: " ")
            return matches && (query.isEmpty || haystack.localizedCaseInsensitiveContains(query))
        }
    }
    var body: some View {
        ScreenBase("الجلسات والفواتير") {
            Button("رجوع للإدارة") { dismiss() }.font(.caption)
            Picker("عرض الجلسات", selection: $selection) { Text("النشطة").tag("active"); Text("السابقة").tag("past"); Text("الكل").tag("all") }.pickerStyle(.segmented)
            TextField("اسم الزبون أو السيارة أو رقم الجلسة", text: $query).textFieldStyle(.roundedBorder)
            SectionHeading(title: "\(rows.count) جلسة", detail: "آخر 80 جلسة · اسحب للتحديث")
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                if textValue(row["status"]) == "active" { LiveChargingCard139(model:model,session:row) } else { NavigationLink { SessionDetailScreen(model: model, initial: row) } label: { SessionSummary(session: model.enrichedSession(row)) }.buttonStyle(.plain) }
            }
            if rows.isEmpty { NativeCard { Label("لا توجد جلسات مطابقة", systemImage: "tray").foregroundStyle(.secondary) } }
        }.refreshable { await model.refresh() }
    }
}
private struct SessionSummary: View {
    let session: [String: Any]
    private var active: Bool { textValue(session["status"]) == "active" }
    private var telemetry: [String: Any] { session["telemetry"] as? [String: Any] ?? [:] }
    private var bill: [String: Any] { session["billing"] as? [String: Any] ?? [:] }
    var body: some View {
        NativeCard {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(textValue(session["charger_name"] ?? session["charger_id"])).font(.system(size: 15, weight: .bold))
                        Text("جلسة #\(textValue(session["id"])) · فرد \(textValue(session["connector_id"]))").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    StatusPill(label: statusLabel(session["status"]), color: active ? StationStyle.green : StationStyle.blue)
                }
                let person = textValue(validValue(session["customer_name"], session["driver_name"], session["vehicle_plate"]), fallback: "بيانات الزبون غير مسجلة")
                Label(person, systemImage: "car.side").font(.caption).foregroundStyle(.secondary)
                if let policy=session["policy126"] as? [String:Any],lowAlertFresh126(policy,now:Date()) {
                    Label("تيار الشحن منخفض · \(decimal(policyCurrent126(policy))) أمبير",systemImage:"exclamationmark.triangle.fill").font(.caption.bold()).foregroundStyle(.red)
                }
                Divider().opacity(0.4)
                HStack {
                    compactMetric("الطاقة", decimal(validValue(session["delivered_kwh"], session["energy_kwh"]), digits: 2), "kWh")
                    compactMetric(active ? "القدرة" : "المبلغ", active ? decimal((telemetry["power_kw"] as? [String: Any])?["value"]) : decimal(validValue(session["approved_amount"], session["reviewed_amount"], session["amount_jod"]), digits: 3), active ? "kW" : "د.أ")
                    compactMetric(active ? "التكلفة" : "المدة", active ? decimal(bill["amount_jod"], digits: 3) : sessionMinutes(session), active ? "د.أ" : "دقيقة")
                }
                HStack { Text(localDate(session["started_at"])).font(.system(size: 10)).foregroundStyle(.secondary); Spacer(); Label("التفاصيل", systemImage: "chevron.left").font(.system(size: 11, weight: .semibold)).foregroundStyle(StationStyle.blue) }
            }
        }
    }
    private func compactMetric(_ title: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 3) { Text(title).font(.system(size: 10)).foregroundStyle(.secondary); Text(value).font(.system(size: 18, weight: .bold, design: .rounded)).monospacedDigit(); Text(unit).font(.system(size: 9)).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
private struct LoadControlView: View {
    @ObservedObject var model: StationAppModel
    @State private var confirmEnabled: Bool?
    @State private var confirmRestore = false
    private var cfg: [String: Any] { model.loadControl["config"] as? [String: Any] ?? [:] }
    private var estimate: [String: Any] { model.loadControl["estimate"] as? [String: Any] ?? [:] }
    private var runtime: [String: Any] { model.loadControl["runtime"] as? [String: Any] ?? [:] }
    private var enabled: Bool { cfg["enabled"] as? Bool == true }
    private var pct: Double? { numeric(estimate["load_pct"]) }
    private var loadColor: Color { estimate["danger"] as? Bool == true ? .red : estimate["warning"] as? Bool == true ? .orange : StationStyle.green }
    var body: some View {
        ScreenBase("التحكم بالأحمال") {
            HeroBanner(title: enabled ? "التحكم التلقائي مفعّل" : "المراقبة فقط · التحكم متوقف", value: "\(decimal(pct))%", detail: "نسبة الحمل التقديرية على أكثر فاز تحميلًا", accent: loadColor, icon: "shield.lefthalf.filled")
            NativeCard {
                VStack(spacing: 10) {
                    ValueLine(title: "خرج الشواحن", value: "\(decimal(estimate["output_kw"])) kW")
                    ProgressView(value: min(max(pct ?? 0, 0), 100), total: 100).tint(loadColor)
                    HStack { Text("تنبيه \(decimal(cfg["warning_pct"], digits: 0))%"); Spacer(); Text("تدخل \(decimal(cfg["danger_pct"], digits: 0))%") }.font(.system(size: 10)).foregroundStyle(.secondary)
                    ValueLine(title: "حالة دورة التحكم", value: statusLabel(runtime["mode"]))
                }
            }
            SectionHeading(title: "أمبير الفازات · تقديري")
            HStack(spacing: 8) {
                phaseTile("L1"); phaseTile("L2"); phaseTile("L3")
            }
            NativeCard {
                VStack(alignment: .leading, spacing: 3) {
                    Text("إعدادات هذا الموقع").font(.subheadline.bold())
                    ValueLine(title: "قدرة المحول", value: "\(decimal(cfg["transformer_kva"], digits: 0)) kVA")
                    ValueLine(title: "الاحتياط", value: "\(decimal(cfg["aux_amps"], digits: 0)) A · \(textValue(cfg["aux_phase"]))")
                    ValueLine(title: "حد كامل الماكينة وقت الخطر", value: "\(decimal(cfg["cap_kw"], digits: 0)) kW")
                    ValueLine(title: "تخفيض الماكينات المعتمدة", value: cfg["reduce_power"] as? Bool == true ? "مفعّل" : "متوقف")
                    ValueLine(title: "إيقاف آخر جلسة عند استمرار الخطر", value: cfg["stop_latest"] as? Bool == true ? "مفعّل" : "متوقف")
                }
            }
            Button { confirmEnabled = !enabled } label: { Label(enabled ? "إيقاف التحكم التلقائي" : "تشغيل التحكم التلقائي", systemImage: "power").frame(maxWidth: .infinity).padding(9) }.buttonStyle(StationPrimary120()).tint(StationStyle.blue).disabled(model.busy || cfg.isEmpty)
            Button { confirmRestore = true } label: { Label("إعادة الشواحن للوضع الطبيعي", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity).padding(8) }.buttonStyle(StationSecondary120()).disabled(model.busy)
            SectionHeading(title: "اعتماد الماكينات", detail: "قبول الأمر وحده لا يثبت التنفيذ")
            ForEach(Array(list(model.loadControl["devices"]).enumerated()), id: \.offset) { _, device in
                NativeCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Text(textValue(device["display_name"] ?? device["charger_id"])).font(.subheadline.bold()); Spacer(); StatusPill(label: device["approved"] as? Bool == true ? "معتمد" : "غير معتمد", color: device["approved"] as? Bool == true ? StationStyle.green : .orange) }
                        ValueLine(title: "القدرة المسجلة", value: "\(decimal(device["rated_kw"], digits: 0)) kW")
                        if let status = device["command_status"] as? String { ValueLine(title: "نتيجة آخر أمر", value: statusLabel(status)) }
                    }
                }
            }
            Text("الحساب تقديري من خرج الشواحن وإعدادات الموقع. لا يستبدل قياس العداد أو حماية القواطع.").font(.caption2).foregroundStyle(.secondary)
        }.refreshable { await model.refresh() }
        .confirmationDialog("تغيير وضع التحكم؟", isPresented: Binding(get: { confirmEnabled != nil }, set: { if !$0 { confirmEnabled = nil } }), titleVisibility: .visible) {
            Button(confirmEnabled == true ? "تأكيد التفعيل" : "تأكيد الإيقاف", role: .destructive) { let value = confirmEnabled ?? false; confirmEnabled = nil; Task { await model.setAutomaticLoadControl(value) } }
            Button("إلغاء", role: .cancel) { confirmEnabled = nil }
        } message: { Text("سيطبق النظام إعدادات الموقع الحالية. راجع حد القدرة والاعتمادات قبل التفعيل.") }
        .confirmationDialog("استعادة القدرة الطبيعية؟", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("إرسال طلب الاستعادة") { Task { await model.restoreLoadControl() } }; Button("إلغاء", role: .cancel) {}
        } message: { Text("يرسل طلب إزالة حدود هذا النظام؛ تابع ردود الماكينات للتحقق.") }
    }
    private func phaseTile(_ phase: String) -> some View {
        let amps = estimate["phase_amps"] as? [String: Any] ?? [:]
        return MetricTile(title: phase, value: decimal(amps[phase], digits: 0), detail: "A · أمبير", icon: "bolt", tint: StationStyle.blue)
    }
}

@MainActor
private struct PointsManager: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var model: StationAppModel
    @State private var query = ""
    @State private var selected: [String: Any]?
    var body: some View {
        ScreenBase("إدارة النقاط") {
            Button("رجوع للإدارة") { dismiss() }.font(.caption)
            HeroBanner(title: "برنامج المكافآت", value: "نقاط الزبائن", detail: "بحث وإضافة وخصم مع تسجيل السبب", accent: StationStyle.blue, icon: "star.fill")
            HStack {
                TextField("ابحث بالاسم أو الهاتف", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await model.refreshPointsCustomers(query: query) } }
                Button { Task { await model.refreshPointsCustomers(query: query) } } label: { Image(systemName: "magnifyingglass") }
            }
            ForEach(Array(model.pointCustomers.enumerated()), id: \.offset) { _, customer in
                Button { selected = customer; if let id = (customer["id"] as? NSNumber)?.intValue { Task { await model.loadPointCustomer(customerID: id) } } } label: {
                    NativeCard {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(textValue(customer["full_name"])).font(.headline).foregroundStyle(StationStyle.ink)
                                Text(textValue(customer["phone"])).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(decimal(customer["balance"], digits: 2)) نقطة").font(.subheadline.bold()).foregroundStyle(StationStyle.blue)
                        }
                    }
                }.buttonStyle(.plain)
            }
            if model.pointCustomers.isEmpty { Text("ابحث عن زبون لإظهار رصيده وسجل حركاته.").font(.footnote).foregroundStyle(.secondary) }
        }.onAppear { Task { await model.refreshPointsCustomers(query: query) } }
        .sheet(item: Binding(
            get: { selected.map(SelectedCustomer.init) },
            set: { selected = $0?.value }
        )) { selectedCustomer in
            PointsAdjustmentSheet(model: model, customer: selectedCustomer.value)
        }
    }
}

private struct SelectedCustomer: Identifiable {
    let value: [String: Any]
    var id: String { textValue(value["id"]) }
}

@MainActor
private struct PointsAdjustmentSheet: View {
    @ObservedObject var model: StationAppModel
    let customer: [String: Any]
    @Environment(\.dismiss) private var dismiss
    @State private var points = ""
    @State private var reason = ""
    var body: some View {
        NavigationStack {
            Form {
                Section("الزبون") {
                    Text(textValue(customer["full_name"]))
                    Text("الرصيد الحالي: \(textValue(customer["balance"], fallback: "0")) نقطة")
                }
                Section("آخر الحركات") {
                    ForEach(Array(list(model.pointCustomerDetail["ledger"]).prefix(10).enumerated()), id: \.offset) { _, move in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(textValue(move["reason"])).font(.subheadline)
                                Text(textValue(move["at"])).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(decimal(move["points"], digits: 2)).font(.subheadline.bold())
                        }
                    }
                    if list(model.pointCustomerDetail["ledger"]).isEmpty { Text("لا توجد حركات نقاط مسجلة بعد.").font(.footnote).foregroundStyle(.secondary) }
                }
                Section("تعديل النقاط") {
                    TextField("عدد النقاط", text: $points).keyboardType(.decimalPad)
                    TextField("سبب الإضافة أو الخصم", text: $reason, axis: .vertical).lineLimit(2...4)
                    Button("إضافة نقاط") { submit("add") }.disabled(!valid || model.busy)
                    Button("خصم نقاط", role: .destructive) { submit("deduct") }.disabled(!valid || model.busy)
                }
                Section { Text("كل تعديل يُسجّل باسمك مع سبب واضح في سجل التدقيق.").font(.footnote).foregroundStyle(.secondary) }
            }
            .navigationTitle("تعديل النقاط")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { dismiss() } } }
        }
    }
    private var valid: Bool { ((Double(points) ?? 0) > 0) && reason.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 }
    private func submit(_ direction: String) {
        guard let id = (customer["id"] as? NSNumber)?.intValue else { return }
        Task {
            await model.adjustPoints(customerID: id, direction: direction, points: points, reason: reason)
            if model.message?.contains("تمت") == true { dismiss() }
        }
    }
}

@MainActor
private struct StaffHome: View {
    @ObservedObject var model: StationAppModel
    var body: some View {
        SportDashboard(image:"SportStaff",title:"لوحة العمل",subtitle:"أهلًا، \(model.displayName) · خدمة الزبائن في مكان واحد") {
            NavigationLink{StationSecurity113(model:model)}label:{NativeCard{Label("حماية حسابي ببصمة الوجه",systemImage:"faceid")}}.buttonStyle(.plain)
            if ["owner","manager","attendant"].contains(model.role) {
                NavigationLink { PolicyDashboard126(model:model) } label: { SportQuickLink(title:"حدود الشحن والتنبيهات",detail:"متابعة الأمبير وسجل القرارات",icon:"slider.horizontal.3") }.buttonStyle(.plain)
                NavigationLink { StaffMobileRequests113(model:model) } label: { SportQuickLink(title:"طلبات المساعدة والتقييمات",detail:"متابعة الطلبات والرد على الزبائن",icon:"bubble.left.and.bubble.right") }.buttonStyle(.plain)
                NavigationLink { StaffCoupon113(model:model) } label: { SportQuickLink(title:"تسليم كوبون مشروب",detail:"مسح الكوبون وتأكيد استخدامه مرة واحدة",icon:"qrcode.viewfinder") }.buttonStyle(.plain)
            }
            let active = list(model.staff["active"])
            let balances = list(model.staff["balances"])
            HStack(spacing:10) {
                MetricTile(title:"جلسات نشطة",value:"\(active.count)",detail:"الجلسات المسؤولة عنها",icon:"bolt.fill")
                MetricTile(title:"المنافذ",value:"\(list(model.staff["outlets"]).count)",detail:"ضمن صلاحيات حسابك",icon:"powerplug.fill")
            }
            if model.role != "accountant" {
                HStack(spacing:8) {
                    NavigationLink { StaffSessions(model:model) } label: { SportAction(title:"جلسات الشحن",icon:"bolt.fill",compact:true) }.buttonStyle(.plain)
                    NavigationLink { StaffWallets(model:model) } label: { SportAction(title:"أرصدة الزبائن",icon:"wallet.bifold.fill",compact:true) }.buttonStyle(.plain)
                    NavigationLink { StaffQueue(model:model) } label: { SportAction(title:"استدعاء التالي",icon:"person.3.fill",compact:true) }.buttonStyle(.plain)
                }
            }
            NavigationLink { NativeServicesHome(model:model) } label: { SportQuickLink(title:"كل خدمات حسابي",detail:"الأوامر والإجراءات المتاحة لصلاحيتك",icon:"square.grid.2x2.fill") }.buttonStyle(.plain)
            SectionHeading(title:"حساب العمل",detail:"تفاصيل الأرصدة كما في النظام")
            ForEach(Array(balances.enumerated()), id: \.offset) { _, row in
                NativeCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(textValue(row["name"])).font(.headline)
                            Text("شحن سيارات \(amount(row["charged_jod"])) · شحن أرصدة \(amount(row["topped_up_jod"]))").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(amount(row["due_jod"])).font(.subheadline.bold())
                    }
                }
            }
            if active.isEmpty { NativeCard { Text("ما في جلسات نشطة الآن").foregroundStyle(.secondary) } }
            ForEach(Array(active.enumerated()), id: \.offset) { _, row in LiveChargingCard139(model:model,session:row) }
        }
    }
}

@MainActor
private struct AccountantOrders: View {
    @ObservedObject var model: StationAppModel
    var body: some View {
        ScreenBase("الفواتير المكتملة") {
            let summary = model.staffOrders["summary"] as? [String: Any] ?? [:]
            HStack(spacing: 10) {
                MetricTile(title: "عدد الجلسات", value: textValue(summary["total"], fallback: "0"), detail: "ضمن أحدث النتائج", icon: "doc.text.fill", tint: StationStyle.blue)
                MetricTile(title: "الطاقة", value: String(format: "%.1f", (summary["energy_kwh"] as? NSNumber)?.doubleValue ?? 0), detail: "kWh", icon: "bolt.fill", tint: StationStyle.brand)
            }
            HStack(spacing: 10) {
                MetricTile(title: "المبالغ المعتمدة", value: amount(summary["approved_jod"]), detail: "د.أ", icon: "checkmark.seal.fill", tint: StationStyle.brand)
                MetricTile(title: "للمراجعة", value: textValue(summary["unpriced_or_review"], fallback: "0"), detail: "فاتورة", icon: "exclamationmark.circle.fill", tint: StationStyle.orange)
            }
            ForEach(Array(list(model.staffOrders["items"]).enumerated()), id: \.offset) { _, row in
                NativeCard {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("جلسة #\(textValue(row["id"])) · \(textValue(row["customer_name"]))").font(.headline)
                        Text("\(textValue(row["charger_name"])) · الفرد \(textValue(row["connector_id"])) · \(textValue(row["energy_kwh"])) kWh")
                            .font(.caption).foregroundStyle(.secondary)
                        Text("المعتمد: \(amount(row["approved_amount"])) · الحالة: \(textValue(row["payment_status"]))")
                            .font(.subheadline)
                        Text("جودة الفاتورة: \(textValue(row["quality"])) · \(textValue(row["started_at"]))")
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                }
            }
            if list(model.staffOrders["items"]).isEmpty {
                NativeCard { Text("لا توجد فواتير مكتملة للعرض. اسحب للتحديث.").foregroundStyle(.secondary) }
            }
        }
        .refreshable { await model.refresh() }
    }
}

@MainActor
private struct StaffSessions: View {
    @ObservedObject var model: StationAppModel
    var body: some View {
        ScreenBase("الجلسات النشطة") {
            HeroBanner(title:"متابعة الساحة",value:"\(list(model.staff["active"]).count) جلسات",detail:"الطاقة والقدرة والتكلفة وتفاصيل كل جلسة",accent:StationStyle.orange)
            ForEach(Array(list(model.staff["active"]).enumerated()),id:\.offset) { _, row in
                LiveChargingCard139(model:model,session:row)
            }
            if list(model.staff["active"]).isEmpty { NativeCard { Text("ما في جلسات نشطة حاليًا").foregroundStyle(.secondary) } }
        }.refreshable { await model.refresh() }
    }
}

@MainActor
private struct StaffQueue: View {
    @ObservedObject var model: StationAppModel
    private let types = ["GBT", "CCS1", "CCS2", "NACS"]
    var body: some View {
        ScreenBase("إدارة الدور") {
            ForEach(types, id: \.self) { type in
                NativeCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(type).font(.headline)
                            Text("بالانتظار: \(list(model.staffQueue["items"]).filter { textValue($0["type"]) == type && textValue($0["state"]) == "waiting" }.count)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("استدعاء التالي") { Task { await model.callNextQueue(type) } }
                            .buttonStyle(StationPrimary120()).tint(StationStyle.orange)
                    }
                }
            }
            Text("الأدوار الحالية").font(.headline)
            ForEach(Array(list(model.staffQueue["items"]).enumerated()), id: \.offset) { _, item in
                NativeCard {
                    HStack {
                        Text("\(textValue(item["display_number"] ?? item["ticket_number"])) · \(textValue(item["name"]))")
                        Spacer()
                        Text("\(textValue(item["type"])) · \(textValue(item["state"]))").font(.caption)
                    }
                }
            }
        }
    }
}

@MainActor
private struct StaffWallets: View {
    @ObservedObject var model: StationAppModel
    @State private var query = ""
    @State private var selectedWallet: [String: Any]?
    @State private var amountText = ""
    @State private var reference = ""
    var body: some View {
        ScreenBase("شحن أرصدة الزبائن") {
            Button("تحديث قائمة المحافظ") { Task { await model.loadWallets() } }.buttonStyle(StationSecondary120())
            TextField("ابحث عن زبون", text: $query).textFieldStyle(.roundedBorder)
            ForEach(Array(list(model.staffWallets["wallets"]).filter {
                query.isEmpty || textValue($0["full_name"]).localizedCaseInsensitiveContains(query) || textValue($0["phone"]).contains(query)
            }.prefix(100).enumerated()), id: \.offset) { _, wallet in
                Button { selectedWallet = wallet; amountText = ""; reference = "" } label: {
                    NativeCard {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(textValue(wallet["full_name"])).font(.headline).foregroundStyle(StationStyle.ink)
                                Text(textValue(wallet["phone"])).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(amount(wallet["balance_jod"])).foregroundStyle(StationStyle.ink)
                        }
                    }
                }.buttonStyle(.plain)
            }
        }
        .task { await model.loadWallets() }
        .sheet(item: Binding(
            get: { selectedWallet.map(SelectedCustomer.init) },
            set: { selectedWallet = $0?.value }
        )) { selection in
            NavigationStack {
                Form {
                    Section("شحن المحفظة") {
                        Text(textValue(selection.value["full_name"]))
                        TextField("المبلغ المقبوض بالدينار", text: $amountText).keyboardType(.decimalPad)
                        TextField("مرجع الإيصال", text: $reference)
                        Button("تسجيل الشحن") {
                            guard let id = (selection.value["wallet_id"] as? NSNumber)?.intValue else { return }
                            Task {
                                await model.topup(walletID: id, amount: amountText, reference: reference)
                                if model.message?.contains("تم تسجيل") == true { selectedWallet = nil }
                            }
                        }.disabled((Double(amountText) ?? 0) <= 0 || reference.count < 3 || model.busy)
                    }
                    Section {
                        Text("يُسجّل المبلغ على الموظف المستلم وفق صلاحيات حسابك.").font(.footnote).foregroundStyle(.secondary)
                    }
                }.navigationTitle("شحن رصيد زبون")
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق") { selectedWallet = nil } } }
            }
        }
    }
}

@MainActor
private struct StaffShift: View {
    @ObservedObject var model: StationAppModel
    @State private var confirmClose = false
    @State private var reference = "إغلاق الشفت"
    var body: some View {
        ScreenBase("ملخص الشفت") {
            let closures = list(model.shifts["history"])
            ForEach(Array(closures.prefix(20).enumerated()), id: \.offset) { _, row in
                NativeCard {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(textValue(row["reference"], fallback: "إغلاق شفت")).font(.headline)
                        Text("السيارات: \(textValue((row["snapshot"] as? [String: Any])?["period_charged_jod"])) د.أ")
                        Text("أرصدة الزبائن: \(textValue((row["snapshot"] as? [String: Any])?["period_customer_topups_jod"])) د.أ")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Text("الإجمالي للفترة محفوظ في الملخص").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            TextField("مرجع الإغلاق", text: $reference).textFieldStyle(.roundedBorder)
            Button("إغلاق الشفت") { confirmClose = true }.buttonStyle(StationPrimary120()).tint(StationStyle.orange)
                .disabled(model.person?["operator_id"] == nil)
            Text("إغلاق الشفت يحفظ تقرير الفترة ويصفّر عدادات البطاقات اليومية. لا يسجل قبضًا تلقائيًا.")
                .font(.footnote).foregroundStyle(.secondary)
        }.confirmationDialog("تأكيد إغلاق الشفت", isPresented: $confirmClose, titleVisibility: .visible) {
            Button("تأكيد الإغلاق", role: .destructive) {
                if let id = (model.person?["operator_id"] as? NSNumber)?.intValue {
                    Task { await model.closeShift(operatorID: id, reference: reference) }
                }
            }
            Button("إلغاء", role: .cancel) {}
        } message: { Text("تأكد من إنهاء أو تحويل الجلسات النشطة قبل الإغلاق.") }
    }
}


@MainActor
private struct SessionDetailScreen: View {
    @ObservedObject var model: StationAppModel
    let initial: [String: Any]
    @State private var detail: [String: Any] = [:]
    @State private var confirmStop = false
    @State private var preparingInvoice = false
    @State private var sharedInvoice113: NativeShareFile?
    private var row: [String: Any] {
        let current = (model.isCustomer ? mergeSessions(list(model.portal["history"]), updates:list(model.portal["active"])) : mergeSessions(model.sessions, updates:list(model.staff["active"])) ).first { textValue($0["id"]) == textValue(initial["id"]) } ?? initial
        return model.enrichedSession(initial.merging(current){old,new in new is NSNull ? old:new}.merging(detail) { old, new in new is NSNull ? old : new })
    }
    private var active: Bool { textValue(row["status"]) == "active" }
    private var telemetry: [String: Any] { row["telemetry"] as? [String: Any] ?? [:] }
    private var bill: [String: Any] { row["billing"] as? [String: Any] ?? [:] }
    var body: some View {
        ScreenBase(active ? "سيارتك تشحن الآن" : "تفاصيل الفاتورة") {
            HeroBanner(title: textValue(row["charger_name"]), value: "\(decimal(validValue(row["delivered_kwh"], row["energy_kwh"]), digits: 2)) kWh", detail: "جلسة #\(textValue(row["id"])) · الفرد \(textValue(row["connector_id"]))", accent: StationStyle.accent(model.role))
            if active { NativeCard { LiveReadings139(session:row) } }
            HStack(spacing: 10) {
                MetricTile(title: active ? "التكلفة الحالية" : "المبلغ", value: decimal(validValue(bill["amount_jod"], row["approved_amount"], row["reviewed_amount"], row["amount_jod"]), digits: 3), detail: "د.أ", icon: "wallet.bifold", tint: StationStyle.blue)
                MetricTile(title: "مدة الجلسة", value: duration, detail: "دقيقة", icon: "clock", tint: StationStyle.brand)
            }
            NativeCard {
                VStack(spacing: 3) {
                    ValueLine(title: "الزبون", value: textValue(validValue(row["customer_name"], row["driver_name"]), fallback: "غير مسجل"))
                    ValueLine(title: "السيارة", value: textValue(row["vehicle_plate"], fallback: "غير مسجلة"))
                    ValueLine(title: "بدء الجلسة", value: localDate(row["started_at"]))
                    if !active { ValueLine(title: "انتهاء الجلسة", value: localDate(row["stopped_at"])) }
                    ValueLine(title: "الحالة", value: statusLabel(row["status"]))
                    if !active,let reason=row["stop_reason"] as? String,!reason.isEmpty {
                        ValueLine(title:"سبب انتهاء الشحن",value:["EVDisconnected":"تم فصل المركبة","Local":"إيقاف من الشاحن","Remote":"طلب إيقاف عن بُعد","PowerLoss":"انقطاع التغذية","EmergencyStop":"زر إيقاف الطوارئ","Other":"سبب آخر من الشاحن","DeAuthorized":"انتهى تصريح الشحن"][reason] ?? reason)
                    }
                }
            }
            if active { SessionTemperatures(session: row) }
            if active && model.isCustomer {
                SessionTarget113(model:model,sessionID:textValue(row["id"]))
                Button{Task{await model.startLive113(row)}}label:{Label("متابعة على شاشة القفل",systemImage:"lock.rectangle")}.buttonStyle(StationSecondary120())
                Text("تظهر آخر قراءة على شاشة القفل وتُعلَّم كقديمة بعد دقيقة دون تحديث. التحديث المستمر والتطبيق مغلق يحتاج ربط Apple Push.").font(.caption2).foregroundStyle(.secondary)
            }
            if active && model.role != "accountant" {
                LiveStopControl139(model:model,session:row)
            }
            if !active && model.isCustomer {
                NavigationLink { CustomerRequestComposer113(model:model,kind:"rating",initialSessionID:textValue(row["id"])) } label: { Label("قيّم تجربة الشحن",systemImage:"star.bubble") }.buttonStyle(StationSecondary120())
                NavigationLink { CustomerCoupons113(model:model,sessionID:textValue(row["id"])) } label: { Label("العروض وكوبون المشروب لهذه الجلسة",systemImage:"gift") }.buttonStyle(StationSecondary120())
                Button { Task { await printOfficialInvoice() } } label: {
                    HStack(spacing: 10) {
                        if preparingInvoice { ProgressView().tint(.white) }
                        else { Image(systemName: "printer.fill") }
                        Text(preparingInvoice ? "جارٍ تجهيز الفاتورة…" : "عرض وطباعة الفاتورة المروّسة")
                            .fontWeight(.semibold)
                    }.frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(StationPrimary120()).tint(StationStyle.brand)
                .disabled(preparingInvoice || model.busy)
                Button { Task { await shareInvoice113() } } label: { Label("تنزيل ومشاركة الفاتورة PDF",systemImage:"square.and.arrow.up") }.buttonStyle(StationSecondary120()).disabled(preparingInvoice)
                Text("تُجلب النسخة الرسمية من حسابك وتفتح في نافذة الطباعة على الآيفون.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if !active && numeric(validValue(row["approved_amount"], row["reviewed_amount"], row["amount_jod"])) == nil { Text("مبلغ الفاتورة غير متوفر أو يحتاج مراجعة؛ لا يُعرض صفر بديلًا عن القيمة المفقودة.").font(.caption).foregroundStyle(.orange) }
        }
        .task {
            if active || model.designPreview { return }
            do { detail = try await model.api(model.isCustomer ? "/customer/invoices/\(textValue(initial["id"]))" : "/staff/orders/\(textValue(initial["id"]))") as? [String: Any] ?? [:] }
            catch { if let text=stationReadFailure(error) { model.message=text } }
        }
        .refreshable { await model.refresh() }
        .task(id:textValue(initial["id"])) {
            if model.isCustomer && !model.designPreview {
                do{let extra=try await model.api("/customer/mobile/sessions/\(textValue(initial["id"]))/detail") as? [String:Any] ?? [:];detail.merge(extra){old,new in new is NSNull ? old:new}}catch{}
            }
        }
        .sheet(item:$sharedInvoice113) { file in NativeActivitySheet(items:[file.url]) }
        .confirmationDialog("إنهاء الشحن على هذا الفرد؟", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("إرسال طلب الإيقاف", role: .destructive) { if let id = numeric(row["id"]) { Task { await model.stopSession(Int(id)) } } }
            Button("إلغاء", role: .cancel) {}
        } message: { Text("انتظر تأكيد الشاحن وانتهاء الجلسة بعد إرسال الطلب.") }
    }
    @Environment(\.dismiss) private var dismiss
    private var duration: String {
        sessionMinutes(row)
    }
    private func shareInvoice113() async {
        guard let id=numeric(row["id"]) else { return }
        preparingInvoice=true; defer { preparingInvoice=false }
        do {
            let data=try await model.officialInvoicePDF(sessionID:Int(id))
            let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            let url=folder.appendingPathComponent("AlTartory-Invoice-\(Int(id)).pdf")
            try data.write(to:url,options:.atomic)
            sharedInvoice113=NativeShareFile(url:url)
        } catch { if let text=stationReadFailure(error) { model.message=text } }
    }
    private func printOfficialInvoice() async {
        guard let id=numeric(row["id"]) else { model.message="رقم الجلسة غير متوفر"; return }
        preparingInvoice=true
        defer { preparingInvoice=false }
        do {
            let pdf=try await model.officialInvoicePDF(sessionID:Int(id))
            let info=UIPrintInfo(dictionary:nil)
            info.outputType = .general
            info.jobName = "فاتورة الترتوري AT-\(Int(id))"
            let controller=UIPrintInteractionController.shared
            controller.printInfo=info
            controller.printingItem=pdf
            controller.showsNumberOfCopies=true
            controller.present(animated:true)
        } catch {
            if let text=stationReadFailure(error) { model.message=text }
        }
    }
}
private struct SessionTemperatures: View {
    let session: [String: Any]
    private var readings: [[String: Any]] { list((session["temperature97"] as? [String: Any])?["readings"]).filter { numeric($0["value_c"]) != nil } }
    var body: some View {
        if !readings.isEmpty {
            NativeCard {
                VStack(alignment: .leading, spacing: 5) {
                    Label("قراءات الحرارة", systemImage: "thermometer.medium").font(.subheadline.bold())
                    ForEach(Array(readings.enumerated()), id: \.offset) { _, reading in
                        ValueLine(title: textValue(reading["label"]), value: "\(decimal(reading["value_c"])) °C\(reading["stale"] as? Bool == true ? " · قديمة" : "")")
                    }
                    Text("حرارة المخرج ليست بالضرورة حرارة بطارية السيارة.").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
        }
    }
}

@MainActor
private struct ManagementHome: View {
    @ObservedObject var model: StationAppModel
    var body: some View { NativeServicesHome(model:model) }
}
@MainActor
private struct AccountsDirectory: View {
    @ObservedObject var model: StationAppModel
    @State private var rows: [[String: Any]] = []
    @State private var query = ""
    var body: some View {
        ScreenBase("الحسابات والصلاحيات") {
            TextField("الاسم أو الهاتف", text: $query).textFieldStyle(.roundedBorder).onSubmit { Task { await load() } }
            Button("بحث وتحديث") { Task { await load() } }.buttonStyle(StationSecondary120())
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                NavigationLink { NativeAccountActions(model:model,row:row) } label: { NativeCard { HStack { VStack(alignment: .leading, spacing: 5) { Text(textValue(row["full_name"])).font(.subheadline.bold()); Text(textValue(row["phone"])).font(.caption).foregroundStyle(.secondary) }; Spacer(); StatusPill(label: statusLabel(row["role"]), color: row["enabled"] as? Bool == false ? .orange : StationStyle.blue) } } }.buttonStyle(.plain)
            }
            Text("افتح الحساب لتعديل صلاحياته أو تفعيله. يحتفظ الخادم بسجل كل تعديل.").font(.caption).foregroundStyle(.secondary)
        }.task { await load() }
    }
    @Environment(\.dismiss) private var dismiss
    private func load() async {
        do { rows = try await model.api("/staff/accounts?q=\(query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") as? [[String: Any]] ?? [] }
        catch { if let text=stationReadFailure(error) { model.message=text } }
    }
}
@MainActor
private struct NativeAuditScreen: View {
    @ObservedObject var model: StationAppModel
    @State private var rows: [[String: Any]] = []
    var body: some View {
        ScreenBase("سجل تدقيق الإدارة") {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                NativeCard { VStack(alignment: .leading, spacing: 5) { Text(textValue(row["action"])).font(.subheadline.bold()); ValueLine(title: "نفّذه", value: textValue(row["actor"])); ValueLine(title: "الوقت", value: localDate(row["at"] ?? row["created_at"])) } }
            }
            if rows.isEmpty { NativeCard { Text("لا توجد إجراءات للعرض").foregroundStyle(.secondary) } }
        }.task { do { rows = try await model.api("/api/audit") as? [[String: Any]] ?? [] } catch { if let text=stationReadFailure(error) { model.message=text } } }
    }
    @Environment(\.dismiss) private var dismiss
}

private struct PendingNativeCommand: Identifiable {
    let id = UUID(); let title: String; let suffix: String; let payload: [String: Any]
}
@MainActor
private struct ChargerControlScreen: View {
    @ObservedObject var model: StationAppModel
    let charger: [String: Any]
    @State private var selectedSetting: SelectedCustomer?
    @State private var settingQuery = ""
    @State private var pending: PendingNativeCommand?
    @State private var startPort: Int?
    @State private var idTag = ""
    @State private var confirmStart = false
    @Environment(\.dismiss) private var dismiss
    private var id: String { textValue(charger["id"]) }
    private var ports: [[String: Any]] { model.connectors.filter { textValue($0["charger_id"]) == id && (numeric($0["connector_id"]) ?? 0) > 0 } }
    private var active: [[String: Any]] { model.sessions.filter { textValue($0["charger_id"]) == id && textValue($0["status"]) == "active" } }
    private var commands: [[String: Any]] { list(model.controlState["commands"]).filter { textValue($0["charger_id"]) == id } }
    private var settings: [[String: Any]] {
        let result = commands.first { textValue($0["action"]) == "get_configuration" && textValue($0["status"]) == "accepted" }?["result"] as? [String: Any] ?? [:]
        return list(result["configuration_key"]).filter { settingQuery.isEmpty || textValue($0["key"]).localizedCaseInsensitiveContains(settingQuery) }
    }
    var body: some View {
        ScreenBase(model.chargerName(id)) {
            Button("رجوع للشواحن") { dismiss() }.font(.caption)
            MachineSummary(model: model, charger: charger)
            SectionHeading(title: "تحكم الأفراد")
            ForEach(Array(ports.enumerated()), id: \.offset) { _, port in portControls(port) }
            DisclosureGroup("إعدادات الماكينة") {
                VStack(spacing: 10) {
                    Button("قراءة كل إعدادات هذه الماكينة") { Task { await model.readConfiguration(id) } }.buttonStyle(StationPrimary120()).disabled(!model.connected(id))
                    Button("تحديث الردود") { Task { await model.refreshControl() } }.buttonStyle(StationSecondary120())
                    TextField("ابحث باسم الإعداد", text: $settingQuery).textFieldStyle(.roundedBorder)
                    if settings.isEmpty { Text("اقرأ الإعدادات وانتظر رد الماكينة، ثم حدّث الردود.").font(.caption).foregroundStyle(.secondary) }
                    ForEach(Array(settings.enumerated()), id: \.offset) { _, item in
                        NativeCard {
                            VStack(alignment: .leading, spacing: 7) {
                                Text(textValue(item["key"])).font(.system(size: 12, weight: .semibold, design: .monospaced)).textSelection(.enabled)
                                Text(item["redacted"] as? Bool == true ? "محجوبة" : textValue(item["value"])).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                                if item["readonly"] as? Bool == false && item["redacted"] as? Bool != true && textValue(item["value"]) != "[hidden]" {
                                    Button("تعديل الإعداد") { selectedSetting = SelectedCustomer(value: item) }.font(.caption).disabled(!active.isEmpty)
                                }
                            }
                        }
                    }
                }.padding(.top, 10)
            }.font(.subheadline.bold())
            DisclosureGroup("الصيانة وإعادة التشغيل") {
                VStack(spacing: 10) {
                    Button("إخراج الماكينة للصيانة") { pending = PendingNativeCommand(title: "إخراج الماكينة للصيانة", suffix: "availability", payload: ["connector_id":0,"operative":false]) }.disabled(!active.isEmpty)
                    Button("إعادة الماكينة للخدمة") { pending = PendingNativeCommand(title: "إعادة الماكينة للخدمة", suffix: "availability", payload: ["connector_id":0,"operative":true]) }
                    Button("إعادة تشغيل برمجية", role: .destructive) { pending = PendingNativeCommand(title: "إعادة تشغيل الماكينة", suffix: "reset", payload: ["confirmed":true]) }.disabled(!active.isEmpty)
                }.buttonStyle(StationSecondary120()).padding(.top, 10).disabled(!model.connected(id))
            }.font(.subheadline.bold())
            SectionHeading(title: "سجل أوامر الماكينة")
            ForEach(Array(commands.prefix(10).enumerated()), id: \.offset) { _, command in
                NativeCard { VStack(alignment: .leading, spacing: 4) { ValueLine(title: commandName(textValue(command["action"])), value: statusLabel(command["status"])); Text(localDate(command["created_at"])).font(.caption2).foregroundStyle(.secondary); if let detail = command["detail"] as? String { Text(detail).font(.caption2).foregroundStyle(.secondary) } } }
            }
            Text("قبول الأمر لا يؤكد تطبيقه فعليًا. تابع حالة الفرد والقراءات بعد التنفيذ.").font(.caption2).foregroundStyle(.secondary)
        }
        .task { await model.refreshControl() }
        .sheet(item: $selectedSetting) { selection in ConfigurationEditSheet(model: model, charger: id, setting: selection.value) }
        .confirmationDialog(pending?.title ?? "تأكيد الأمر", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), titleVisibility: .visible) {
            Button("تأكيد الإرسال", role: .destructive) { let command = pending; pending = nil; if let command { Task { await send(command) } } }
            Button("إلغاء", role: .cancel) { pending = nil }
        } message: { Text("سيُرسل الأمر إلى \(model.chargerName(id)).") }
        .sheet(isPresented: Binding(get: { startPort != nil }, set: { if !$0 { startPort = nil } })) {
            NavigationStack {
                Form {
                    Section("طلب بدء الشحن") { Text("\(model.chargerName(id)) · فرد \(startPort ?? 0)"); TextField("معرّف بطاقة مسجلة", text: $idTag).textInputAutocapitalization(.never); Button("متابعة") { confirmStart = true }.disabled(idTag.isEmpty || idTag.count > 20) }
                }.navigationTitle("بدء جلسة").toolbar { ToolbarItem(placement: .cancellationAction) { Button("إلغاء") { startPort = nil } } }
                .confirmationDialog("بدء الشحن بهذه البطاقة؟", isPresented: $confirmStart, titleVisibility: .visible) {
                    Button("تأكيد طلب البدء") { let port = startPort ?? 0; startPort = nil; Task { await send(PendingNativeCommand(title:"بدء الشحن",suffix:"start",payload:["connector_id":port,"id_tag":idTag])) } }
                    Button("إلغاء", role: .cancel) {}
                }
            }
        }
    }
    private func portControls(_ port: [String: Any]) -> some View {
        let number = Int(numeric(port["connector_id"]) ?? 0)
        let sessions = active.filter { Int(numeric($0["connector_id"]) ?? 0) == number }
        return NativeCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack { Text("الفرد \(number)").font(.subheadline.bold()); Spacer(); StatusPill(label: statusLabel(port["status"])) }
                if let session = sessions.first {
                    NavigationLink { SessionDetailScreen(model:model,initial:session) } label: { Text("عرض جلسة #\(textValue(session["id"]))").font(.caption) }
                    if sessions.count == 1 { Button("طلب إيقاف الشحن", role: .destructive) { pending = PendingNativeCommand(title:"إيقاف الجلسة #\(textValue(session["id"]))",suffix:"stop",payload:["transaction_id":session["id"] ?? 0]) }.buttonStyle(StationSecondary120()) }
                } else {
                    Button("بدء شحن") { idTag = ""; startPort = number }.buttonStyle(StationPrimary120()).disabled(!["Available","Preparing"].contains(textValue(port["status"])))
                    Button("فتح قفل الكابل") { pending = PendingNativeCommand(title:"فتح قفل الفرد \(number)",suffix:"unlock",payload:["connector_id":number]) }.buttonStyle(StationSecondary120())
                }
            }.disabled(!model.connected(id))
        }
    }
    private func send(_ command: PendingNativeCommand) async {
        var body = command.payload; body["command_id"] = UUID().uuidString.lowercased()
        do { _ = try await model.api("/api/control/\(id)/\(command.suffix)", method:"POST",body:body); model.message = "أُرسل الطلب. تابع سجل أوامر الماكينة وحالتها."; await model.refreshControl() }
        catch { model.message = stationWriteFailure(error) }
    }
}
private func commandName(_ key: String) -> String { ["start":"بدء الشحن","stop":"إيقاف الشحن","get_configuration":"قراءة الإعدادات","set_configuration":"تعديل إعداد","reset":"إعادة تشغيل","availability":"إتاحة وصيانة","unlock_connector":"فتح القفل","lm_set":"تحديد القدرة","lm_clear":"استعادة القدرة"][key] ?? key }
@MainActor
private struct ConfigurationEditSheet: View {
    @ObservedObject var model: StationAppModel
    let charger: String; let setting: [String: Any]
    @State private var value = ""
    @State private var confirm = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            Form {
                Section("تعديل الإعداد") { Text(textValue(setting["key"])).font(.subheadline.bold()); TextField("القيمة الجديدة", text: $value); Button("متابعة") { confirm = true }.disabled(value.isEmpty) }
                Section { Text("يمنع الخادم تعديل الإعدادات أثناء وجود جلسة شحن. أعد القراءة بعد التعديل للتحقق.").font(.caption) }
            }.navigationTitle("إعداد الماكينة").toolbar { ToolbarItem(placement:.cancellationAction) { Button("إغلاق") { dismiss() } } }
            .onAppear { value = textValue(setting["value"], fallback: "") }
            .confirmationDialog("تأكيد تعديل الإعداد؟", isPresented: $confirm, titleVisibility: .visible) {
                Button("تأكيد الإرسال") { Task { await model.saveConfiguration(charger,key:textValue(setting["key"]),value:value); dismiss() } }; Button("إلغاء",role:.cancel) {}
            }
        }
    }
}

#if DEBUG
// Deterministic fixtures for simulator design review only. The Release IPA excludes this code.
@MainActor
private extension StationAppModel {
    func installDesignFixture(_ route: String) {
        designPreview = true
        restoringSession = false
        let previewRole = route.hasPrefix("customer") ? "customer" : route.hasPrefix("staff") ? "attendant" : "owner"
        person = ["role":previewRole,"full_name":"حساب معاينة التصميم","operator_id":1]
        let now = ISO8601DateFormatter().string(from: Date())
        let start = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-1320))
        equipment = machineOrder.map { ["id":$0,"display_name":machineNames[$0] ?? "","recent_contact":true] }
        connectors = machineOrder.flatMap { id in (1...2).map { port in ["charger_id":id,"connector_id":port,"status":id == machineOrder[0] && port == 1 ? "Charging" : "Available","type":"GBT"] as [String:Any] } }
        controlState = ["connections":machineOrder.map { ["id":$0,"connected":true] },"commands":[]]
        let live: [String:Any] = ["id":2198,"status":"active","charger_id":machineOrder[0],"charger_name":"أسود داخلي","connector_id":1,"customer_name":"زبون تجريبي","vehicle_plate":"12-34567","started_at":start,"elapsed_seconds":1320,"delivered_kwh":18.42,"telemetry":["soc_percent":["value":63,"stale":false],"power_kw":["value":27.2,"stale":false],"current_a":["value":133,"stale":false],"voltage_v":["value":382,"stale":false],"energy_wh":["sampled_at":now,"stale":false]],"billing":["amount_jod":3.50,"through":now],"temperature97":["readings":[["label":"حرارة جسم الماكينة","location":"Body","value_c":24,"stale":false]]]]
        sessions = [live,["id":2197,"status":"completed","charger_id":machineOrder[7],"connector_id":2,"customer_name":"زبون تجريبي","vehicle_plate":"12-76543","energy_kwh":21.06,"approved_amount":4.002,"amount_jod":4.002,"duration_minutes":31,"started_at":start,"stopped_at":now]]
        overview = ["stats":["active":3,"completed":202,"energy_kwh":3538.7,"needs_review":0]]
        loadMonitor = ["known_output_kw":108.6,"active_count":3,"fresh_count":3,"complete":true]
        loadControl = ["revision":1,"config":["enabled":false,"transformer_kva":1000,"aux_amps":100,"aux_phase":"L1","cap_kw":120,"warning_pct":70,"danger_pct":80,"reduce_power":true,"stop_latest":false],"runtime":["mode":"off"],"estimate":["load_pct":18.7,"output_kw":108.6,"phase_amps":["L1":270.2,"L2":170.2,"L3":170.2],"danger":false,"warning":false],"devices":machineOrder.map { ["charger_id":$0,"display_name":machineNames[$0] ?? "","rated_kw":180,"approved":$0 == machineOrder[0],"command_status":"accepted"] }]
        pointCustomers = [["id":1,"full_name":"محمد · حساب تجريبي","phone":"+96279•••••••","balance":179.16],["id":2,"full_name":"أحمد · حساب تجريبي","phone":"+96278•••••••","balance":55.86]]
        portal = ["active":[live],"history":[sessions[1]],"vehicles":[["id":1,"plate_number":"12-34567","vehicle_type":"سيارة تجريبية"]],"wallets":[["available_jod":5.084,"balance_jod":5.084,"held_jod":0]],"station":["address":"عمّان · معاينة بيانات تجريبية"]]
        portal["chargers"] = connectors.map { row -> [String:Any] in
            var port = row; port["display_name"] = machineNames[textValue(row["charger_id"])] ?? "ماكينة تجريبية"; port["rated_kw"] = 150; return port
        }
        points = ["balance":179.16,"available":179.16,"held":0,"ledger":[],"rewards":[]]
        staff = ["active":[live],"balances":[["name":"موظف تجريبي","charged_jod":50,"topped_up_jod":10,"due_jod":60]],"outlets":connectors]
        staffWallets = ["wallets":[["wallet_id":1,"full_name":"زبون تجريبي","phone":"+96279•••••••","balance_jod":5.084]]]
        queueSummary=["groups":["GBT":["available":4,"waiting":2],"CCS1":["available":1,"waiting":0],"CCS2":["available":2,"waiting":0],"NACS":["available":1,"waiting":0]]]
        notices=[StationNotice(id:"preview-1",kind:"sessions",title:"انتهت جلسة الشحن",body:"جلسة #2197 · فاتورتك جاهزة للاطلاع",target:"session",recordID:"2197",date:Date()),StationNotice(id:"preview-2",kind:"points",title:"إضافة نقاط",body:"نقاط من جلسة شحن · 40.02 نقطة",target:"points",date:Date().addingTimeInterval(-300),read:true)]
        if route=="customer-home"{portal["active"]=[]}
        lastRefreshed = Date()
    }
}
@MainActor
private struct DesignPreviewRoute: View {
    @ObservedObject var model: StationAppModel
    @State private var tab: Int
    private var route: String { ProcessInfo.processInfo.environment["TARTORY_DESIGN_SCREEN"] ?? "owner-home" }
    init(model: StationAppModel) {
        self.model = model
        let route = ProcessInfo.processInfo.environment["TARTORY_DESIGN_SCREEN"] ?? "owner-home"
        let values = ["owner-services":3,"owner-finance-services":3,"owner-fleet-services":3,"owner-settings-form":3,"owner-home":0,"owner-chargers":1,"owner-load":2,"owner-management":3,"owner-points":3,"owner-sessions":3,"customer-home":0,"customer-session":1,"customer-account":4,"staff-home":0,"staff-wallets":3]
        _tab = State(initialValue: values[route] ?? 0)
    }
    var body: some View {
        Group {
            if route == "auth-login" { SignInView(model: model) }
            else if route == "auth-register" { RegistrationView(model: model, onRegistered: { _ in }) }
            else if route == "customer-home" || route == "customer-home-active" { CustomerTabs(model:model) }
            else if route == "customer-notifications" { NavigationStack { StationInbox(model:model) } }
            else if route == "customer-notice-settings" { NavigationStack { StationNoticeSettings(model:model) } }
            else if route == "customer-queue" { NavigationStack { CustomerQueue(model:model) } }
            else if route == "customer-wallet" { NavigationStack { CustomerWallet113(model:model) } }
            else if route == "customer-help" { NavigationStack { CustomerHelp113(model:model) } }
            else if route == "customer-manual" { NavigationStack { ManualCharge113(model:model) } }
            else if route == "customer-security" { NavigationStack { StationSecurity113(model:model) } }
            else if route == "customer-services" { NavigationStack { CustomerServices113(model:model) } }
            else if route == "customer-statement" { NavigationStack { CustomerSessionHistory113(model:model) } }
            else if route == "customer-rescue" { NavigationStack { CustomerServices113(model:model) } }
            else if route == "customer-coupons" { NavigationStack { CustomerCoupons113(model:model) } }
            else if route == "owner-live139" { NavigationStack { ActiveCharging139(model:model) } }
            else if route == "customer-live139" || route == "staff-live139" { NavigationStack { ScreenBase("الشحن المباشر") { LiveChargingCard139(model:model,session:model.sessions[0]) } } }
            else if route == "owner-navigation128" { OwnerTabs(model:model) }
            else if route == "owner-operations128" { NavigationStack { NavigationSection128(model:model,section:.operations) } }
            else if route == "owner-customers128" { NavigationStack { NavigationSection128(model:model,section:.customers) } }
            else if route == "owner-finance128" { NavigationStack { NavigationSection128(model:model,section:.finance) } }
            else if route == "customer-benefits128" { NavigationStack { CustomerBenefits128(model:model) } }
            else if route == "owner-vehicles" { NavigationStack { VehicleRegistry116(model:model) } }
            else if route == "owner-policy126" { NavigationStack { PolicyDashboard126(model:model) } }
            else if route == "owner-policy-settings126" { NavigationStack { PolicySettings126(model:model) } }
            else if route == "owner-policy-decisions126" { NavigationStack { PolicyDecisions126(model:model) } }
            else if route == "owner-policy-faults126" { NavigationStack { PolicyFaults126(model:model) } }
            else if route == "staff-requests" { NavigationStack { StaffMobileRequests113(model:model) } }
            else if route == "customer-invoice" { NavigationStack { SessionDetailScreen(model:model,initial:model.sessions[1]) } }
            else if route == "customer-invoice-pdf-proof" { InvoiceRenderProof122() }
            else if route.hasPrefix("customer-fleet-") { NavigationStack { FleetInvoices120(model:model) } }
            else { previewContent }
        }
    }
    private var previewContent: some View {
        VStack(spacing: 0) {
            AppTopBar(model: model)
            Text("معاينة التصميم · بيانات تجريبية · الأوامر معطّلة").font(.system(size:10)).foregroundStyle(.secondary).padding(5)
            if model.isOwner { ownerTabs }
            else if model.isCustomer { customerTabs }
            else { staffTabs }
        }
    }
    private var ownerTabs: some View {
        TabView(selection: $tab) {
            NavigationStack { OwnerHome(model: model) }.tabItem { Label("المراقبة",systemImage:"square.grid.2x2.fill") }.tag(0)
            NavigationStack { ChargerList(model: model) }.tabItem { Label("الشواحن",systemImage:"bolt.fill") }.tag(1)
            NavigationStack { LoadControlView(model: model) }.tabItem { Label("التحكم",systemImage:"waveform.path.ecg") }.tag(2)
            NavigationStack {
                if route == "owner-settings-form", let op=nativeServiceCatalog.first(where: { $0.id == "load_api96.configure" }) { NativeServiceScreen(model:model,service:op) }
                else if route == "owner-services" { NativeServicesHome(model:model) }
                else if route == "owner-finance-services" { NativeServiceGroup(model:model,group:"المحافظ والأرصدة") }
                else if route == "owner-fleet-services" { NativeServiceGroup(model:model,group:"الشركات والأساطيل") }
                else if route == "owner-points" { PointsManager(model:model) }
                else if route == "owner-sessions" { SessionList(model:model) }
                else { ManagementHome(model:model) }
            }.tabItem { Label("الإدارة",systemImage:"line.3.horizontal") }.tag(3)
        }
    }
    private var customerTabs: some View {
        TabView(selection: $tab) {
            NavigationStack { CustomerHome(model:model) }.tabItem { Label("الرئيسية",systemImage:"house.fill") }.tag(0)
            NavigationStack { SessionDetailScreen(model:model,initial:model.sessions[0]) }.tabItem { Label("جلساتي",systemImage:"bolt.fill") }.tag(1)
            NavigationStack { CustomerPoints(model:model) }.tabItem { Label("نقاطي",systemImage:"star.fill") }.tag(2)
            NavigationStack { CustomerQueue(model:model) }.tabItem { Label("الدور",systemImage:"person.3.fill") }.tag(3)
            NavigationStack { CustomerAccount(model:model) }.tabItem { Label("حسابي",systemImage:"person.crop.circle.fill") }.tag(4)
        }
    }
    private var staffTabs: some View {
        TabView(selection: $tab) {
            NavigationStack { StaffHome(model:model) }.tabItem { Label("الرئيسية",systemImage:"gauge.with.dots.needle.67percent") }.tag(0)
            NavigationStack { StaffSessions(model:model) }.tabItem { Label("الجلسات",systemImage:"bolt.fill") }.tag(1)
            NavigationStack { StaffQueue(model:model) }.tabItem { Label("الدور",systemImage:"person.3.fill") }.tag(2)
            NavigationStack { StaffWallets(model:model) }.tabItem { Label("أرصدة الزبائن",systemImage:"wallet.bifold.fill") }.tag(3)
            NavigationStack { StaffShift(model:model) }.tabItem { Label("الشفت",systemImage:"clock.fill") }.tag(4)
        }
    }
}
#endif


// Native screens for the station's existing business services. Every write is
// explicit, confirmed and sent through the same authenticated server API.
private struct NativeField: Decodable, Identifiable {
    var name: String
    var label: String
    var kind: String
    var required: Bool
    var nullable: Bool?
    var location: String?
    var choices: [String]?
    var children: [NativeField]?
    var initial: NativeScalar?
    var ge: Double?
    var gt: Double?
    var le: Double?
    var lt: Double?
    var min_length: Int?
    var max_length: Int?
    var pattern: String?
    var id: String { name }
}
private struct NativeScalar: Decodable {
    let text: String
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { text = "" }
        else if let b = try? c.decode(Bool.self) { text = b ? "true" : "false" }
        else if let i = try? c.decode(Int.self) { text = String(i) }
        else if let s = try? c.decode(String.self) { text = s }
        else { text = String(try c.decode(Double.self)) }
    }
}
private struct NativeService: Decodable, Identifiable {
    let id: String
    let title: String
    let group: String
    let path: String
    let method: String
    let roles: [String]
    let parameters: [NativeField]
    let fields: [NativeField]
    let file: Bool
    var isWrite: Bool { method != "GET" }
}
private let serviceGroupOrder = ["الحسابات وطلبات البيانات", "المحافظ والأرصدة", "السيارات والشواصي", "الشركات والأساطيل", "الجلسات والتقارير والفواتير", "الموظفون والبطاقات والشفتات", "الدور", "الحجوزات", "النقاط والعروض", "الأحمال والطوارئ", "الماكينات والمنافذ", "الصيانة والأعطال", "الإعلانات والخدمات", "إعدادات المحطة والسجلات"]
// These customer endpoints power dedicated native screens. Showing them again
// as raw services exposes implementation details and creates duplicate actions.
private let customerHiddenServiceIDs: Set<String> = [
    "accounting_api.portal",
    "accounting_api.customer_invoice",
    "enterprise_api.customer_invoice_print",
    "qr_api.stop",
    "qr_api.status",
    "queue22.public",
    "enterprise_api.booking_capacity",
    "loyalty25.points",
    "loyalty25.request_reward"
]
private func nativeServiceVisible(_ service: NativeService, role: String) -> Bool {
    guard service.roles.contains(role) else { return false }
    if ["customer", "customer_vip"].contains(role) { return !customerHiddenServiceIDs.contains(service.id) }
    return true
}
private func serviceIcon(_ group: String) -> String {
    switch group {
    case "الحسابات وطلبات البيانات": return "person.crop.circle.badge.checkmark"
    case "المحافظ والأرصدة": return "wallet.bifold.fill"
    case "السيارات والشواصي": return "car.fill"
    case "الشركات والأساطيل": return "building.2.fill"
    case "الجلسات والتقارير والفواتير": return "doc.text.fill"
    case "الموظفون والبطاقات والشفتات": return "person.2.fill"
    case "الدور": return "person.3.sequence.fill"
    case "الحجوزات": return "calendar"
    case "النقاط والعروض": return "star.fill"
    case "الأحمال والطوارئ": return "waveform.path.ecg"
    case "الماكينات والمنافذ": return "bolt.fill"
    case "الصيانة والأعطال": return "wrench.and.screwdriver.fill"
    case "الإعلانات والخدمات": return "megaphone.fill"
    default: return "gearshape.fill"
    }
}
private func nativeChoice(_ text: String) -> String {
    let names = ["true":"نعم", "false":"لا", "add":"إضافة", "deduct":"خصم", "driver":"سائق", "manager":"مدير", "customer":"زبون", "customer_vip":"زبون مميز", "owner":"مالك", "accountant":"محاسب", "attendant":"موظف ساحة", "low":"منخفضة", "normal":"عادية", "high":"عالية", "open":"مفتوحة", "in_progress":"قيد المتابعة", "done":"منجزة", "no_show":"لم يحضر", "complaint":"شكوى", "suggestion":"اقتراح", "other":"أخرى", "card":"بطاقة", "operator":"موظف", "employee_credit":"ذمة موظف", "customer_prepaid":"رصيد زبون", "prepaid":"مدفوع من المحفظة", "employee_due":"ذمة موظف", "review":"للمراجعة", "unconfirmed":"غير مؤكد", "ALL":"نفس الأمبير على كل فاز", "monitor":"المراقبة", "new":"جديدة", "resolved":"تم الحل", "approved":"معتمد", "rejected":"مرفوض", "confirmed":"مؤكد", "completed":"مكتمل", "cancelled":"ملغي", "pending":"بانتظار المراجعة"]
    return names[text] ?? statusLabel(text)
}
private func nativeDigits(_ text: String) -> String {
    var result = ""
    for c in text {
        if let n = c.wholeNumberValue { result += String(n) }
        else if c == "٫" || c == "," { result += "." }
        else { result.append(c) }
    }
    return result
}

@MainActor
private final class NativeForm: ObservableObject {
    @Published var values: [String: String] = [:]
    @Published var counts: [String: Int] = [:]
    @Published var selectionLabels: [String: String] = [:]
    var requestLocked = false
    var lockedPayload: [String: Any]?
    var lockedPath: String?

    func initialize(_ fields: [NativeField], prefix: String = "", seed: [String: Any] = [:], body: Bool = false) {
        for f in fields {
            let key = prefix + f.name
            if f.kind == "array" {
                let rows = seed[f.name] as? [Any] ?? []
                counts[key] = rows.count
                for (i, value) in rows.enumerated() {
                    guard let child = f.children?.first else { continue }
                    if child.kind == "object" { initialize(child.children ?? [], prefix: "\(key).\(i).", seed: value as? [String: Any] ?? [:], body: body) }
                    else { values["\(key).\(i).item"] = textValue(value, fallback: "") }
                }
                continue
            }
            if f.kind == "object" { initialize(f.children ?? [], prefix: key + ".", seed: seed[f.name] as? [String: Any] ?? [:], body: body); continue }
            if body && f.kind == "uuid" { values[key] = UUID().uuidString.lowercased(); continue }
            if ["confirmed", "physically_verified", "exclusive_control", "verified_manually", "verified_vehicle", "allow_transfer", "auto_handover"].contains(f.name) { values[key]="false"; continue }
            let candidate: Any? = seed[f.name] ?? (f.name == "expected_version" ? seed["version"] : nil)
            if let b = candidate as? Bool, f.kind == "bool" { values[key] = b ? "true" : "false" }
            else if let candidate, !(candidate is NSNull) { values[key] = textValue(candidate, fallback: "") }
            else if f.name.hasPrefix("verified_") || ["confirmed", "exclusive_control", "physically_verified", "allow_transfer", "auto_handover"].contains(f.name) { values[key] = "false" }
            else if let initial = f.initial { values[key] = initial.text }
            else if f.kind == "bool" { values[key] = "false" }
            else { values[key] = "" }
        }
    }
    func binding(_ key: String) -> Binding<String> { Binding(get: { self.values[key] ?? "" }, set: { self.values[key] = $0 }) }
    func boolean(_ key: String) -> Binding<Bool> { Binding(get: { self.values[key] == "true" }, set: { self.values[key] = $0 ? "true" : "false" }) }

    func payload(_ fields: [NativeField], prefix: String = "") throws -> [String: Any] {
        var result: [String: Any] = [:]
        for f in fields {
            let key = prefix + f.name
            if f.kind == "array" {
                let count = counts[key] ?? 0
                if let min = f.min_length, count < min { throw StationAPIError.message("\(f.label): أضف \(min) بنود على الأقل") }
                guard count > 0 || f.required else { continue }
                guard let child = f.children?.first else { continue }
                var array: [Any] = []
                for i in 0..<count {
                    let rowPrefix = "\(key).\(i)."
                    if child.kind == "object" { array.append(try payload(child.children ?? [], prefix: rowPrefix)) }
                    else if let value = try payload([child], prefix: rowPrefix)["item"] { array.append(value) }
                }
                result[f.name] = array; continue
            }
            if f.kind == "object" { result[f.name] = try payload(f.children ?? [], prefix: key + "."); continue }
            let entered = values[key] ?? ""
            let isPassword = f.name.contains("password") || f.name == "confirmation"
            let raw = isPassword ? entered : entered.trimmingCharacters(in: .whitespacesAndNewlines)
            if raw.isEmpty {
                if f.required { throw StationAPIError.message("أكمل حقل \(f.label)") }
                // Missing optional fields remain absent, allowing server defaults.
                continue
            }
            if f.kind == "bool" { result[f.name] = raw == "true"; continue }
            if ["integer", "number", "decimal"].contains(f.kind) {
                let digits = nativeDigits(raw)
                guard let n = Double(digits), n.isFinite else { throw StationAPIError.message("\(f.label): أدخل رقمًا صحيحًا") }
                if let lo=f.ge, n<lo { throw StationAPIError.message("\(f.label): الحد الأدنى \(lo)") }
                if let lo=f.gt, n<=lo { throw StationAPIError.message("\(f.label): يجب أن تزيد القيمة عن \(lo)") }
                if let hi=f.le, n>hi { throw StationAPIError.message("\(f.label): الحد الأعلى \(hi)") }
                if let hi=f.lt, n>=hi { throw StationAPIError.message("\(f.label): يجب أن تقل القيمة عن \(hi)") }
                if f.kind == "integer" {
                    guard let int = Int(digits) else { throw StationAPIError.message("\(f.label): أدخل عددًا صحيحًا") }
                    result[f.name] = int
                } else if f.kind == "decimal" { result[f.name] = digits }
                else { result[f.name] = n }
            } else {
                if let min = f.min_length, raw.count < min { throw StationAPIError.message("\(f.label): أدخل \(min) أحرف على الأقل") }
                if let max = f.max_length, raw.count > max { throw StationAPIError.message("\(f.label): الحد الأعلى \(max) حرف") }
                if f.kind == "choice", let choices=f.choices, !choices.contains(raw) { throw StationAPIError.message("اختر قيمة صالحة لحقل \(f.label)") }
                if f.kind == "uuid", UUID(uuidString: raw) == nil { throw StationAPIError.message("رقم السجل غير صالح؛ افتح السجل من القائمة") }
                result[f.name] = f.name.hasSuffix("_jod") ? nativeDigits(raw) : raw
            }
        }
        return result
    }
}

@MainActor
private struct NativeServicesHome: View {
    @ObservedObject var model: StationAppModel
    @State private var query = ""
    private var services: [NativeService] { nativeServiceCatalog.filter { model.serviceVisible($0) } }
    var body: some View {
        ScreenBase("الأقسام والخدمات") {
            TextField("ابحث عن قسم أو خدمة…",text:$query).textFieldStyle(.roundedBorder)
            if query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
                ForEach(NavigationArea128.allCases.filter{area in services.contains{navigationArea128($0)==area} || area == .settings}) { area in
                    NavigationLink{NavigationSection128(model:model,section:area)}label:{
                        SportQuickLink(title:area.title,detail:area.detail,icon:area.icon)
                    }.buttonStyle(.plain)
                }
            } else {
                ForEach(services.filter{$0.title.localizedCaseInsensitiveContains(query) || navigationArea128($0).title.localizedCaseInsensitiveContains(query) || $0.group.localizedCaseInsensitiveContains(query)}) { service in
                    NavigationLink{NativeServiceScreen(model:model,service:service)}label:{NativeServiceLink(service:service)}.buttonStyle(.plain)
                }
            }
        }
    }
}
@MainActor
private struct NativeServiceGroup: View {
    @ObservedObject var model: StationAppModel
    let group: String
    var body: some View {ServiceWorkspace116(model:model,group:group)}
}
private struct NativeServiceLink: View {
    let service: NativeService
    @Environment(\.stationAccent) private var accent
    var body: some View {
        NativeCard { HStack(spacing: 10) { Image(systemName: service.isWrite ? "slider.horizontal.3" : service.file ? "square.and.arrow.up" : "list.bullet.rectangle").foregroundStyle(accent); Text(service.title).font(.subheadline.weight(.semibold)).foregroundStyle(StationStyle.ink); Spacer(); Image(systemName: "chevron.left").font(.caption).foregroundStyle(.secondary) } }
    }
}

@MainActor
private struct NativeServiceScreen: View {
    @ObservedObject var model: StationAppModel
    let service: NativeService
    var context: [String: Any] = [:]
    @StateObject private var form = NativeForm()
    @State private var result: Any?
    @State private var working = false
    @State private var error: String?
    @State private var showConfirm = false
    @State private var completed = false
    @State private var initialized = false
    @State private var share: NativeShareFile?
    @Environment(\.stationAccent) private var accent
    private var visibleParameters: [NativeField] { service.parameters.filter { !["export", "offset", "limit"].contains($0.name) } }
    var body: some View {
        ScreenBase(service.title) {
            if !visibleParameters.isEmpty {
                NativeCard { VStack(alignment: .leading, spacing: 13) {
                    Text(service.isWrite ? "اختيار السجل" : "البحث والفترة").font(.headline)
                    ForEach(visibleParameters) { field in NativeFieldEditor(model: model, form: form, field: field, prefix: "") }
                } }
            }
            if !service.fields.isEmpty {
                NativeCard { VStack(alignment: .leading, spacing: 14) {
                    Text("البيانات").font(.headline)
                    ForEach(service.fields) { field in NativeFieldEditor(model: model, form: form, field: field, prefix: "") }
                } }
            }
            if service.id == "load_api96.device" { Text("الاعتماد يحتاج تجربة ناجحة على حد الموقع الحالي، وتحققًا فعليًا من تطبيقه على الماكينة كاملة. لا تعتمد ماكينة بناءً على قبول الأمر وحده.").font(.footnote).foregroundStyle(.orange) }
            if service.id == "load_api96.test" { Text("التجربة تخفض قدرة الماكينة لمدة ثلاث دقائق. يلزم إيقاف التحكم التلقائي وتخصيص المستوى أولًا؛ تابع القراءات على الماكينة.").font(.footnote).foregroundStyle(.orange) }
            if let error { NativeCard { Label(error, systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(.red) } }
            if completed { NativeCard { Label(service.path.contains("/control/") || service.id == "load_api96.test" ? "استلم الخادم الأمر؛ تابع رد الماكينة والقراءات" : "تم حفظ العملية واستلام رد الخادم", systemImage: "checkmark.circle.fill").font(.subheadline.bold()).foregroundStyle(StationStyle.green) } }
            Button {
                if service.isWrite { prepareWrite() }
                else { Task { await execute() } }
            } label: { HStack { Spacer(); if working { ProgressView().tint(.white) }; Text(service.isWrite ? (form.requestLocked && !completed ? "إعادة التحقق بنفس رقم الطلب" : "مراجعة وتنفيذ") : service.file ? "تجهيز للمشاركة" : "عرض وتحديث").bold(); Spacer() }.padding(.vertical, 9) }
                .buttonStyle(StationPrimary120()).tint(accent).disabled(working || completed)
            if let result {
                if service.id == "auth27.reset", let password=(result as? [String:Any])?["temporary_password"] as? String { NativeOneTimePassword(password:password) }
                NativeResultView(model: model, service: service, value: result, inherited: formContext)
                if !service.isWrite && service.parameters.contains(where: { $0.name == "export" }) {
                    Button { Task { await execute(export: true) } } label: { Label("تنزيل الكشف ومشاركته", systemImage: "square.and.arrow.up") }.disabled(working)
                }
                if !service.isWrite && service.parameters.contains(where: { $0.name == "offset" }) {
                    HStack {
                        Button("السابق") { movePage(-1) }.disabled((Int(form.values["offset"] ?? "0") ?? 0) == 0 || working)
                        Spacer(); Text("من السجل \((Int(form.values["offset"] ?? "0") ?? 0) + 1)").font(.caption); Spacer()
                        Button("التالي") { movePage(1) }.disabled(working)
                    }
                }
            }
        }
        .task { await initialize() }
        .confirmationDialog("تأكيد: \(service.title)", isPresented: $showConfirm, titleVisibility: .visible) {
            Button("تأكيد التنفيذ", role: .destructive) { Task { await execute() } }
            Button("رجوع للمراجعة", role: .cancel) {}
        } message: { Text(confirmationSummary) }
        .sheet(item: $share) { file in NativeActivitySheet(items: [file.url]) }
    }
    private var formContext: [String: Any] {
        var c = context
        for p in service.parameters where p.location == "path" { if let value = form.values[p.name], !value.isEmpty { c[p.name] = value } }
        return c
    }
    private var confirmationSummary: String {
        let fields = (service.parameters + service.fields).filter { $0.kind != "uuid" && !$0.name.contains("password") && !["revision", "expected_version"].contains($0.name) }
        return fields.compactMap { f in
            guard let text=form.values[f.name], !text.isEmpty else { return nil }
            return "\(f.label): \(form.selectionLabels[f.name] ?? (f.kind == "bool" || f.kind == "choice" ? nativeChoice(text) : text))"
        }.joined(separator: "\n") + "\nسيُنفذ الطلب على حساب المحطة الحالي."
    }
    private func initialize() async {
        guard !initialized else { return }; initialized = true
        var seed = context
        if model.role == "attendant", seed["operator_id"] == nil { seed["operator_id"] = model.person?["operator_id"] }
        // Full settings PUTs must use fresh state, never catalog defaults.
        do {
            if service.id == "load_api96.configure" {
                let state = model.designPreview ? model.loadControl : try await model.api("/api/load-control") as? [String: Any] ?? [:]
                seed = state["config"] as? [String: Any] ?? [:]; seed["revision"] = state["revision"]
            } else if service.id == "admin_api.save_station" {
                seed = try await model.api("/api/station") as? [String: Any] ?? [:]
            }
        } catch { self.error = stationReadFailure(error); return }
        form.initialize(service.parameters, seed: seed)
        form.initialize(service.fields, seed: seed, body: true)
        if !service.isWrite && !service.file && !service.parameters.contains(where: { $0.required && (form.values[$0.name] ?? "").isEmpty }) { await execute() }
    }
    private func prepareWrite() {
        do {
            if form.requestLocked { showConfirm = true; return }
            let payload = try form.payload(service.fields)
            _ = try requestPath()
            if service.id == "load_api96.configure" && payload["revision"] == nil { throw StationAPIError.message("حدّث إعدادات الموقع قبل تعديلها") }
            if ["staff19.role", "staff19.enabled", "staff19.transfer", "loyalty25.edit"].contains(service.id), payload["expected_version"] == nil { throw StationAPIError.message("افتح السجل الحالي من قائمته أولًا لتفادي تعديل نسخة قديمة") }
            error = nil; showConfirm = true
        } catch { self.error = stationReadFailure(error) }
    }
    private func requestPath(export: Bool = false) throws -> String {
        let values = try form.payload(service.parameters)
        var path = service.path
        var query: [URLQueryItem] = []
        for field in service.parameters {
            guard let value=values[field.name] else { continue }
            let text = field.kind == "bool" ? ((value as? Bool == true) ? "true" : "false") : String(describing: value)
            if field.location == "path" {
                let escaped = text.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))) ?? ""
                path = path.replacingOccurrences(of: "{\(field.name)}", with: escaped)
            } else if field.name != "export" { query.append(URLQueryItem(name: field.name, value: text)) }
        }
        if export { query.append(URLQueryItem(name: "export", value: "true")) }
        if !query.isEmpty { var c=URLComponents(); c.queryItems=query; path += "?" + (c.percentEncodedQuery ?? "") }
        return path
    }
    private func execute(export: Bool = false) async {
        guard !working && !completed else { return }
        working = true; error = nil
        defer { working = false }
        do {
            let path = try form.lockedPath ?? requestPath(export: export)
            let payload = try form.lockedPayload ?? form.payload(service.fields)
            if service.isWrite {
                // A timeout can occur after the server committed. Keep the exact
                // same payload and idempotency UUID for an explicit retry.
                form.lockedPath = path; form.lockedPayload = payload; form.requestLocked = true
            }
            if service.file || export { share = NativeShareFile(url: try await model.downloadNativeFile(path, title: service.title)); return }
            result = try await model.api(path, method: service.method, body: service.isWrite ? payload : nil)
            completed = service.isWrite
            if service.id == "auth27.complete" { model.passwordResetRequired=false; model.message="تم تعيين كلمة المرور؛ سجل الدخول بالكلمة الجديدة" }
            if service.isWrite { await model.refreshAfterWrite() }
        } catch {
            self.error = service.isWrite ? stationWriteFailure(error) : stationReadFailure(error)
            if case StationAPIError.http(let code, _) = error, [400,401,403,404,422,429].contains(code) { form.requestLocked=false; form.lockedPayload=nil; form.lockedPath=nil }
        }
    }
    private func movePage(_ delta: Int) {
        let size = Int(form.values["limit"] ?? "50") ?? 50
        form.values["offset"] = String(max(0, (Int(form.values["offset"] ?? "0") ?? 0) + delta * size))
        Task { await execute() }
    }
}

@MainActor
private struct NativeFieldEditor: View {
    @ObservedObject var model: StationAppModel
    @ObservedObject var form: NativeForm
    let field: NativeField
    let prefix: String
    @State private var selecting = false
    private var key: String { prefix + field.name }
    private var hidden: Bool { field.kind == "uuid" && field.location == nil }
    private var reference: String? {
        switch field.name {
        case "charger", "charger_id": return "/api/equipment"
        case "company_id": return "/api/fleets"
        case "operator_id", "collector_operator_id": return model.role == "attendant" ? "/staff/dashboard" : "/api/operators"
        case "customer_id": return ["owner", "manager"].contains(model.role) ? "/staff/accounts" : nil
        case "wallet_id": return "/api/wallets"
        case "vehicle_id": return model.isCustomer ? "/customer/portal" : "/api/vehicle-registry"
        case "session_id", "transaction_id": return model.isCustomer ? "/customer/portal" : "/staff/dashboard"
        case "reward_id": return model.isCustomer ? "/customer/points" : "/owner/points"
        case "booking_id": return model.isCustomer ? "/customer/bookings" : "/api/bookings"
        default: return nil
        }
    }
    var body: some View {
        Group {
            if hidden || (field.name == "auto_handover" && model.role == "attendant") { EmptyView() }
            else if field.kind == "array" { arrayEditor }
            else if field.kind == "object" {
                VStack(alignment: .leading, spacing: 10) { Text(field.label).font(.subheadline.bold()); ForEach(field.children ?? []) { child in NativeFieldEditor(model: model, form: form, field: child, prefix: key + ".") } }
            } else if ["expected_version", "revision"].contains(field.name) {
                if (form.values[key] ?? "").isEmpty { Text("اختر السجل من قائمته لتحميل بياناته الحالية").font(.caption).foregroundStyle(.orange) }
            } else if field.kind == "bool" {
                Toggle(field.label, isOn: form.boolean(key)).font(.subheadline)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(field.label + (field.required ? " *" : "")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    if let options=field.choices, field.kind == "choice" {
                        Picker(field.label, selection: form.binding(key)) {
                            Text("اختر…").tag("")
                            ForEach(options, id: \.self) { option in Text(nativeChoice(option)).tag(option) }
                        }.pickerStyle(.menu)
                    } else if field.kind == "date" || field.kind == "datetime" {
                        NativeDateInput(form: form, field: field, key: key)
                    } else if field.name.contains("password") || field.name == "confirmation" {
                        SecureField(field.label, text: form.binding(key)).textContentType(.newPassword).textFieldStyle(.roundedBorder)
                    } else {
                        HStack {
                            TextField(field.required ? field.label : "اختياري", text: form.binding(key), axis: field.name == "body" || field.name == "message" || field.name == "description" || field.name == "notes" ? .vertical : .horizontal)
                                .textFieldStyle(.roundedBorder).autocorrectionDisabled().textInputAutocapitalization(.never)
                                .keyboardType(["integer", "number", "decimal"].contains(field.kind) || field.name == "phone" ? .numbersAndPunctuation : .default)
                            if reference != nil { Button("اختيار") { selecting = true }.font(.caption.bold()) }
                        }
                        if let name=form.selectionLabels[key] { Text(name).font(.caption).foregroundStyle(StationStyle.green) }
                    }
                }
            }
        }.disabled(form.requestLocked)
        .sheet(isPresented: $selecting) {
            if let reference { NavigationStack { NativeReferencePicker(model: model, endpoint: reference, field: field.name) { row in
                let value = nativeReferenceID(row, field: field.name)
                form.values[key] = textValue(value, fallback: "")
                form.selectionLabels[key] = nativeRecordTitle(row)
                if let version = row["version"] ?? row["responsibility_version"] { form.values["expected_version"] = textValue(version, fallback: "") }
                selecting = false
            } } }
        }
    }
    private var arrayEditor: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(field.label + (field.required ? " *" : "")).font(.subheadline.bold())
            ForEach(0..<(form.counts[key] ?? 0), id: \.self) { i in
                VStack(alignment: .leading, spacing: 9) {
                    Text("البند \(i+1)").font(.caption.bold()).foregroundStyle(.secondary)
                    if let child=field.children?.first {
                        if child.kind == "object" { ForEach(child.children ?? []) { item in NativeFieldEditor(model: model, form: form, field: item, prefix: "\(key).\(i).") } }
                        else { NativeFieldEditor(model: model, form: form, field: child, prefix: "\(key).\(i).") }
                    }
                }.padding(10).background(StationStyle.bg, in: RoundedRectangle(cornerRadius: 10))
            }
            HStack {
                Button { form.counts[key, default: 0] += 1 } label: { Label("إضافة بند", systemImage: "plus.circle") }.disabled((form.counts[key] ?? 0) >= (field.max_length ?? 48))
                Spacer()
                if (form.counts[key] ?? 0) > 0 { Button("حذف آخر بند", role: .destructive) { form.counts[key, default: 0] -= 1 } }
            }.font(.caption)
        }
    }
}
@MainActor
private struct NativeDateInput: View {
    @ObservedObject var form: NativeForm
    let field: NativeField
    let key: String
    private var binding: Binding<Date> {
        Binding(get: {
            if let raw=form.values[key], let date=ISO8601DateFormatter().date(from: raw) { return date }
            let f=DateFormatter(); f.dateFormat="yyyy-MM-dd"; return f.date(from: form.values[key] ?? "") ?? Date()
        }, set: { date in
            if field.kind == "date" { let f=DateFormatter(); f.locale=Locale(identifier:"en_US_POSIX"); f.timeZone=TimeZone(identifier:"Asia/Amman"); f.dateFormat="yyyy-MM-dd"; form.values[key]=f.string(from: date) }
            else { form.values[key]=ISO8601DateFormatter().string(from: date) }
        })
    }
    var body: some View {
        VStack {
            if !field.required { Toggle("تحديد \(field.label)", isOn: Binding(get: { !(form.values[key] ?? "").isEmpty }, set: { if $0 { binding.wrappedValue = Date() } else { form.values[key]="" } })).font(.caption) }
            if field.required || !(form.values[key] ?? "").isEmpty {
                DatePicker(field.label, selection: binding, displayedComponents: field.kind == "date" ? [.date] : [.date, .hourAndMinute]).labelsHidden().environment(\.timeZone, TimeZone(identifier:"Asia/Amman")!)
                    .onAppear { if field.required && (form.values[key] ?? "").isEmpty { binding.wrappedValue = Date() } }
            }
        }
    }
}
private func nativeReferenceID(_ row: [String: Any], field: String) -> Any? {
    if field == "charger" || field == "charger_id" { return row["charger_id"] ?? row["id"] }
    if field == "collector_operator_id" { return row["operator_id"] ?? row["id"] }
    return row[field] ?? row["id"]
}
private func nativeRecordTitle(_ row: [String: Any]) -> String {
    for key in ["full_name", "customer_name", "name", "title", "display_name", "vehicle_plate", "plate_number", "reward_name", "reference", "label", "driver_name"] {
        if let text=row[key] as? String, !text.isEmpty { return text }
    }
    if let value=row["number"] ?? row["ticket_number"] { return "الدور \(textValue(value))" }
    if let id=row["id"] ?? row["session_id"] { return "سجل #\(textValue(id))" }
    return "التفاصيل"
}
@MainActor
private struct NativeReferencePicker: View {
    @ObservedObject var model: StationAppModel
    let endpoint: String
    let field: String
    let selected: ([String: Any]) -> Void
    @State private var rows: [[String: Any]] = []
    @State private var query = ""
    @State private var error: String?
    @State private var working = false
    var body: some View {
        List {
            if working { ProgressView() }
            if let error { Text(error).foregroundStyle(.red) }
            ForEach(Array(rows.filter { query.isEmpty || nativeRecordTitle($0).localizedCaseInsensitiveContains(query) || textValue($0["phone"]).contains(query) || textValue($0["id"]).contains(query) }.enumerated()), id: \.offset) { _, row in
                Button { selected(row) } label: { VStack(alignment: .leading, spacing: 5) { Text(nativeRecordTitle(row)).font(.subheadline.bold()); Text(textValue(validValue(row["phone"], row["plate_number"], row["id"]))).font(.caption).foregroundStyle(.secondary) } }
            }
        }.navigationTitle("اختر السجل").searchable(text: $query, prompt: "الاسم أو الهاتف")
            .task {
                working=true; defer { working=false }
                do {
                    let value=try await model.api(endpoint)
                    if let dict=value as? [String: Any] {
                        if ["session_id", "transaction_id"].contains(field) { rows=list(dict["active"]) + list(dict["history"] ?? dict["items"]) }
                        else if field == "reward_id" { rows=list(dict["rewards"]) }
                        else { rows=list(dict["vehicles"] ?? dict["items"] ?? dict["wallets"] ?? dict["balances"]) }
                    }
                    else { rows=list(value) }
                } catch { self.error=stationReadFailure(error) }
            }
    }
}

private struct NativeShareFile: Identifiable { let id=UUID(); let url: URL }
private let nativeResultLabels: [String: String] = [
    "id":"الرقم", "session_id":"رقم الجلسة", "charger_id":"الماكينة", "connector_id":"الفرد", "customer_id":"رقم الزبون", "wallet_id":"رقم المحفظة", "operator_id":"رقم الموظف", "company_id":"رقم الشركة", "vehicle_id":"رقم السيارة", "full_name":"الاسم الكامل", "customer_name":"الزبون", "driver_name":"السائق", "operator_name":"الموظف", "name":"الاسم", "title":"العنوان", "body":"النص", "description":"الوصف", "phone":"الهاتف", "customer_phone":"هاتف الزبون", "billing_email":"البريد الخاص بالفواتير", "address":"العنوان", "tax_number":"الرقم الضريبي", "registration_number":"رقم التسجيل", "invoice_footer":"تذييل الفاتورة", "display_name":"الاسم الظاهر", "group_name":"المجموعة", "status":"الحالة", "state":"الحالة", "role":"الصلاحية", "member_role":"دور العضو", "enabled":"مفعّل", "active":"نشط", "connected":"متصل", "recent_contact":"اتصال حديث", "online":"متصل", "archived_at":"وقت الأرشفة", "created_at":"وقت الإضافة", "updated_at":"آخر تعديل", "started_at":"بدء الشحن", "stopped_at":"نهاية الشحن", "starts_at":"بداية الفترة", "ends_at":"نهاية الفترة", "finished_at":"وقت اكتمال الأمر", "seen_at":"آخر اتصال", "last_seen":"آخر رسالة", "at":"الوقت", "date":"التاريخ", "day":"اليوم", "note":"الملاحظة", "notes":"ملاحظات", "reason":"السبب", "reference":"المرجع", "staff_note":"ملاحظة الموظف", "review_note":"ملاحظة المراجعة", "reviewed_by":"راجعه", "reviewed_at":"وقت المراجعة", "actor":"منفذ الإجراء", "action":"الإجراء", "entity":"السجل", "details":"التفاصيل", "detail":"التفاصيل", "message":"الرسالة", "label":"التسمية", "kind":"نوع الحركة", "type":"نوع المنفذ", "connector_type":"نوع الشحن", "id_tag":"البطاقة", "card_label":"البطاقة", "plate_number":"رقم اللوحة", "plate_code":"ترميز اللوحة", "plate_digits":"أرقام اللوحة", "vehicle_plate":"رقم السيارة", "vehicle_type":"نوع السيارة", "vin":"رقم الشاصي", "chassis_number":"رقم الشاصي", "company_name":"الشركة", "cost_center":"مركز التكلفة", "registered_customer":"صاحب السيارة المسجل", "driver_id":"رقم السائق", "members":"الأعضاء", "vehicles":"السيارات", "monthly_limit_jod":"السقف الشهري د.أ", "monthly_usage":"الاستخدام الشهري", "summary":"الملخص", "totals":"الإجماليات", "items":"السجلات", "pending":"بانتظار المراجعة", "rewards":"المكافآت", "history":"السجل السابق", "ledger":"حركات الحساب", "wallets":"المحافظ", "balances":"الأرصدة والذمم", "handovers":"التسليمات", "operators":"الموظفون", "collectors":"الموظفون المحصلون", "charges":"الشحنات", "fleet":"الشركة", "sessions":"الجلسات", "balance_jod":"الرصيد د.أ", "balance":"الرصيد", "available":"المتاح", "held":"المحجوز", "held_jod":"المبلغ المحجوز د.أ", "amount_jod":"المبلغ د.أ", "amount":"المبلغ", "approved_amount":"المبلغ المعتمد د.أ", "reviewed_amount":"المبلغ بعد المراجعة د.أ", "approved_jod":"المعتمد د.أ", "estimated_jod":"التقديري د.أ", "approved_amount_jod":"المبلغ المعتمد د.أ", "due_jod":"المستحق د.أ", "paid_jod":"المسلّم د.أ", "charged_jod":"شحن السيارات د.أ", "topped_up_jod":"شحن أرصدة الزبائن د.أ", "cash_received_jod":"المبالغ المستلمة د.أ", "cashback_jod":"الرصيد الإضافي د.أ", "opening_jod":"مديونية أول الفترة د.أ", "closing_jod":"مديونية آخر الفترة د.أ", "charging_jod":"شحن السيارات د.أ", "topups_jod":"شحن أرصدة الزبائن د.أ", "charges_jod":"إجمالي الشحنات د.أ", "handed_jod":"التسليمات د.أ", "gross_margin_jod":"هامش تقديري د.أ", "electricity_estimate_jod":"تكلفة كهرباء تقديرية د.أ", "energy_kwh":"الطاقة kWh", "delivered_kwh":"الطاقة المسلمة kWh", "duration_minutes":"المدة بالدقائق", "elapsed_seconds":"المدة بالثواني", "quality":"جودة الحساب", "payment_status":"حالة الدفع", "review_reason":"سبب المراجعة", "total":"الإجمالي", "total_count":"عدد النتائج", "count":"العدد", "quantity":"الكمية", "pending_count":"طلبات بانتظار المراجعة", "points":"النقاط", "cost":"التكلفة بالنقاط", "reward_name":"المكافأة", "approved":"معتمد", "rejected":"مرفوض", "unpriced_or_review":"غير محسوب أو للمراجعة", "reward_jod":"قيمة الهدية د.أ", "minimum_jod":"الحد الأدنى د.أ", "percent":"النسبة المئوية", "choices":"خيارات العرض", "start_minute":"بداية الفترة بالدقائق", "end_minute":"نهاية الفترة بالدقائق", "price_jod":"السعر د.أ", "periods":"فترات التعرفة", "tariff":"التعرفة", "priority":"الأولوية", "due_date":"تاريخ الاستحقاق", "sort_order":"ترتيب العرض", "runtimes":"حالة التشغيل", "runtime":"حالة التحكم", "estimate":"تقدير الأحمال", "snapshot":"الملخص المحفوظ", "config":"إعدادات الموقع", "devices":"الماكينات", "transformer_kva":"قدرة المحول kVA", "line_voltage":"جهد الخط V", "aux_amps":"الحمل الاحتياطي A", "aux_phase":"فاز الحمل الاحتياطي", "efficiency":"كفاءة الشواحن", "power_factor":"معامل القدرة", "warning_pct":"التنبيه عند %", "danger_pct":"التدخل عند %", "confirm_seconds":"مدة التأكيد بالثواني", "stop_delay_seconds":"الانتظار قبل الإيقاف بالثواني", "cap_kw":"حد الماكينة كاملة kW", "reduce_power":"تخفيض القدرة", "stop_latest":"إيقاف آخر جلسة", "block_starts":"منع بدء جلسات جديدة", "rated_kw":"القدرة الاسمية kW", "rated_amps":"التيار الاسمي A", "known_output_kw":"خرج الشواحن kW", "output_kw":"القدرة المقدرة kW", "load_pct":"نسبة الحمل %", "phase_amps":"تيار الفازات A", "L1":"الفاز الأول L1", "L2":"الفاز الثاني L2", "L3":"الفاز الثالث L3", "complete":"القراءات مكتملة", "fresh_count":"قراءات حديثة", "active_count":"جلسات نشطة", "offline_chargers":"شواحن غير متصلة", "warning":"تنبيه", "danger":"خطر", "mode":"وضع التحكم", "stack_level":"مستوى ملف القدرة", "profile_reserved":"المستوى محجوز", "physically_verified":"تم التحقق الفعلي", "command_status":"حالة الأمر", "commands":"أوامر التحكم", "connections":"اتصالات الماكينات", "result":"رد الماكينة", "configuration_key":"الإعدادات", "key":"الإعداد", "value":"القيمة", "readonly":"قراءة فقط", "redacted":"قيمة محجوبة", "request_id":"رقم الطلب", "command_id":"رقم الأمر", "number":"رقم الدور", "ticket_number":"رقم الدور", "entry_id":"رقم قيد الدور", "business_day":"يوم العمل", "waiting":"بانتظار الدور", "called":"تم النداء", "paused":"معلّق", "remaining":"المتبقي", "capacity":"السعة", "reserved":"محجوز", "shift_label":"الشفت", "period_charged_jod":"شحن السيارات خلال الفترة د.أ", "period_customer_topups_jod":"شحن أرصدة الزبائن خلال الفترة د.أ", "period_total_jod":"إجمالي الفترة د.أ", "ok":"تم بنجاح", "token":"رمز المنفذ", "error_code":"رمز العطل", "error":"العطل", "faults":"الأعطال", "code":"الرمز", "measured_amount":"المبالغ المقاسة د.أ", "estimated_amount":"المبالغ التقديرية د.أ", "review_sessions":"جلسات للمراجعة", "estimated_sessions":"جلسات تقديرية", "unpriced_sessions":"جلسات غير محسوبة", "telemetry":"قراءات الجلسة", "power_kw":"القدرة kW", "soc_percent":"شحن السيارة %", "current_a":"التيار A", "voltage_v":"الجهد V", "sampled_at":"وقت القراءة", "stale":"قراءة قديمة", "temperature97":"الحرارة", "readings":"القراءات", "value_c":"الحرارة °C", "location":"موقع الحساس", "billing":"الحساب", "lines":"تفصيل المبلغ", "invoice_status":"اعتماد فاتورة الشركة", "start_method":"طريقة بدء الشحن", "through":"محسوب حتى", "final":"حساب نهائي"
]
private func nativeVisibleKey(_ key: String) -> Bool {
    !key.lowercased().contains("password") && !["csrf", "secret", "token_hash", "key_hash", "key_digest", "payload", "revision", "version", "role_version", "expires_at", "limit", "offset"].contains(key)
}
private func nativeDisplay(_ key: String, _ value: Any) -> String {
    if value is NSNull { return "غير متوفر" }
    if let b=value as? Bool, CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID() { return b ? "نعم" : "لا" }
    if key.hasSuffix("_at") || key == "at" { return localDate(value) }
    if key.hasSuffix("_jod") || key.contains("amount") { return decimal(value,digits:3) }
    if ["load_pct","points","cost","balance","available","held"].contains(key), numeric(value) != nil { return decimal(value,digits:2) }
    if key.hasSuffix("_kw") || key.hasSuffix("_kwh") || key.hasSuffix("_amps") || key.hasSuffix("_a") || key.hasSuffix("_v") { return decimal(value,digits:1) }
    if ["status","state","role","member_role","priority","kind","mode","quality","payment_status"].contains(key) { return nativeChoice(textValue(value)) }
    return textValue(value)
}
private func nativeRecordContext(_ row: [String: Any], service: NativeService, inherited: [String: Any], section: String = "") -> [String: Any] {
    var result = inherited.merging(row) { _,new in new }
    let path=service.path
    let id=row["id"]
    var key: String?
    if path.contains("/fleets") && !path.contains("/members") && !path.contains("/vehicles") { key="company_id" }
    else if path.contains("/wallets") { key="wallet_id" }
    else if path.contains("/accounts") || path=="/api/customers" || path.contains("registration-requests") || path=="/owner/points/customers" || path=="/api/vehicle-registry/customers" { key="customer_id" }
    else if path.contains("/orders") || path=="/api/sessions" || path=="/customer/fleet/sessions" { key="session_id" }
    else if path.contains("/invoice-requests") || path.contains("/profile-change-requests") || path=="/owner/points" { key=section=="rewards" ? "reward_id" : "request_id" }
    else if path.contains("/bookings") { key="booking_id" }
    else if path.contains("/maintenance") { key="task_id" }
    else if path.contains("/products") { key="product_id" }
    else if path.contains("/announcements") { key="announcement_id" }
    else if path.contains("/feedback") { key="feedback_id" }
    else if path.contains("/operators") { key="operator_id" }
    else if path.contains("/equipment") { key="charger"; result["charger_id"]=id }
    else if path.contains("/handovers") { key="handover_id" }
    else if path.contains("/vehicle-registry") || path.contains("/vehicles") { key="vehicle_id" }
    if let key, let id, row[key] == nil || row[key] is NSNull { result[key]=id }
    if let fleet=row["fleet_id"],!(fleet is NSNull){result["company_id"]=fleet}
    if let version=row["version"] ?? row["responsibility_version"] { result["expected_version"]=version }
    if let number=row["ticket_number"] { result["number"]=number }
    if let vin=row["chassis_number"] { result["vin"]=vin }
    if let charger=row["charger_id"] { result["charger"]=charger }
    if path.contains("/archive/"), let id { result["identifier"]=id }
    return result
}
@MainActor
private struct NativeResultView: View {
    @ObservedObject var model: StationAppModel
    let service: NativeService
    let value: Any
    var inherited: [String: Any] = [:]
    var section = ""
    var body: some View {
        Group {
            if let rows=value as? [[String: Any]] {
                if rows.isEmpty { NativeCard { Text("لا توجد سجلات ضمن الاختيار الحالي").font(.subheadline).foregroundStyle(.secondary) } }
                ForEach(Array(rows.enumerated()),id:\.offset) { _,row in
                    NavigationLink { NativeRecordDetail(model:model,service:service,row:row,context:nativeRecordContext(row,service:service,inherited:inherited,section:section)) } label: {
                        NativeCard { VStack(alignment:.leading,spacing:8) {
                            HStack { Text(nativeRecordTitle(row)).font(.subheadline.bold()).foregroundStyle(StationStyle.ink); Spacer(); if let status=row["status"] ?? row["state"] { StatusPill(label:nativeChoice(textValue(status))) }; Image(systemName:"chevron.left").font(.caption).foregroundStyle(.secondary) }
                            ForEach(Array(summaryKeys(row).prefix(4)),id:\.self) { key in ValueLine(title:nativeResultLabels[key] ?? "البيان",value:nativeDisplay(key,row[key]!)) }
                        } }
                    }.buttonStyle(.plain)
                }
            } else if let dict=value as? [String: Any] {
                if !scalarKeys(dict).isEmpty { NativeCard { VStack(spacing:2) { ForEach(scalarKeys(dict),id:\.self) { key in ValueLine(title:nativeResultLabels[key] ?? "البيان",value:nativeDisplay(key,dict[key]!)) } } } }
                ForEach(dict.keys.filter { nativeVisibleKey($0) && (dict[$0] is [String: Any] || dict[$0] is [Any]) }.sorted(),id:\.self) { key in
                    SectionHeading(title:nativeResultLabels[key] ?? "تفاصيل إضافية",detail:"")
                    AnyView(NativeResultView(model:model,service:service,value:dict[key]!,inherited:inherited,section:key))
                }
            } else if let array=value as? [Any] {
                ForEach(Array(array.enumerated()),id:\.offset) { _,v in NativeCard { Text(textValue(v)).font(.subheadline) } }
            } else { NativeCard { Text(textValue(value)).font(.subheadline) } }
        }
    }
    private func scalarKeys(_ row:[String:Any]) -> [String] { row.keys.filter { nativeVisibleKey($0) && nativeResultLabels[$0] != nil && !(row[$0] is [Any]) && !(row[$0] is [String: Any]) }.sorted() }
    private func summaryKeys(_ row:[String:Any]) -> [String] {
        ["phone","plate_number","vehicle_plate","charger_id","connector_id","amount_jod","approved_amount","balance_jod","energy_kwh","points","cost","created_at","started_at","starts_at","reference","member_role"].filter { row[$0] != nil && !(row[$0] is NSNull) }
    }
}
@MainActor
private struct NativeRecordDetail: View {
    @ObservedObject var model: StationAppModel
    let service: NativeService
    let row: [String: Any]
    let context: [String: Any]
    private var actions: [NativeService] {
        nativeServiceCatalog.filter { op in
            guard op.id != service.id, op.group == service.group, op.roles.contains(model.role) else { return false }
            let pathFields=op.parameters.filter { $0.location=="path" }
            if !pathFields.isEmpty { return pathFields.allSatisfy { context[$0.name] != nil && !(context[$0.name] is NSNull) } }
            let updateIDs=["admin_api.save_card","admin_api.save_equipment","admin_api.save_connector","admin_api.save_operator","admin_api.save_task","loyalty25.edit","offers37.save_drink","offers37.save_welcome","offers37.save_cashback"]
            return op.isWrite && updateIDs.contains(op.id) && op.fields.filter { $0.required && !["command_id","request_id","expected_version"].contains($0.name) }.allSatisfy { context[$0.name] != nil }
        }
    }
    var body: some View {
        ScreenBase(nativeRecordTitle(row)) {
            NativeResultView(model:model,service:service,value:row,inherited:context)
            if model.isCustomer && model.isFleetManager && service.id == "enterprise_api.customer_fleet_sessions", let id=validValue(row["session_id"],row["id"]), let printService=nativeServiceCatalog.first(where:{$0.id == "enterprise_api.customer_fleet_invoice_print"}) {
                NavigationLink { NativeServiceScreen(model:model,service:printService,context:["session_id":id]) } label: { NativeCard { Label("الفاتورة المروّسة · طباعة ومشاركة",systemImage:"printer") } }.buttonStyle(.plain)
            }
            RelatedRecords116(model:model,context:context)
            if !actions.isEmpty { SectionHeading(title:"الإجراءات المتاحة",detail:"") }
            ForEach(actions) { op in NavigationLink { NativeServiceScreen(model:model,service:op,context:context) } label: { NativeServiceLink(service:op) }.buttonStyle(.plain) }
        }
    }
}
private func fleetInvoiceReady120(_ row:[String:Any])->Bool {
    if textValue(row["invoice_status"],fallback:"") == "approved" {return true}
    guard let method=row["start_method"] as? String,!method.isEmpty else{return false}
    return method != "qr"
}
private struct FleetSnapshot121 {
    let fleet:[String:Any]?
    let vehicles:[[String:Any]]
    var isManager:Bool{fleet?["member_role"] as? String == "manager"}
    init(_ value:Any)throws {
        guard let data=value as? [String:Any],data.keys.contains("fleet") else{throw StationAPIError.message("رد بيانات الأسطول غير مكتمل؛ أرسل سجل الأخطاء للمراجعة")}
        if data["fleet"] is NSNull {fleet=nil;vehicles=[];return}
        guard let membership=data["fleet"] as? [String:Any],
              let cars=data["vehicles"] as? [[String:Any]] else{throw StationAPIError.message("تعذر قراءة بيانات الشركة والسيارات؛ أرسل سجل الأخطاء للمراجعة")}
        fleet=membership;vehicles=cars
    }
}
private struct FleetLoad121 {
    let account:[String:Any]
    let snapshot:FleetSnapshot121
    var rows:[[String:Any]]=[]
    var historyError:Error?
}
private func fetchFleet121(read:(String)async throws->Any)async throws->FleetLoad121 {
    let value=try await read("/customer/fleet")
    let snapshot=try FleetSnapshot121(value)
    guard let account=value as? [String:Any] else{throw StationAPIError.message("رد بيانات الأسطول غير صالح")}
    var result=FleetLoad121(account:account,snapshot:snapshot)
    guard snapshot.isManager else{return result}
    do {
        let history=try await read("/customer/fleet/sessions")
        guard let rows=history as? [[String:Any]] else{throw StationAPIError.message("تعذر قراءة قائمة الشحنات؛ أرسل سجل الأخطاء للمراجعة")}
        result.rows=rows
    }catch{if stationCancelled(error){throw error};result.historyError=error}
    return result
}
@MainActor
private struct FleetInvoices120:View {
    @ObservedObject var model:StationAppModel
    @State private var snapshot:FleetSnapshot121?
    @State private var section=0
    @State private var rows:[[String:Any]]=[]
    @State private var loading=false
    @State private var loaded=false
    @State private var issue:String?
    @State private var historyIssue:String?
    @State private var preparing:String?
    @State private var shared:NativeShareFile?
    private var authorized:Bool{model.isCustomer && snapshot?.isManager == true}
    var body:some View {
        ScreenBase("حساب الشركة والأسطول") {
            if model.isCustomer {
                Button{Task{await load()}}label:{Label(loading ? "جارٍ التحديث…":"تحديث بيانات الأسطول",systemImage:"arrow.clockwise")}.buttonStyle(StationSecondary120()).disabled(loading || preparing != nil)
                if loading {ProgressView("تحميل الشركة والسيارات والشحنات")}
                if let issue {NativeCard{Label(issue,systemImage:"exclamationmark.circle").foregroundStyle(.red)}}
                if let snapshot,let fleet=snapshot.fleet {
                    NativeCard {Label(textValue(fleet["name"]),systemImage:"building.2").font(.headline);Text(snapshot.isManager ? "مدير الأسطول":"عضو بالأسطول").font(.subheadline).foregroundStyle(.secondary)}
                    if snapshot.isManager {Picker("عرض الأسطول",selection:$section){Text("السيارات").tag(0);Text("الشحنات والفواتير").tag(1)}.pickerStyle(.segmented)}
                    if section==0 || !snapshot.isManager {
                    SectionHeading(title:"سيارات الأسطول")
                    if snapshot.vehicles.isEmpty {NativeCard{Text("لا توجد سيارات مرتبطة بهذه العضوية حاليًا")}}
                    ForEach(Array(snapshot.vehicles.enumerated()),id:\.offset){_,car in
                        NativeCard {
                            Label(textValue(car["plate_number"]),systemImage:"car.side.fill").font(.headline)
                            ValueLine(title:"السائق",value:textValue(car["driver_name"]))
                            ValueLine(title:"نوع السيارة",value:textValue(car["vehicle_type"]))
                            ValueLine(title:"مركز التكلفة",value:textValue(car["cost_center"]))
                        }
                    }
                    }
                    if !snapshot.isManager {NativeCard{Text("سجل شحنات وفواتير الشركة متاح لمدير الأسطول. إذا كنت المسؤول، اطلب من إدارة المحطة مراجعة رتبتك بالأسطول.").font(.subheadline)}}
                } else if loaded && !loading && issue == nil {
                    NativeCard{Text("الخادم لم يرجع عضوية أسطول نشطة لهذا الحساب. اطلب من إدارة المحطة مراجعة ربط الحساب بالشركة وتفعيل العضوية.").font(.subheadline)}
                }
            }
            if authorized && section==1 {
                SectionHeading(title:"الشحنات السابقة والفواتير")
                Text("فواتير QR تحتاج اعتماد موظف المحطة قبل طباعتها.").font(.subheadline).foregroundStyle(.secondary)
                if let historyIssue {NativeCard{Label(historyIssue,systemImage:"exclamationmark.circle").foregroundStyle(.red)}}
                if loaded && !loading && historyIssue == nil && rows.isEmpty {NativeCard{Text("لا توجد شحنات مسجلة للأسطول ضمن البيانات المستلمة")}}
                ForEach(Array(rows.enumerated()),id:\.offset){_,row in
                    let id=textValue(validValue(row["session_id"],row["id"]),fallback:"")
                    let ready=fleetInvoiceReady120(row)
                    NativeCard {
                        HStack{Label("جلسة #"+id,systemImage:"doc.text").font(.headline);Spacer();StatusPill(label:ready ? "جاهزة":textValue(row["invoice_status"],fallback:"") == "rejected" ? "تحتاج مراجعة":"بانتظار الاعتماد",color:ready ? StationStyle.green:.orange)}
                        ValueLine(title:"السيارة",value:textValue(row["vehicle_plate"]))
                        ValueLine(title:"السائق",value:textValue(row["driver_name"]))
                        ValueLine(title:"بدء الشحن",value:localDate(row["started_at"]))
                        ValueLine(title:"الطاقة",value:decimal(row["energy_kwh"],digits:2)+" kWh")
                        ValueLine(title:"المبلغ",value:amount(row["amount_jod"]))
                        Button{Task{await invoice(id)}}label:{Label(preparing==id ? "جارٍ تجهيز الفاتورة…":"طباعة ومشاركة الفاتورة",systemImage:"printer")}.buttonStyle(StationPrimary120()).disabled(!ready || id.isEmpty || preparing != nil)
                    }
                }
            }
        }.task{await load()}.refreshable{await load()}.sheet(item:$shared){file in NativeActivitySheet(items:[file.url])}
    }
    private func load() async {
        guard model.isCustomer,!loading else{return}
        loading=true;issue=nil;historyIssue=nil;loaded=false;snapshot=nil;rows=[];defer{loading=false}
        do {
            #if DEBUG
            if model.designPreview {try installPreview121();loaded=true;return}
            #endif
            // Load membership independently of the personal portal and its cached refresh.
            let received=try await fetchFleet121{path in try await model.api(path)}
            snapshot=received.snapshot;rows=received.rows;loaded=true
            model.fleetAccount=received.account
            if let error=received.historyError{historyIssue=stationReadFailure(error)}
        }catch{issue=stationReadFailure(error)}
    }
    private func invoice(_ id:String) async {
        guard authorized,preparing == nil,Int(id) != nil,
              rows.contains(where:{textValue(validValue($0["session_id"],$0["id"]),fallback:"")==id && fleetInvoiceReady120($0)}) else{return}
        preparing=id;issue=nil;defer{preparing=nil}
        do{shared=NativeShareFile(url:try await model.downloadNativeFile("/customer/fleet/invoices/\(id)/print",title:"فاتورة الأسطول"))}
        catch{issue=stationReadFailure(error)}
    }
    #if DEBUG
    private func installPreview121()throws {
        let route=ProcessInfo.processInfo.environment["TARTORY_DESIGN_SCREEN"] ?? ""
        if route=="customer-fleet-history" {section=1}
        if route=="customer-fleet-error" {throw StationAPIError.message("تعذر تحميل بيانات الأسطول · معاينة فشل اتصال")}
        if route=="customer-fleet-unlinked" {snapshot=try FleetSnapshot121(["fleet":NSNull()]);return}
        let driver=route=="customer-fleet-driver"
        snapshot=try FleetSnapshot121(["fleet":["name":"شركة تجريبية · بيانات معاينة","member_role":driver ? "driver":"manager"],"vehicles":[["id":1,"plate_number":"12-34567","driver_name":"سائق تجريبي","vehicle_type":"سيارة كهربائية","cost_center":"فرع عمّان"],["id":2,"plate_number":"12-76543","driver_name":"سائق معاينة","vehicle_type":"سيارة كهربائية","cost_center":"الفرع الثاني"]]])
        if !driver {
            rows=[["id":2197,"vehicle_plate":"12-34567","driver_name":"سائق تجريبي","start_method":"card","started_at":"2026-10-19T12:00:00Z","energy_kwh":21.06,"amount_jod":4.002],["id":2198,"vehicle_plate":"12-76543","driver_name":"سائق معاينة","start_method":"qr","invoice_status":"pending","started_at":"2026-10-19T13:00:00Z","energy_kwh":10.20,"amount_jod":1.938]]
        }
    }
    #endif
}
private struct NativeActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
private extension StationAppModel {
    func officialInvoicePDF(sessionID: Int, fleet: Bool = false) async throws -> Data {
        guard isCustomer else { throw StationAPIError.message("هذه الفاتورة متاحة من حساب الزبون فقط") }
        let path = fleet ? "/customer/fleet/invoices/\(sessionID)/print" : "/customer/invoices/\(sessionID)/print"
        return try await renderOfficialInvoice122(path)
    }
    private func renderOfficialInvoice122(_ path:String)async throws->Data {
        guard !designPreview else { throw StationAPIError.message("الطباعة معطلة في المعاينة") }

        func fetch(_ path: String) async throws -> (Data, HTTPURLResponse) {
            guard let url=URL(string:path,relativeTo:base)?.absoluteURL,
                  url.scheme=="https",url.host==base.host else { throw StationAPIError.message("عنوان الفاتورة غير صالح") }
            var request=URLRequest(url:url)
            request.setValue("dashboard",forHTTPHeaderField:"X-EV-Request")
            request.setValue("text/html, text/css, image/*",forHTTPHeaderField:"Accept")
            let (data,response)=try await diagnosticData114(for:request)
            guard let http=response as? HTTPURLResponse,http.url?.scheme=="https",http.url?.host==base.host else { throw StationAPIError.message("رد الفاتورة غير صالح") }
            guard (200..<300).contains(http.statusCode) else {
                let detail=(try? JSONSerialization.jsonObject(with:data) as? [String:Any]).flatMap { $0["detail"] as? String }
                throw StationAPIError.http(http.statusCode,detail ?? "تعذر فتح الفاتورة الرسمية")
            }
            return (data,http)
        }

        let (invoiceData,_)=try await fetch(path)
        guard let html=String(data:invoiceData,encoding:.utf8) else { throw StationAPIError.message("تعذر قراءة الفاتورة الرسمية") }
        async let cssResult=fetch("/invoice31.css")
        async let logoResult=fetch("/brand-logo.png")
        let ((cssData,_),(logoData,_))=try await (cssResult,logoResult)
        guard let css=String(data:cssData,encoding:.utf8) else { throw StationAPIError.message("تعذر تحميل تصميم الفاتورة") }
        guard let logo=UIImage(data:logoData),let png=logo.pngData() else{throw StationAPIError.message("تعذر قراءة شعار الفاتورة؛ حاول مجددًا")}
        let document=try invoiceDocument122(html:html,css:css,logoData:png)
        return try await InvoicePDFRenderer122().render(document)
    }

    func downloadNativeFile(_ path: String, title: String) async throws -> URL {
        guard !designPreview else { throw StationAPIError.message("المشاركة معطلة في المعاينة") }
        guard let url=URL(string:path,relativeTo:base)?.absoluteURL, url.scheme=="https", url.host==base.host else { throw StationAPIError.message("عنوان غير صالح") }
        var request=URLRequest(url:url); request.setValue("dashboard", forHTTPHeaderField:"X-EV-Request")
        // Use the same branded PDF renderer for personal and fleet invoices.
        if path.hasPrefix("/customer/fleet/invoices/"), let id=Int(path.split(separator:"/").dropLast().last ?? "") {
            let pdf: Data
            do { pdf=try await officialInvoicePDF(sessionID:id,fleet:true) }
            catch StationAPIError.http(404, _) { pdf=try await officialInvoicePDF(sessionID:id) }
            let output=FileManager.default.temporaryDirectory.appendingPathComponent("AT-\(id)-\(UUID().uuidString).pdf")
            try pdf.write(to:output,options:.atomic)
            return output
        }
        if officialInvoicePath122(path) {
            let pdf=try await renderOfficialInvoice122(path)
            let output=FileManager.default.temporaryDirectory.appendingPathComponent("AT-\(UUID().uuidString).pdf")
            try pdf.write(to:output,options:.atomic)
            return output
        }
        let (data,response)=try await diagnosticData114(for:request)
        guard let http=response as? HTTPURLResponse, response.url?.host==base.host, response.url?.scheme=="https" else { throw StationAPIError.message("رد الملف غير صالح") }
        guard (200..<300).contains(http.statusCode) else {
            let json=(try? JSONSerialization.jsonObject(with:data)) as? [String:Any]
            let detail=json?["detail"] as? String
            let fallback = http.statusCode == 401 ? "انتهت جلسة الدخول؛ سجل الدخول مجددًا" : http.statusCode == 403 ? "حسابك لا يملك صلاحية هذه الفاتورة أو أنها بانتظار الاعتماد" : http.statusCode == 404 ? "الفاتورة غير موجودة ضمن حسابك أو الشركة المرتبطة به" : "تعذر تجهيز الملف؛ حاول مرة أخرى"
            throw StationAPIError.http(http.statusCode,detail ?? fallback)
        }
        let mime=http.mimeType ?? ""
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let ext=mime.contains("spreadsheet") ? "xlsx" : mime.contains("csv") ? "csv" : mime.contains("jpeg") ? "jpg" : mime.contains("png") ? "png" : mime.contains("svg") ? "svg" : mime.contains("html") ? "pdf" : "dat"
        let output=directory.appendingPathComponent(title+"."+ext)
        if mime.contains("html"), let html=String(data:data,encoding:.utf8) {
            // Use Apple's print renderer to create a document; never navigate to
            // a website or instantiate the archived web wrapper.
            let renderer=UIPrintPageRenderer()
            renderer.addPrintFormatter(UIMarkupTextPrintFormatter(markupText:html),startingAtPageAt:0)
            let paper=CGRect(x:0,y:0,width:595,height:842)
            renderer.setValue(NSValue(cgRect:paper),forKey:"paperRect")
            renderer.setValue(NSValue(cgRect:paper.insetBy(dx:24,dy:24)),forKey:"printableRect")
            let pdf=UIGraphicsPDFRenderer(bounds:paper).pdfData { ctx in
                renderer.prepare(forDrawingPages:NSRange(location:0,length:renderer.numberOfPages))
                for page in 0..<max(renderer.numberOfPages,1) { ctx.beginPage(); renderer.drawPage(at:page,in:paper) }
            }
            try pdf.write(to:output,options:.atomic)
        } else { try data.write(to:output,options:.atomic) }
        return output
    }
}

private func officialInvoicePath122(_ path:String)->Bool {
    path.range(of:#"^/(?:api/invoices/[0-9]+|customer/invoices/[0-9]+|customer/fleet/invoices/[0-9]+|staff/fleet-invoice-requests/[0-9]+)/print(?:\?[^#]*)?$"#,options:.regularExpression) != nil
}
private func invoiceDocument122(html:String,css:String,logoData:Data)throws->String {
    guard !logoData.isEmpty else{throw StationAPIError.message("شعار الفاتورة غير متوفر")}
    func replace(_ source:String,_ pattern:String,_ value:String)throws->String {
        let regex=try NSRegularExpression(pattern:pattern,options:[.caseInsensitive,.dotMatchesLineSeparators])
        return regex.stringByReplacingMatches(in:source,range:NSRange(source.startIndex...,in:source),withTemplate:NSRegularExpression.escapedTemplate(for:value))
    }
    // Match either quote style, attribute order/case, and versioned logo URLs.
    let imagePattern=#"\bsrc\s*=\s*(["'])(?:https://manage\.altartoryev\.com)?/?brand-logo\.png(?:\?[^"']*)?\1"#
    var document=try replace(html,imagePattern,"src=\"data:image/png;base64,\(logoData.base64EncodedString())\"")
    guard document.contains("data:image/") else{throw StationAPIError.message("تعذر العثور على شعار الفاتورة داخل القالب الرسمي")}
    document=try replace(document,#"<script\b[^>]*>.*?</script\s*>"# ,"")
    document=try replace(document,#"<link\b[^>]*\bhref\s*=\s*(["'])(?:https://manage\.altartoryev\.com)?/?invoice31\.css(?:\?[^"']*)?\1[^>]*>"# ,"")
    let assets="<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; img-src data:; style-src 'unsafe-inline'; font-src data:; base-uri 'none'; form-action 'none'\"><style>\(css)\n.invoice-actions{display:none!important}</style>"
    if let range=document.range(of:#"<head\b[^>]*>"#,options:[.regularExpression,.caseInsensitive]){document.insert(contentsOf:assets,at:range.upperBound)}
    else{document="<head>\(assets)</head>"+document}
    return document
}

// A short-lived, local document renderer only. It never displays or navigates the website.
@MainActor
private final class InvoicePDFRenderer122:NSObject,WKNavigationDelegate {
    private var webView:WKWebView?
    private var completion:CheckedContinuation<Void,Error>?
    private var timeout:Task<Void,Never>?
    func render(_ html:String)async throws->Data {
        try Task.checkCancellation()
        let config=WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.limitsNavigationsToAppBoundDomains=true
        config.defaultWebpagePreferences.allowsContentJavaScript=false
        let paper=CGRect(x:0,y:0,width:595.2,height:841.8)
        let view=WKWebView(frame:paper,configuration:config)
        webView=view;view.navigationDelegate=self
        defer{timeout?.cancel();view.stopLoading();view.navigationDelegate=nil;webView=nil}
        try await withTaskCancellationHandler(operation:{
            try await withCheckedThrowingContinuation{(continuation:CheckedContinuation<Void,Error>) in
                completion=continuation
                view.loadHTMLString(html,baseURL:nil)
                timeout=Task{[weak self] in
                    do{try await Task.sleep(nanoseconds:20_000_000_000)}catch{return}
                    self?.finish(.failure(StationAPIError.message("انتهت مهلة تجهيز الفاتورة؛ حاول مجددًا")))
                }
            }
        },onCancel:{[weak self] in Task{@MainActor in self?.finish(.failure(CancellationError()))}})
        try Task.checkCancellation()
        let ready=try await view.evaluateJavaScript("document.images.length > 0 && Array.from(document.images).every(i => i.complete && i.naturalWidth > 0)")
        guard ready as? Bool == true else{throw StationAPIError.message("تعذر تحميل شعار الفاتورة؛ حاول مجددًا")}
        view.layoutIfNeeded()
        let renderer=UIPrintPageRenderer()
        renderer.addPrintFormatter(view.viewPrintFormatter(),startingAtPageAt:0)
        renderer.setValue(NSValue(cgRect:paper),forKey:"paperRect")
        renderer.setValue(NSValue(cgRect:paper.insetBy(dx:42,dy:42)),forKey:"printableRect")
        return UIGraphicsPDFRenderer(bounds:paper).pdfData{context in
            renderer.prepare(forDrawingPages:NSRange(location:0,length:0))
            for page in 0..<max(renderer.numberOfPages,1){context.beginPage();renderer.drawPage(at:page,in:paper)}
        }
    }
    private func finish(_ result:Result<Void,Error>){let pending=completion;completion=nil;pending?.resume(with:result)}
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!){finish(.success(()))}
    func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error){finish(.failure(error))}
    func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error){finish(.failure(error))}
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView){finish(.failure(StationAPIError.message("تعذر تجهيز الفاتورة؛ أعد المحاولة")))}
    func webView(_ webView:WKWebView,decidePolicyFor navigationAction:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void){
        decisionHandler(navigationAction.request.url?.scheme=="about" ? .allow:.cancel)
    }
}

#if DEBUG
@MainActor
private struct InvoiceRenderProof122:View {
    @State private var status="فحص ملف الفاتورة ببيانات تجريبية"
    var body:some View{Text(status).padding().task{await run()}}
    private func run()async {
        let folder=FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0]
        do {
            guard let png=UIImage(named:"StationLogo")?.pngData() else{throw StationAPIError.message("Missing fixture logo")}
            let html="""
            <!doctype html><html dir="rtl" lang="ar"><head><meta charset="utf-8"><link href="/invoice31.css?v=122" rel="stylesheet"></head><body>
            <header><img alt="شعار المحطة" SRC = "/brand-logo.png?v=122" width="96" height="96"><div><h1>محطة الترتوري</h1><p>عمّان، الأردن</p><p>كشف جلسة شحن · DEMO-122</p></div></header>
            <h2>تفاصيل الشحن · بيانات تجريبية</h2><table><tr><td>رقم الجلسة</td><td>DEMO-122</td></tr><tr><td>السيارة</td><td>12-34567</td></tr><tr><td>الطاقة</td><td>21.06 kWh</td></tr><tr><td>المبلغ</td><td>4.002 JOD</td></tr></table><p>معاينة اختبار فقط وليست فاتورة تجارية</p><script src="/invoice31.js"></script></body></html>
            """
            let css="body{font:16px -apple-system;color:#18333e}header{display:flex;align-items:center;gap:20px;border-bottom:1px solid #aaa;padding-bottom:20px}h1{font-size:26px}table{width:100%;border-collapse:collapse}td{padding:12px;border-bottom:1px solid #ddd}td:last-child{font-weight:bold}"
            let document=try invoiceDocument122(html:html,css:css,logoData:png)
            let pdf=try await InvoicePDFRenderer122().render(document)
            let legacy=UIPrintPageRenderer();legacy.addPrintFormatter(UIMarkupTextPrintFormatter(markupText:document),startingAtPageAt:0)
            let paper=CGRect(x:0,y:0,width:595.2,height:841.8)
            legacy.setValue(NSValue(cgRect:paper),forKey:"paperRect");legacy.setValue(NSValue(cgRect:paper.insetBy(dx:42,dy:42)),forKey:"printableRect")
            let old=UIGraphicsPDFRenderer(bounds:paper).pdfData{c in legacy.prepare(forDrawingPages:NSRange(location:0,length:0));for p in 0..<max(legacy.numberOfPages,1){c.beginPage();legacy.drawPage(at:p,in:paper)}}
            let (preview,pixels,pages)=try inspect(pdf)
            let (_,oldPixels,_)=try inspect(old)
            guard pixels>500,pages==1 else{throw StationAPIError.message("PDF logo pixels missing: \(pixels), pages: \(pages)")}
            try pdf.write(to:folder.appendingPathComponent("invoice122-proof.pdf"))
            try preview.pngData()!.write(to:folder.appendingPathComponent("invoice122-proof.png"))
            let result:[String:Any]=["fixture_only":true,"pages":pages,"yellow_logo_pixels":pixels,"legacy_yellow_pixels":oldPixels,"verified":"Rendered the generated PDF itself; logo is visible without any external image request"]
            try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys]).write(to:folder.appendingPathComponent("invoice122-proof.json"))
            try Data("PASS".utf8).write(to:folder.appendingPathComponent("invoice122-proof.done"))
            status="PASS · PDF logo verified"
        }catch{status="FAIL · \(error.localizedDescription)";try? Data(status.utf8).write(to:folder.appendingPathComponent("invoice122-proof.failed"))}
    }
    private func inspect(_ data:Data)throws->(UIImage,Int,Int){
        guard let provider=CGDataProvider(data:data as CFData),let pdf=CGPDFDocument(provider),let page=pdf.page(at:1) else{throw StationAPIError.message("Invalid generated PDF")}
        let bounds=page.getBoxRect(.mediaBox)
        let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=true;format.preferredRange = .standard
        let preview=UIGraphicsImageRenderer(bounds:bounds,format:format).image{c in UIColor.white.setFill();c.fill(bounds);c.cgContext.translateBy(x:0,y:bounds.height);c.cgContext.scaleBy(x:1,y:-1);c.cgContext.drawPDFPage(page)}
        let width=Int(bounds.width.rounded(.up)),height=Int(bounds.height.rounded(.up))
        var bytes=[UInt8](repeating:0,count:width*height*4)
        let count=bytes.withUnsafeMutableBytes{buffer->Int in
            guard let context=CGContext(data:buffer.baseAddress,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue|CGBitmapInfo.byteOrder32Big.rawValue),let cg=preview.cgImage else{return 0}
            context.draw(cg,in:CGRect(x:0,y:0,width:width,height:height))
            let b=buffer.bindMemory(to:UInt8.self)
            return stride(from:0,to:b.count,by:4).reduce(0){n,i in n+(b[i]>170 && b[i+1]>140 && b[i+2]<100 ? 1:0)}
        }
        return(preview,count,pdf.numberOfPages)
    }
}
#endif

@MainActor
private struct NativeAccountActions: View {
    @ObservedObject var model: StationAppModel
    let row: [String:Any]
    var body: some View {
        ScreenBase(textValue(row["full_name"])) {
            NativeCard { ValueLine(title:"الهاتف",value:textValue(row["phone"])); ValueLine(title:"الصلاحية",value:nativeChoice(textValue(row["role"]))) }
            ForEach(nativeServiceCatalog.filter { ["staff19.role","staff19.enabled","auth27.reset"].contains($0.id) && $0.roles.contains(model.role) }) { service in
                NavigationLink { NativeServiceScreen(model:model,service:service,context:row.merging(["customer_id":row["id"] ?? NSNull(),"expected_version":row["version"] ?? NSNull()]) { _,new in new }) } label: { NativeServiceLink(service:service) }.buttonStyle(.plain)
            }
        }
    }
}
private struct NativeOneTimePassword: View {
    let password: String
    @State private var visible=false
    var body: some View {
        NativeCard { VStack(alignment:.leading,spacing:12) {
            Text("كلمة مرور مؤقتة · تظهر مرة واحدة").font(.headline)
            if visible { Text(password).font(.system(.body,design:.monospaced)).textSelection(.enabled) }
            Button(visible ? "إخفاء كلمة المرور" : "عرض كلمة المرور") { visible.toggle() }
            Text("سلّمها لصاحب الحساب؛ سيُطلب منه تعيين كلمة مرور خاصة عند الدخول.").font(.caption).foregroundStyle(.secondary)
        } }
    }
}


private let nativeServiceCatalog: [NativeService] = (try? JSONDecoder().decode([NativeService].self, from: Data(#"""
[{"id":"api.chargers","title":"اتصال الشواحن","group":"إعدادات المحطة والسجلات","path":"/api/chargers","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"api.py:119"},{"id":"operations_api.archive_list","title":"الأرشيف","group":"إعدادات المحطة والسجلات","path":"/api/archive/{kind}","method":"GET","roles":["owner","manager"],"parameters":[{"name":"kind","kind":"choice","choices":["card","operator","customer"],"required":true,"location":"path","label":"النوع"},{"name":"archived","kind":"bool","nullable":false,"required":false,"location":"query","initial":false,"label":"مؤرشف"},{"name":"q","kind":"text","nullable":false,"required":false,"location":"query","initial":"","label":"البحث بالاسم أو الهاتف أو رقم السيارة"},{"name":"offset","kind":"integer","nullable":false,"required":false,"location":"query","initial":0,"label":"بدء النتائج من"}],"fields":[],"file":false,"source":"operations_api.py:43"},{"id":"admin_api.station","title":"بيانات المحطة","group":"إعدادات المحطة والسجلات","path":"/api/station","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"admin_api.py:130"},{"id":"admin_api.tariffs","title":"تعرفة الشحن","group":"إعدادات المحطة والسجلات","path":"/api/tariffs","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"admin_api.py:206"},{"id":"api.connectors","title":"حالة المنافذ","group":"إعدادات المحطة والسجلات","path":"/api/connectors","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"api.py:123"},{"id":"admin_api.history","title":"سجل تدقيق الإدارة","group":"إعدادات المحطة والسجلات","path":"/api/audit","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"admin_api.py:257"},{"id":"equipment21.notifications","title":"طلبات وإشعارات الإدارة","group":"إعدادات المحطة والسجلات","path":"/staff/notifications","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"equipment21.py:48"},{"id":"api.live","title":"قراءات الجلسات النشطة","group":"إعدادات المحطة والسجلات","path":"/api/live","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"api.py:176"},{"id":"staff19.dashboard","title":"لوحة العمل","group":"إعدادات المحطة والسجلات","path":"/staff/dashboard","method":"GET","roles":["owner","manager","attendant","accountant"],"parameters":[],"fields":[],"file":false,"source":"staff19.py:237"},{"id":"operations_api.attempts","title":"محاولات استخدام البطاقات","group":"إعدادات المحطة والسجلات","path":"/api/access-attempts","method":"GET","roles":["owner","manager"],"parameters":[{"name":"start","kind":"datetime","nullable":true,"required":false,"location":"query","initial":null,"label":"من وقت"},{"name":"end","kind":"datetime","nullable":true,"required":false,"location":"query","initial":null,"label":"إلى وقت"},{"name":"q","kind":"text","nullable":false,"required":false,"location":"query","initial":"","label":"البحث بالاسم أو الهاتف أو رقم السيارة"},{"name":"offset","kind":"integer","nullable":false,"required":false,"location":"query","initial":0,"label":"بدء النتائج من"}],"fields":[],"file":false,"source":"operations_api.py:78"},{"id":"api.overview","title":"ملخص المحطة","group":"إعدادات المحطة والسجلات","path":"/api/overview","method":"GET","roles":["owner","manager"],"parameters":[{"name":"day","kind":"date","nullable":true,"required":false,"location":"query","initial":null,"label":"اليوم"}],"fields":[],"file":false,"source":"api.py:104"},{"id":"operations_api.archive_set","title":"أرشفة أو استعادة سجل","group":"إعدادات المحطة والسجلات","path":"/api/archive/{kind}/{identifier}","method":"PUT","roles":["owner","manager"],"parameters":[{"name":"kind","kind":"choice","choices":["card","operator","customer"],"required":true,"location":"path","label":"النوع"},{"name":"identifier","kind":"text","nullable":false,"required":true,"location":"path","label":"رقم السجل"}],"fields":[{"name":"archived","kind":"bool","nullable":false,"required":true,"label":"مؤرشف"}],"file":false,"source":"operations_api.py:49"},{"id":"admin_api.add_tariff","title":"إضافة تعرفة","group":"إعدادات المحطة والسجلات","path":"/api/tariffs","method":"POST","roles":["owner","manager"],"parameters":[],"fields":[{"name":"name","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":100,"label":"الاسم"},{"name":"periods","kind":"array","children":[{"name":"item","required":true,"kind":"object","children":[{"name":"start_minute","kind":"integer","nullable":false,"required":true,"ge":0,"lt":1440,"label":"بداية الفترة بالدقائق من منتصف الليل"},{"name":"end_minute","kind":"integer","nullable":false,"required":true,"gt":0,"le":1440,"label":"نهاية الفترة بالدقائق من منتصف الليل"},{"name":"price_jod","kind":"text","nullable":false,"required":true,"max_length":10,"label":"السعر بالدينار"},{"name":"label","kind":"text","nullable":false,"required":false,"max_length":60,"initial":"","label":"التسمية"}],"label":"البند"}],"required":true,"min_length":1,"max_length":48,"label":"فترات التسعير"}],"file":false,"source":"admin_api.py:209"},{"id":"admin_api.save_station","title":"تعديل بيانات المحطة","group":"إعدادات المحطة والسجلات","path":"/api/station","method":"PUT","roles":["owner","manager"],"parameters":[],"fields":[{"name":"name","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":100,"label":"الاسم"},{"name":"address","kind":"text","nullable":false,"required":false,"max_length":250,"initial":"","label":"العنوان"},{"name":"phone","kind":"text","nullable":false,"required":false,"max_length":40,"initial":"","label":"رقم الهاتف"},{"name":"tax_number","kind":"text","nullable":true,"required":false,"max_length":80,"initial":null,"label":"الرقم الضريبي"},{"name":"registration_number","kind":"text","nullable":true,"required":false,"max_length":80,"initial":null,"label":"رقم التسجيل"},{"name":"invoice_footer","kind":"text","nullable":true,"required":false,"max_length":250,"initial":null,"label":"تذييل الفاتورة"}],"file":false,"source":"admin_api.py:133"},{"id":"load_api96.read","title":"حالة التحكم بالأحمال","group":"الأحمال والطوارئ","path":"/api/load-control","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"load_api96.py:52"},{"id":"load_monitor93.load_monitor","title":"مراقبة قدرة المحطة","group":"الأحمال والطوارئ","path":"/api/load-monitor","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"load_monitor93.py:68"},{"id":"load_api96.device","title":"إعداد واعتماد التحكم بالماكينة","group":"الأحمال والطوارئ","path":"/api/load-control/devices/{charger}","method":"PUT","roles":["owner","manager"],"parameters":[{"name":"charger","kind":"text","nullable":false,"required":true,"location":"path","label":"الماكينة"}],"fields":[{"name":"rated_kw","kind":"number","nullable":false,"required":true,"gt":0,"le":1000,"label":"القدرة الاسمية kW"},{"name":"approved","kind":"bool","nullable":false,"required":false,"initial":false,"label":"معتمد"},{"name":"physically_verified","kind":"bool","nullable":false,"required":false,"initial":false,"label":"تحققت من تطبيق الحد على كامل الماكينة"},{"name":"stack_level","kind":"integer","nullable":false,"required":false,"ge":0,"le":100,"initial":0,"label":"مستوى ملف القدرة المحجوز"},{"name":"exclusive_control","kind":"bool","nullable":false,"required":false,"initial":false,"label":"أؤكد أن المستوى مخصص لهذا النظام"}],"file":false,"source":"load_api96.py:98"},{"id":"load_api96.configure","title":"إعدادات أحمال الموقع","group":"الأحمال والطوارئ","path":"/api/load-control/config","method":"PUT","roles":["owner","manager"],"parameters":[],"fields":[{"name":"revision","kind":"integer","nullable":false,"required":true,"ge":1,"label":"نسخة إعدادات الموقع"},{"name":"enabled","kind":"bool","nullable":false,"required":false,"initial":false,"label":"مفعّل"},{"name":"block_starts","kind":"bool","nullable":false,"required":false,"initial":true,"label":"منع بدء جلسات جديدة عند الخطر"},{"name":"reduce_power","kind":"bool","nullable":false,"required":false,"initial":false,"label":"تخفيض قدرة الماكينات المعتمدة"},{"name":"stop_latest","kind":"bool","nullable":false,"required":false,"initial":false,"label":"إيقاف آخر جلسة إذا استمر الخطر"},{"name":"transformer_kva","kind":"number","nullable":false,"required":false,"ge":10,"le":100000,"initial":1000,"label":"قدرة المحول kVA"},{"name":"line_voltage","kind":"number","nullable":false,"required":false,"ge":200,"le":690,"initial":400,"label":"جهد الخط بين الفازات V"},{"name":"aux_amps","kind":"number","nullable":false,"required":false,"ge":0,"le":10000,"initial":100,"label":"احتياط أحمال المحطة A"},{"name":"aux_phase","kind":"choice","choices":["L1","L2","L3","ALL"],"required":false,"initial":"L1","label":"فاز الحمل الاحتياطي"},{"name":"efficiency","kind":"number","nullable":false,"required":false,"ge":0.5,"le":1,"initial":0.94,"label":"كفاءة الشواحن"},{"name":"power_factor","kind":"number","nullable":false,"required":false,"ge":0.5,"le":1,"initial":0.98,"label":"معامل القدرة"},{"name":"warning_pct","kind":"number","nullable":false,"required":false,"ge":5,"le":95,"initial":70,"label":"التنبيه عند نسبة %"},{"name":"danger_pct","kind":"number","nullable":false,"required":false,"ge":10,"le":95,"initial":80,"label":"التدخل عند نسبة %"},{"name":"confirm_seconds","kind":"integer","nullable":false,"required":false,"ge":10,"le":300,"initial":30,"label":"مدة تأكيد الحمل بالثواني"},{"name":"stop_delay_seconds","kind":"integer","nullable":false,"required":false,"ge":30,"le":600,"initial":60,"label":"الانتظار قبل إيقاف آخر جلسة بالثواني"},{"name":"cap_kw","kind":"number","nullable":false,"required":false,"ge":10,"le":500,"initial":120,"label":"حد قدرة الماكينة كاملة kW"}],"file":false,"source":"load_api96.py:64"},{"id":"load_api96.restore","title":"العودة للمراقبة واستعادة القدرة","group":"الأحمال والطوارئ","path":"/api/load-control/restore","method":"POST","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"load_api96.py:80"},{"id":"load_api96.test","title":"تجربة تخفيض لمدة ثلاث دقائق","group":"الأحمال والطوارئ","path":"/api/load-control/devices/{charger}/test","method":"POST","roles":["owner","manager"],"parameters":[{"name":"charger","kind":"text","nullable":false,"required":true,"location":"path","label":"الماكينة"}],"fields":[{"name":"confirmed","kind":"bool","nullable":false,"required":true,"label":"أؤكد تنفيذ هذا الإجراء"}],"file":false,"source":"load_api96.py:117"},{"id":"load_api96.rating","title":"قدرة ماكينة كاملة","group":"الأحمال والطوارئ","path":"/api/load-control/devices/{charger}/rating","method":"PUT","roles":["owner","manager"],"parameters":[{"name":"charger","kind":"text","nullable":false,"required":true,"location":"path","label":"الماكينة"}],"fields":[{"name":"rated_kw","kind":"number","nullable":false,"required":true,"gt":0,"le":1000,"label":"القدرة الاسمية kW"}],"file":false,"source":"load_api96.py:87"},{"id":"customer_features38.admin_products","title":"إدارة الخدمات والمنتجات","group":"الإعلانات والخدمات","path":"/api/products","method":"GET","roles":["owner"],"parameters":[],"fields":[],"file":false,"source":"customer_features38.py:283"},{"id":"customer_features38.list_announcements","title":"الإعلانات","group":"الإعلانات والخدمات","path":"/api/announcements","method":"GET","roles":["owner"],"parameters":[],"fields":[],"file":false,"source":"customer_features38.py:199"},{"id":"customer_features38.customer_announcements","title":"الإعلانات والإشعارات","group":"الإعلانات والخدمات","path":"/customer/announcements","method":"GET","roles":["customer","customer_vip"],"parameters":[],"fields":[],"file":false,"source":"customer_features38.py:138"},{"id":"customer_features38.products","title":"الخدمات والمنتجات","group":"الإعلانات والخدمات","path":"/customer/products","method":"GET","roles":["customer","customer_vip"],"parameters":[],"fields":[],"file":false,"source":"customer_features38.py:194"},{"id":"workflow68.feedback_queue","title":"شكاوى الزبائن واقتراحاتهم","group":"الإعلانات والخدمات","path":"/api/customer-feedback","method":"GET","roles":["owner","manager"],"parameters":[{"name":"status","kind":"choice","choices":["new","in_progress","resolved"],"nullable":true,"required":false,"location":"query","initial":null,"label":"الحالة"}],"fields":[],"file":false,"source":"workflow68.py:145"},{"id":"workflow68.my_feedback","title":"متابعة شكواي واقتراحاتي","group":"الإعلانات والخدمات","path":"/customer/feedback","method":"GET","roles":["customer","customer_vip"],"parameters":[],"fields":[],"file":false,"source":"workflow68.py:141"},{"id":"customer_features38.send_announcement","title":"إرسال إعلان للزبائن","group":"الإعلانات والخدمات","path":"/api/announcements","method":"POST","roles":["owner"],"parameters":[],"fields":[{"name":"title","kind":"text","nullable":false,"required":true,"min_length":2,"max_length":100,"label":"العنوان"},{"name":"body","kind":"text","nullable":false,"required":true,"min_length":2,"max_length":1000,"label":"نص الإعلان"}],"file":false,"source":"customer_features38.py:205"},{"id":"workflow68.submit_feedback","title":"إرسال شكوى أو اقتراح","group":"الإعلانات والخدمات","path":"/customer/feedback","method":"POST","roles":["customer","customer_vip"],"parameters":[],"fields":[{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"},{"name":"kind","kind":"choice","choices":["complaint","suggestion","other"],"required":true,"label":"النوع"},{"name":"message","kind":"text","nullable":false,"required":true,"min_length":5,"max_length":3000,"label":"الرسالة"}],"file":false,"source":"workflow68.py:130"},{"id":"customer_features38.add_product","title":"إضافة خدمة أو منتج","group":"الإعلانات والخدمات","path":"/api/products","method":"POST","roles":["owner"],"parameters":[],"fields":[{"name":"name","kind":"text","nullable":false,"required":true,"min_length":2,"max_length":100,"label":"الاسم"},{"name":"description","kind":"text","nullable":false,"required":false,"max_length":1000,"initial":"","label":"الوصف"},{"name":"price_jod","kind":"number","nullable":true,"required":false,"ge":0,"le":1000000,"initial":null,"label":"السعر بالدينار"},{"name":"available","kind":"bool","nullable":false,"required":false,"initial":true,"label":"متوفر"},{"name":"sort_order","kind":"integer","nullable":false,"required":false,"ge":-100000,"le":100000,"initial":0,"label":"ترتيب العرض"}],"file":false,"source":"customer_features38.py:288"},{"id":"workflow68.resend_announcement","title":"إعادة إرسال إعلان","group":"الإعلانات والخدمات","path":"/api/announcements/{announcement_id}/resend","method":"POST","roles":["owner"],"parameters":[{"name":"announcement_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الإعلان"}],"fields":[],"file":false,"source":"workflow68.py:160"},{"id":"workflow68.update_feedback","title":"الرد على شكوى أو اقتراح","group":"الإعلانات والخدمات","path":"/api/customer-feedback/{feedback_id}/update","method":"POST","roles":["owner","manager"],"parameters":[{"name":"feedback_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الملاحظة"}],"fields":[{"name":"status","kind":"choice","choices":["in_progress","resolved"],"required":true,"label":"الحالة"},{"name":"staff_note","kind":"text","nullable":false,"required":false,"max_length":1000,"initial":"","label":"ملاحظة الموظف"}],"file":false,"source":"workflow68.py:151"},{"id":"customer_features38.edit_product","title":"تعديل خدمة أو منتج","group":"الإعلانات والخدمات","path":"/api/products/{product_id}","method":"PUT","roles":["owner"],"parameters":[{"name":"product_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"المنتج"}],"fields":[{"name":"name","kind":"text","nullable":false,"required":true,"min_length":2,"max_length":100,"label":"الاسم"},{"name":"description","kind":"text","nullable":false,"required":false,"max_length":1000,"initial":"","label":"الوصف"},{"name":"price_jod","kind":"number","nullable":true,"required":false,"ge":0,"le":1000000,"initial":null,"label":"السعر بالدينار"},{"name":"available","kind":"bool","nullable":false,"required":false,"initial":true,"label":"متوفر"},{"name":"sort_order","kind":"integer","nullable":false,"required":false,"ge":-100000,"le":100000,"initial":0,"label":"ترتيب العرض"}],"file":false,"source":"customer_features38.py:297"},{"id":"customer_features38.read_announcement","title":"تعليم إعلان كمقروء","group":"الإعلانات والخدمات","path":"/customer/announcements/{announcement_id}/read","method":"POST","roles":["customer","customer_vip"],"parameters":[{"name":"announcement_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الإعلان"}],"fields":[],"file":false,"source":"customer_features38.py:145"},{"id":"workflow68.delete_announcement","title":"حذف إعلان","group":"الإعلانات والخدمات","path":"/api/announcements/{announcement_id}","method":"DELETE","roles":["owner"],"parameters":[{"name":"announcement_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الإعلان"}],"fields":[],"file":false,"source":"workflow68.py:180"},{"id":"customer_features38.delete_product","title":"حذف خدمة أو منتج","group":"الإعلانات والخدمات","path":"/api/products/{product_id}","method":"DELETE","roles":["owner"],"parameters":[{"name":"product_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"المنتج"}],"fields":[],"file":false,"source":"customer_features38.py:307"},{"id":"api.sessions","title":"أحدث الجلسات","group":"الجلسات والتقارير والفواتير","path":"/api/sessions","method":"GET","roles":["owner","manager"],"parameters":[{"name":"limit","kind":"integer","nullable":false,"required":false,"location":"query","initial":50,"label":"عدد النتائج"},{"name":"offset","kind":"integer","nullable":false,"required":false,"location":"query","initial":0,"label":"بدء النتائج من"},{"name":"status","kind":"text","nullable":true,"required":false,"location":"query","initial":null,"label":"الحالة"},{"name":"q","kind":"text","nullable":false,"required":false,"location":"query","initial":"","label":"البحث بالاسم أو الهاتف أو رقم السيارة"},{"name":"date_from","kind":"date","nullable":true,"required":false,"location":"query","initial":null,"label":"من تاريخ"},{"name":"date_to","kind":"date","nullable":true,"required":false,"location":"query","initial":null,"label":"إلى تاريخ"}],"fields":[],"file":false,"source":"api.py:144"},{"id":"staff19.history","title":"الجلسات والفواتير","group":"الجلسات والتقارير والفواتير","path":"/staff/orders","method":"GET","roles":["owner","manager","accountant","attendant"],"parameters":[{"name":"start","kind":"datetime","nullable":true,"required":false,"location":"query","initial":null,"label":"من وقت"},{"name":"end","kind":"datetime","nullable":true,"required":false,"location":"query","initial":null,"label":"إلى وقت"},{"name":"q","kind":"text","nullable":false,"required":false,"location":"query","initial":"","label":"البحث بالاسم أو الهاتف أو رقم السيارة"},{"name":"operator_id","kind":"integer","nullable":true,"required":false,"location":"query","initial":null,"label":"الموظف"},{"name":"charger_id","kind":"text","nullable":true,"required":false,"location":"query","initial":null,"label":"الماكينة"},{"name":"connector_id","kind":"integer","nullable":true,"required":false,"location":"query","initial":null,"label":"رقم الفرد"},{"name":"status","kind":"text","nullable":true,"required":false,"location":"query","initial":null,"label":"الحالة"},{"name":"payment","kind":"text","nullable":true,"required":false,"location":"query","initial":null,"label":"حالة الدفع"},{"name":"offset","kind":"integer","nullable":false,"required":false,"location":"query","initial":0,"label":"بدء النتائج من"}],"fields":[],"file":false,"source":"staff19.py:263"},{"id":"admin_api.finance","title":"الملخص المالي","group":"الجلسات والتقارير والفواتير","path":"/api/finance","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"admin_api.py:231"},{"id":"staff19.details","title":"تفاصيل جلسة","group":"الجلسات والتقارير والفواتير","path":"/staff/orders/{session_id}","method":"GET","roles":["owner","manager","accountant","attendant"],"parameters":[{"name":"session_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الجلسة"}],"fields":[],"file":false,"source":"staff19.py:274"},{"id":"admin_api.invoice","title":"تفاصيل فاتورة","group":"الجلسات والتقارير والفواتير","path":"/api/invoices/{session_id}","method":"GET","roles":["owner","manager"],"parameters":[{"name":"session_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الجلسة"}],"fields":[],"file":false,"source":"admin_api.py:218"},{"id":"accounting_api.customer_invoice","title":"تفاصيل فاتورتي","group":"الجلسات والتقارير والفواتير","path":"/customer/invoices/{session_id}","method":"GET","roles":["customer","customer_vip"],"parameters":[{"name":"session_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الجلسة"}],"fields":[],"file":false,"source":"accounting_api.py:493"},{"id":"api.trend","title":"تقرير الطاقة والأحمال","group":"الجلسات والتقارير والفواتير","path":"/api/trend","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"api.py:221"},{"id":"api.export_sessions","title":"تنزيل سجل الجلسات","group":"الجلسات والتقارير والفواتير","path":"/api/sessions/export","method":"GET","roles":["owner","manager"],"parameters":[{"name":"status","kind":"text","nullable":true,"required":false,"location":"query","initial":null,"label":"الحالة"},{"name":"q","kind":"text","nullable":false,"required":false,"location":"query","initial":"","label":"البحث بالاسم أو الهاتف أو رقم السيارة"},{"name":"date_from","kind":"date","nullable":true,"required":false,"location":"query","initial":null,"label":"من تاريخ"},{"name":"date_to","kind":"date","nullable":true,"required":false,"location":"query","initial":null,"label":"إلى تاريخ"}],"fields":[],"file":true,"source":"api.py:157"},{"id":"operations_api.report","title":"كشف الجلسات المفصل","group":"الجلسات والتقارير والفواتير","path":"/api/orders13","method":"GET","roles":["owner","manager"],"parameters":[{"name":"start","kind":"datetime","nullable":true,"required":false,"location":"query","initial":null,"label":"من وقت"},{"name":"end","kind":"datetime","nullable":true,"required":false,"location":"query","initial":null,"label":"إلى وقت"},{"name":"q","kind":"text","nullable":false,"required":false,"location":"query","initial":"","label":"البحث بالاسم أو الهاتف أو رقم السيارة"},{"name":"operator_id","kind":"integer","nullable":true,"required":false,"location":"query","initial":null,"label":"الموظف"},{"name":"customer_id","kind":"integer","nullable":true,"required":false,"location":"query","initial":null,"label":"الزبون"},{"name":"charger_id","kind":"text","nullable":true,"required":false,"location":"query","initial":null,"label":"الماكينة"},{"name":"connector_id","kind":"integer","nullable":true,"required":false,"location":"query","initial":null,"label":"رقم الفرد"},{"name":"status","kind":"choice","choices":["active","completed","needs_review"],"nullable":true,"required":false,"location":"query","initial":null,"label":"الحالة"},{"name":"payment","kind":"choice","choices":["prepaid","employee_due","active","review","unconfirmed"],"nullable":true,"required":false,"location":"query","initial":null,"label":"حالة الدفع"},{"name":"limit","kind":"integer","nullable":false,"required":false,"location":"query","initial":50,"label":"عدد النتائج"},{"name":"offset","kind":"integer","nullable":false,"required":false,"location":"query","initial":0,"label":"بدء النتائج من"},{"name":"export","kind":"bool","nullable":false,"required":false,"location":"query","initial":false,"label":"تنزيل التقرير"}],"fields":[],"file":false,"source":"operations_api.py:56"},{"id":"enterprise_api.admin_invoice_print","title":"مشاركة فاتورة الإدارة","group":"الجلسات والتقارير والفواتير","path":"/api/invoices/{session_id}/print","method":"GET","roles":["owner","manager"],"parameters":[{"name":"session_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الجلسة"}],"fields":[],"file":true,"source":"enterprise_api.py:91"},{"id":"enterprise_api.customer_invoice_print","title":"مشاركة فاتورتي","group":"الجلسات والتقارير والفواتير","path":"/customer/invoices/{session_id}/print","method":"GET","roles":["customer","customer_vip"],"parameters":[{"name":"session_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الجلسة"}],"fields":[],"file":true,"source":"enterprise_api.py:94"},{"id":"staff19.transfer","title":"تحويل مسؤولية جلسة","group":"الجلسات والتقارير والفواتير","path":"/staff/orders/{session_id}/transfer","method":"POST","roles":["owner","manager"],"parameters":[{"name":"session_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الجلسة"}],"fields":[{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"},{"name":"operator_id","kind":"integer","nullable":false,"required":true,"gt":0,"label":"الموظف"},{"name":"expected_version","kind":"integer","nullable":false,"required":true,"ge":1,"label":"نسخة السجل"},{"name":"reason","kind":"text","nullable":false,"required":true,"min_length":3,"max_length":500,"label":"السبب"}],"file":false,"source":"staff19.py:311"},{"id":"accounting_api.bill_review","title":"تسوية فاتورة","group":"الجلسات والتقارير والفواتير","path":"/api/billing-review/{session_id}","method":"POST","roles":["owner","manager"],"parameters":[{"name":"session_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الجلسة"}],"fields":[{"name":"amount_jod","kind":"text","nullable":false,"required":true,"max_length":20,"label":"المبلغ د.أ"},{"name":"reason","kind":"text","nullable":false,"required":true,"min_length":10,"max_length":1000,"label":"السبب"},{"name":"confirmed","kind":"bool","nullable":false,"required":false,"initial":false,"label":"أؤكد تنفيذ هذا الإجراء"}],"file":false,"source":"accounting_api.py:373"},{"id":"staff19.stop","title":"طلب إيقاف جلسة","group":"الجلسات والتقارير والفواتير","path":"/staff/orders/{session_id}/stop","method":"POST","roles":["owner","manager","attendant"],"parameters":[{"name":"session_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الجلسة"}],"fields":[{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"}],"file":false,"source":"staff19.py:282"},{"id":"qr_api.stop","title":"طلب إيقاف سيارتي","group":"الجلسات والتقارير والفواتير","path":"/customer/sessions/{session_id}/stop","method":"POST","roles":["customer","customer_vip"],"parameters":[{"name":"session_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الجلسة"}],"fields":[{"name":"command_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الأمر"}],"file":false,"source":"qr_api.py:114"},{"id":"enterprise_api.booking_capacity","title":"السعة المتاحة للحجز","group":"الحجوزات","path":"/public/booking-capacity","method":"GET","roles":["customer","customer_vip"],"parameters":[{"name":"connector_type","kind":"choice","nullable":false,"required":true,"location":"query","initial":null,"label":"نوع الشحن","choices":["GBT","CCS1","CCS2","NACS","Type2"]},{"name":"starts_at","kind":"datetime","nullable":true,"required":false,"location":"query","initial":null,"label":"وقت البداية"},{"name":"duration_minutes","kind":"integer","nullable":false,"required":false,"location":"query","initial":60,"label":"المدة بالدقائق"}],"fields":[],"file":false,"source":"enterprise_api.py:394"},{"id":"enterprise_api.my_bookings","title":"حجوزاتي","group":"الحجوزات","path":"/customer/bookings","method":"GET","roles":["customer","customer_vip"],"parameters":[],"fields":[],"file":false,"source":"enterprise_api.py:390"},{"id":"enterprise_api.booking_admin","title":"كل الحجوزات","group":"الحجوزات","path":"/api/bookings","method":"GET","roles":["owner","manager"],"parameters":[{"name":"status","kind":"choice","choices":["confirmed","cancelled","completed","no_show"],"nullable":true,"required":false,"location":"query","initial":null,"label":"الحالة"},{"name":"limit","kind":"integer","nullable":false,"required":false,"location":"query","initial":100,"label":"عدد النتائج"}],"fields":[],"file":false,"source":"enterprise_api.py:111"},{"id":"enterprise_api.booking_cancel","title":"إلغاء حجز","group":"الحجوزات","path":"/customer/bookings/{booking_id}/cancel","method":"POST","roles":["customer","customer_vip"],"parameters":[{"name":"booking_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الحجز"}],"fields":[],"file":false,"source":"enterprise_api.py:434"},{"id":"enterprise_api.booking_status","title":"تحديث حالة حجز","group":"الحجوزات","path":"/api/bookings/{booking_id}/status","method":"POST","roles":["owner","manager"],"parameters":[{"name":"booking_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الحجز"}],"fields":[{"name":"status","kind":"choice","required":true,"choices":["completed","cancelled","no_show"],"label":"الحالة"}],"file":false,"source":"enterprise_api.py:119"},{"id":"enterprise_api.booking_create","title":"حجز موعد شحن","group":"الحجوزات","path":"/customer/bookings","method":"POST","roles":["customer","customer_vip"],"parameters":[],"fields":[{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"},{"name":"connector_type","kind":"choice","nullable":false,"required":true,"min_length":1,"max_length":50,"label":"نوع الشحن","choices":["GBT","CCS1","CCS2","NACS","Type2"]},{"name":"starts_at","kind":"datetime","nullable":false,"required":true,"label":"وقت البداية"},{"name":"duration_minutes","kind":"integer","nullable":false,"required":true,"ge":30,"le":120,"label":"المدة بالدقائق"},{"name":"vehicle_id","kind":"integer","nullable":true,"required":false,"gt":0,"initial":null,"label":"السيارة"},{"name":"note","kind":"text","nullable":false,"required":false,"max_length":200,"initial":"","label":"ملاحظة"}],"file":false,"source":"enterprise_api.py:404"},{"id":"staff19.accounts","title":"الحسابات والصلاحيات","group":"الحسابات وطلبات البيانات","path":"/staff/accounts","method":"GET","roles":["owner","manager"],"parameters":[{"name":"q","kind":"text","nullable":false,"required":false,"location":"query","initial":"","label":"البحث بالاسم أو الهاتف أو رقم السيارة"}],"fields":[],"file":false,"source":"staff19.py:169"},{"id":"auth27.status","title":"حالة إعادة ضبط كلمة المرور","group":"الحسابات وطلبات البيانات","path":"/auth/password-reset-status","method":"GET","roles":["guest"],"parameters":[],"fields":[],"file":false,"source":"auth27.py:128"},{"id":"accounting_api.portal","title":"حسابي وجلساتي","group":"الحسابات وطلبات البيانات","path":"/customer/portal","method":"GET","roles":["customer","customer_vip"],"parameters":[],"fields":[],"file":false,"source":"accounting_api.py:406"},{"id":"customer_features38.requests","title":"طلبات تعديل بيانات الزبائن","group":"الحسابات وطلبات البيانات","path":"/api/profile-change-requests","method":"GET","roles":["owner"],"parameters":[{"name":"status","kind":"text","nullable":false,"required":false,"location":"query","initial":"pending","label":"الحالة"}],"fields":[],"file":false,"source":"customer_features38.py:228"},{"id":"staff19.customer_registration_requests","title":"طلبات تفعيل حسابات الزبائن","group":"الحسابات وطلبات البيانات","path":"/staff/customer-registration-requests","method":"GET","roles":["attendant"],"parameters":[],"fields":[],"file":false,"source":"staff19.py:123"},{"id":"customer_api.customers","title":"طلبات وحسابات الزبائن","group":"الحسابات وطلبات البيانات","path":"/api/customers","method":"GET","roles":["owner","manager"],"parameters":[{"name":"status","kind":"choice","choices":["pending","approved","rejected"],"nullable":true,"required":false,"location":"query","initial":null,"label":"الحالة"},{"name":"limit","kind":"integer","nullable":false,"required":false,"location":"query","initial":50,"label":"عدد النتائج"},{"name":"offset","kind":"integer","nullable":false,"required":false,"location":"query","initial":0,"label":"بدء النتائج من"},{"name":"q","kind":"text","nullable":true,"required":false,"location":"query","initial":null,"label":"البحث بالاسم أو الهاتف أو رقم السيارة"}],"fields":[],"file":false,"source":"customer_api.py:184"},{"id":"qr_api.status","title":"متابعة أوامر بدء الشحن","group":"الحسابات وطلبات البيانات","path":"/customer/qr-requests","method":"GET","roles":["customer","customer_vip"],"parameters":[],"fields":[],"file":false,"source":"qr_api.py:106"},{"id":"customer_features38.my_profile_requests","title":"متابعة طلبات تعديل البيانات","group":"الحسابات وطلبات البيانات","path":"/customer/profile-change-requests","method":"GET","roles":["customer","customer_vip"],"parameters":[],"fields":[],"file":false,"source":"customer_features38.py:189"},{"id":"auth27.reset","title":"إصدار كلمة مرور مؤقتة لحساب","group":"الحسابات وطلبات البيانات","path":"/owner/accounts/{customer_id}/reset-password","method":"POST","roles":["owner"],"parameters":[{"name":"customer_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الزبون"}],"fields":[{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"}],"file":false,"source":"auth27.py:106"},{"id":"customer_api.register","title":"إنشاء حساب جديد","group":"الحسابات وطلبات البيانات","path":"/auth/register","method":"POST","roles":["guest"],"parameters":[],"fields":[{"name":"full_name","kind":"text","nullable":false,"required":true,"min_length":3,"max_length":100,"label":"الاسم الكامل"},{"name":"phone","kind":"text","nullable":false,"required":true,"min_length":8,"max_length":30,"label":"رقم الهاتف"},{"name":"plate_code","kind":"text","nullable":false,"required":false,"max_length":3,"initial":"","label":"ترميز اللوحة"},{"name":"plate_number","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":25,"label":"رقم اللوحة"},{"name":"vehicle_type","kind":"text","nullable":false,"required":true,"min_length":2,"max_length":100,"label":"نوع السيارة"},{"name":"password","kind":"text","nullable":false,"required":true,"min_length":8,"max_length":128,"label":"كلمة المرور"},{"name":"password_confirmation","kind":"text","nullable":false,"required":true,"min_length":8,"max_length":128,"label":"تأكيد كلمة المرور"}],"file":false,"source":"customer_api.py:151"},{"id":"staff19.role","title":"تعديل صلاحية حساب","group":"الحسابات وطلبات البيانات","path":"/staff/accounts/{customer_id}/role","method":"PUT","roles":["owner","manager"],"parameters":[{"name":"customer_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الزبون"}],"fields":[{"name":"role","kind":"choice","choices":["customer","customer_vip","manager","accountant","attendant"],"required":true,"label":"الصلاحية"},{"name":"operator_id","kind":"integer","nullable":true,"required":false,"gt":0,"initial":null,"label":"الموظف"},{"name":"expected_version","kind":"integer","nullable":false,"required":true,"ge":0,"label":"نسخة السجل"}],"file":false,"source":"staff19.py:178"},{"id":"auth27.complete","title":"تعيين كلمة مرور دائمة","group":"الحسابات وطلبات البيانات","path":"/auth/complete-password-reset","method":"POST","roles":["guest"],"parameters":[],"fields":[{"name":"new_password","kind":"text","nullable":false,"required":true,"min_length":8,"max_length":128,"label":"كلمة المرور الجديدة"},{"name":"confirmation","kind":"text","nullable":false,"required":true,"min_length":8,"max_length":128,"label":"تأكيد كلمة المرور الجديدة"}],"file":false,"source":"auth27.py:138"},{"id":"accounting_api.customer_password","title":"تغيير كلمة المرور","group":"الحسابات وطلبات البيانات","path":"/customer/change-password","method":"POST","roles":["customer","customer_vip","manager","accountant","attendant"],"parameters":[],"fields":[{"name":"current_password","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":128,"label":"كلمة المرور الحالية"},{"name":"new_password","kind":"text","nullable":false,"required":true,"min_length":8,"max_length":128,"label":"كلمة المرور الجديدة"},{"name":"confirmation","kind":"text","nullable":false,"required":true,"min_length":8,"max_length":128,"label":"تأكيد كلمة المرور الجديدة"}],"file":false,"source":"accounting_api.py:194"},{"id":"accounting_api.admin_password","title":"تغيير كلمة مرور الإدارة","group":"الحسابات وطلبات البيانات","path":"/auth/change-password","method":"POST","roles":["owner"],"parameters":[],"fields":[{"name":"current_password","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":128,"label":"كلمة المرور الحالية"},{"name":"new_password","kind":"text","nullable":false,"required":true,"min_length":8,"max_length":128,"label":"كلمة المرور الجديدة"},{"name":"confirmation","kind":"text","nullable":false,"required":true,"min_length":8,"max_length":128,"label":"تأكيد كلمة المرور الجديدة"}],"file":false,"source":"accounting_api.py:184"},{"id":"staff19.enabled","title":"تفعيل حساب أو إيقافه","group":"الحسابات وطلبات البيانات","path":"/staff/accounts/{customer_id}/enabled","method":"PUT","roles":["owner","manager"],"parameters":[{"name":"customer_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الزبون"}],"fields":[{"name":"enabled","kind":"bool","nullable":false,"required":true,"label":"مفعّل"},{"name":"expected_version","kind":"integer","nullable":false,"required":true,"ge":0,"label":"نسخة السجل"}],"file":false,"source":"staff19.py:201"},{"id":"staff19.activate_customer_registration","title":"تفعيل حساب بعد التحقق الميداني","group":"الحسابات وطلبات البيانات","path":"/staff/customer-registration-requests/{customer_id}/activate","method":"POST","roles":["attendant"],"parameters":[{"name":"customer_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الزبون"}],"fields":[{"name":"expected_status","kind":"choice","choices":["pending"],"required":false,"initial":"pending","label":"الحالة السابقة"},{"name":"verified_manually","kind":"bool","choices":["true"],"required":true,"label":"تحققت ميدانيًا من صاحب الحساب"},{"name":"admin_note","kind":"text","nullable":false,"required":false,"max_length":1000,"initial":"تم التحقق ميدانيًا","label":"ملاحظة الإدارة"}],"file":false,"source":"staff19.py:132"},{"id":"customer_features38.request_profile_change","title":"طلب تعديل الاسم والهاتف","group":"الحسابات وطلبات البيانات","path":"/customer/profile-change-requests","method":"POST","roles":["customer","customer_vip"],"parameters":[],"fields":[{"name":"full_name","kind":"text","nullable":false,"required":true,"min_length":3,"max_length":100,"label":"الاسم الكامل"},{"name":"phone","kind":"text","nullable":false,"required":true,"min_length":8,"max_length":30,"label":"رقم الهاتف"}],"file":false,"source":"customer_features38.py:151"},{"id":"customer_features38.review_profile","title":"مراجعة طلب تعديل بيانات","group":"الحسابات وطلبات البيانات","path":"/api/profile-change-requests/{request_id}/review","method":"POST","roles":["owner"],"parameters":[{"name":"request_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"رقم الطلب"}],"fields":[{"name":"status","kind":"choice","nullable":false,"required":true,"pattern":"^(approved|rejected)$","label":"الحالة","choices":["approved","rejected"]},{"name":"note","kind":"text","nullable":false,"required":false,"max_length":1000,"initial":"","label":"ملاحظة"}],"file":false,"source":"customer_features38.py:239"},{"id":"customer_api.review_customer","title":"مراجعة طلب حساب","group":"الحسابات وطلبات البيانات","path":"/api/customers/{customer_id}/review","method":"PUT","roles":["owner","manager"],"parameters":[{"name":"customer_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الزبون"}],"fields":[{"name":"status","kind":"choice","choices":["approved","rejected"],"required":true,"label":"الحالة"},{"name":"verified_manually","kind":"bool","nullable":false,"required":false,"initial":false,"label":"تحققت ميدانيًا من صاحب الحساب"},{"name":"admin_note","kind":"text","nullable":false,"required":false,"max_length":1000,"initial":"","label":"ملاحظة الإدارة"},{"name":"expected_status","kind":"choice","choices":["pending","approved","rejected"],"required":true,"label":"الحالة السابقة"}],"file":false,"source":"customer_api.py:198"},{"id":"queue22.staff_queue","title":"الدور الحالي والسابق","group":"الدور","path":"/staff/queue22","method":"GET","roles":["owner","manager","attendant"],"parameters":[{"name":"history","kind":"bool","nullable":false,"required":false,"location":"query","initial":false,"label":"إظهار السجل السابق"}],"fields":[],"file":false,"source":"queue22.py:59"},{"id":"queue22.public","title":"شاشة الدور","group":"الدور","path":"/public/queue","method":"GET","roles":["owner","manager","attendant","customer","customer_vip"],"parameters":[{"name":"number","kind":"integer","nullable":true,"required":false,"location":"query","initial":null,"label":"رقم الدور"},{"name":"day","kind":"text","nullable":true,"required":false,"location":"query","initial":null,"label":"اليوم"}],"fields":[],"file":false,"source":"queue22.py:35"},{"id":"queue24.ticket","title":"مشاركة تذكرة الدور","group":"الدور","path":"/staff/queue-ticket/{number}","method":"GET","roles":["owner","manager","attendant"],"parameters":[{"name":"number","kind":"integer","nullable":false,"required":true,"location":"path","label":"رقم الدور"}],"fields":[],"file":true,"source":"queue24.py:66"},{"id":"queue24.guest","title":"إضافة زائر للدور","group":"الدور","path":"/staff/queue/guest","method":"POST","roles":["owner","manager","attendant"],"parameters":[],"fields":[{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"},{"name":"connector_type","kind":"choice","nullable":false,"required":true,"min_length":1,"max_length":50,"label":"نوع الشحن","choices":["GBT","CCS1","CCS2","NACS","Type2"]},{"name":"display_name","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":100,"label":"الاسم الظاهر"}],"file":false,"source":"queue24.py:48"},{"id":"queue22.add","title":"إضافة زبون إلى الدور","group":"الدور","path":"/staff/queue22","method":"POST","roles":["owner","manager","attendant"],"parameters":[],"fields":[{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"},{"name":"connector_type","kind":"choice","nullable":false,"required":true,"min_length":1,"max_length":50,"label":"نوع الشحن","choices":["GBT","CCS1","CCS2","NACS","Type2"]},{"name":"customer_id","kind":"integer","nullable":true,"required":false,"gt":0,"initial":null,"label":"الزبون"},{"name":"id_tag","kind":"text","nullable":true,"required":false,"max_length":20,"initial":null,"label":"رقم البطاقة"},{"name":"display_name","kind":"text","nullable":false,"required":false,"max_length":100,"initial":"","label":"الاسم الظاهر"}],"file":false,"source":"queue22.py:69"},{"id":"queue24.resume","title":"إعادة رقم للدور","group":"الدور","path":"/staff/queue22/{number}/resume","method":"POST","roles":["owner","manager","attendant"],"parameters":[{"name":"number","kind":"integer","nullable":false,"required":true,"location":"path","label":"رقم الدور"}],"fields":[],"file":false,"source":"queue24.py:104"},{"id":"queue22.cancel_queue","title":"إلغاء رقم دور","group":"الدور","path":"/staff/queue22/{number}/cancel","method":"POST","roles":["owner","manager","attendant"],"parameters":[{"name":"number","kind":"integer","nullable":false,"required":true,"location":"path","label":"رقم الدور"}],"fields":[],"file":false,"source":"queue22.py:89"},{"id":"queue24.reset","title":"تصفير الدور","group":"الدور","path":"/staff/queue/reset","method":"POST","roles":["owner","manager"],"parameters":[],"fields":[{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"},{"name":"reason","kind":"text","nullable":false,"required":true,"min_length":3,"max_length":300,"label":"السبب"},{"name":"confirmed","kind":"bool","nullable":false,"required":false,"initial":false,"label":"أؤكد تنفيذ هذا الإجراء"}],"file":false,"source":"queue24.py:74"},{"id":"queue24.pause","title":"تعليق رقم دور","group":"الدور","path":"/staff/queue22/{number}/pause","method":"POST","roles":["owner","manager","attendant"],"parameters":[{"name":"number","kind":"integer","nullable":false,"required":true,"location":"path","label":"رقم الدور"}],"fields":[],"file":false,"source":"queue24.py:91"},{"id":"queue22.call","title":"نداء السيارة التالية","group":"الدور","path":"/staff/queue22/call","method":"POST","roles":["owner","manager","attendant"],"parameters":[],"fields":[{"name":"connector_type","kind":"choice","nullable":false,"required":true,"min_length":1,"max_length":50,"label":"نوع الشحن","choices":["GBT","CCS1","CCS2","NACS","Type2"]}],"file":false,"source":"queue22.py:80"},{"id":"vehicle_registry76.vehicle_registry_customers","title":"حسابات ربط السيارات","group":"السيارات والشواصي","path":"/api/vehicle-registry/customers","method":"GET","roles":["owner","manager"],"parameters":[{"name":"q","kind":"text","nullable":false,"required":false,"location":"query","initial":"","label":"البحث بالاسم أو الهاتف أو رقم السيارة"}],"fields":[],"file":false,"source":"vehicle_registry76.py:74"},{"id":"vehicle_registry76.vehicle_registry","title":"سجل السيارات والشواصي","group":"السيارات والشواصي","path":"/api/vehicle-registry","method":"GET","roles":["owner","manager"],"parameters":[{"name":"q","kind":"text","nullable":false,"required":false,"location":"query","initial":"","label":"البحث بالاسم أو الهاتف أو رقم السيارة"},{"name":"include_archived","kind":"bool","nullable":false,"required":false,"location":"query","initial":false,"label":"إظهار المؤرشف"}],"fields":[],"file":false,"source":"vehicle_registry76.py:13"},{"id":"accounting_api.mac_vehicles","title":"سيارات الشحن التلقائي","group":"السيارات والشواصي","path":"/api/mac-vehicles","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"accounting_api.py:145"},{"id":"vehicle_registry76.archive_vehicle","title":"أرشفة سيارة","group":"السيارات والشواصي","path":"/api/vehicle-registry/vehicles/{vehicle_id}/archive","method":"POST","roles":["owner","manager"],"parameters":[{"name":"vehicle_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"السيارة"}],"fields":[],"file":false,"source":"vehicle_registry76.py:210"},{"id":"vehicle_registry76.archive_mac_vehicle","title":"أرشفة شاصي","group":"السيارات والشواصي","path":"/api/vehicle-registry/mac/{vin}/archive","method":"POST","roles":["owner","manager"],"parameters":[{"name":"vin","kind":"text","nullable":false,"required":true,"location":"path","label":"رقم الشاصي"}],"fields":[],"file":false,"source":"vehicle_registry76.py:237"},{"id":"accounting_api.add_vehicle","title":"إضافة سيارة","group":"السيارات والشواصي","path":"/customer/vehicles","method":"POST","roles":["customer","customer_vip"],"parameters":[],"fields":[{"name":"plate_number","kind":"text","nullable":true,"required":false,"min_length":2,"max_length":25,"initial":null,"label":"رقم اللوحة"},{"name":"plate_code","kind":"text","nullable":true,"required":false,"max_length":3,"initial":null,"label":"ترميز اللوحة"},{"name":"plate_digits","kind":"text","nullable":true,"required":false,"max_length":6,"initial":null,"label":"أرقام اللوحة"},{"name":"vehicle_type","kind":"text","nullable":false,"required":true,"min_length":2,"max_length":100,"label":"نوع السيارة"}],"file":false,"source":"accounting_api.py:484"},{"id":"vehicle_registry76.restore_vehicle","title":"استعادة سيارة","group":"السيارات والشواصي","path":"/api/vehicle-registry/vehicles/{vehicle_id}/restore","method":"POST","roles":["owner","manager"],"parameters":[{"name":"vehicle_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"السيارة"}],"fields":[],"file":false,"source":"vehicle_registry76.py:226"},{"id":"vehicle_registry76.restore_mac_vehicle","title":"استعادة شاصي","group":"السيارات والشواصي","path":"/api/vehicle-registry/mac/{vin}/restore","method":"POST","roles":["owner","manager"],"parameters":[{"name":"vin","kind":"text","nullable":false,"required":true,"location":"path","label":"رقم الشاصي"}],"fields":[],"file":false,"source":"vehicle_registry76.py:250"},{"id":"vehicle_registry76.add_mac_vehicle","title":"تسجيل سيارة للشحن التلقائي","group":"السيارات والشواصي","path":"/api/vehicle-registry/mac","method":"POST","roles":["owner","manager"],"parameters":[],"fields":[{"name":"chassis_number","kind":"text","required":true,"label":"رقم الشاصي"},{"name":"customer_id","kind":"integer","required":true,"label":"الزبون"},{"name":"plate_code","kind":"text","required":true,"label":"ترميز اللوحة"},{"name":"plate_digits","kind":"text","required":true,"label":"أرقام اللوحة"},{"name":"vehicle_type","kind":"text","required":true,"label":"نوع السيارة"}],"file":false,"source":"vehicle_registry76.py:168"},{"id":"vehicle_registry76.update_mac_vehicle","title":"تعديل ربط شاصي بحساب","group":"السيارات والشواصي","path":"/api/vehicle-registry/mac/{vin}","method":"PUT","roles":["owner","manager"],"parameters":[{"name":"vin","kind":"text","nullable":false,"required":true,"location":"path","label":"رقم الشاصي"}],"fields":[{"name":"customer_id","kind":"integer","required":true,"label":"الزبون"},{"name":"plate_code","kind":"text","required":true,"label":"ترميز اللوحة"},{"name":"plate_digits","kind":"text","required":true,"label":"أرقام اللوحة"},{"name":"vehicle_type","kind":"text","required":true,"label":"نوع السيارة"},{"name":"allow_transfer","kind":"bool","required":false,"initial":false,"label":"أؤكد نقل السيارة من حسابها السابق"}],"file":false,"source":"vehicle_registry76.py:176"},{"id":"vehicle_registry76.update_vehicle","title":"تعديل سيارة","group":"السيارات والشواصي","path":"/api/vehicle-registry/vehicles/{vehicle_id}","method":"PUT","roles":["owner","manager"],"parameters":[{"name":"vehicle_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"السيارة"}],"fields":[{"name":"customer_id","kind":"integer","required":true,"label":"الزبون"},{"name":"plate_code","kind":"text","required":true,"label":"ترميز اللوحة"},{"name":"plate_digits","kind":"text","required":true,"label":"أرقام اللوحة"},{"name":"vehicle_type","kind":"text","required":true,"label":"نوع السيارة"}],"file":false,"source":"vehicle_registry76.py:183"},{"id":"accounting_api.save_mac_vehicle","title":"ربط سيارة بمحفظة","group":"السيارات والشواصي","path":"/api/mac-vehicles/{vin}","method":"PUT","roles":["owner","manager"],"parameters":[{"name":"vin","kind":"text","nullable":false,"required":true,"location":"path","label":"رقم الشاصي"}],"fields":[{"name":"wallet_id","kind":"integer","required":false,"label":"المحفظة"},{"name":"plate_number","kind":"text","required":true,"label":"رقم اللوحة"}],"file":false,"source":"accounting_api.py:164"},{"id":"customer_features38.request_vehicle_change","title":"طلب تعديل بيانات سيارة","group":"السيارات والشواصي","path":"/customer/vehicle-change-requests","method":"POST","roles":["customer","customer_vip"],"parameters":[],"fields":[{"name":"vehicle_id","kind":"integer","nullable":false,"required":true,"gt":0,"label":"السيارة"},{"name":"plate_code","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":3,"label":"ترميز اللوحة"},{"name":"plate_digits","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":6,"label":"أرقام اللوحة"},{"name":"vehicle_type","kind":"text","nullable":false,"required":true,"min_length":2,"max_length":100,"label":"نوع السيارة"}],"file":false,"source":"customer_features38.py:167"},{"id":"enterprise_api.fleet_members","title":"أعضاء الأسطول","group":"الشركات والأساطيل","path":"/api/fleets/{company_id}/members","method":"GET","roles":["owner","manager"],"parameters":[{"name":"company_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الشركة"}],"fields":[],"file":false,"source":"enterprise_api.py:157"},{"id":"enterprise_api.fleet_vehicle_options","title":"السيارات المتاحة للإضافة للأسطول","group":"الشركات والأساطيل","path":"/api/fleet-vehicle-options","method":"GET","roles":["owner","manager"],"parameters":[{"name":"q","kind":"text","nullable":false,"required":false,"location":"query","initial":"","label":"البحث بالاسم أو الهاتف أو رقم السيارة"}],"fields":[],"file":false,"source":"enterprise_api.py:220"},{"id":"enterprise_api.fleets","title":"الشركات والأساطيل","group":"الشركات والأساطيل","path":"/api/fleets","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"enterprise_api.py:129"},{"id":"enterprise_api.customer_fleet_sessions","title":"جلسات سيارات الأسطول","group":"الشركات والأساطيل","path":"/customer/fleet/sessions","method":"GET","roles":["customer","customer_vip"],"parameters":[],"fields":[],"file":false,"source":"enterprise_api.py:308"},{"id":"enterprise_api.my_fleet","title":"حساب الشركة وسياراتها","group":"الشركات والأساطيل","path":"/customer/fleet","method":"GET","roles":["customer","customer_vip"],"parameters":[],"fields":[],"file":false,"source":"enterprise_api.py:361"},{"id":"enterprise_api.fleet_vehicles","title":"سيارات الأسطول","group":"الشركات والأساطيل","path":"/api/fleets/{company_id}/vehicles","method":"GET","roles":["owner","manager"],"parameters":[{"name":"company_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الشركة"}],"fields":[],"file":false,"source":"enterprise_api.py:163"},{"id":"workflow68.invoice_queue","title":"طلبات اعتماد فواتير الأساطيل","group":"الشركات والأساطيل","path":"/api/fleet-invoice-requests","method":"GET","roles":["owner","manager","attendant"],"parameters":[{"name":"status","kind":"choice","choices":["pending","approved","rejected"],"nullable":true,"required":false,"location":"query","initial":"pending","label":"الحالة"}],"fields":[],"file":false,"source":"workflow68.py:99"},{"id":"workflow68.my_invoice_requests","title":"طلبات فواتير الشركة","group":"الشركات والأساطيل","path":"/customer/fleet-invoice-requests","method":"GET","roles":["customer","customer_vip"],"parameters":[],"fields":[],"file":false,"source":"workflow68.py:88"},{"id":"enterprise_api.fleet_report","title":"كشف أسطول شركة","group":"الشركات والأساطيل","path":"/api/fleets/{company_id}/report","method":"GET","roles":["owner","manager"],"parameters":[{"name":"company_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الشركة"},{"name":"start","kind":"datetime","nullable":true,"required":false,"location":"query","initial":null,"label":"من وقت"},{"name":"end","kind":"datetime","nullable":true,"required":false,"location":"query","initial":null,"label":"إلى وقت"}],"fields":[],"file":false,"source":"enterprise_api.py:296"},{"id":"enterprise_api.customer_fleet_report","title":"كشف أسطولي","group":"الشركات والأساطيل","path":"/customer/fleet/report","method":"GET","roles":["customer","customer_vip"],"parameters":[],"fields":[],"file":false,"source":"enterprise_api.py:300"},{"id":"enterprise_api.yard_fleet_invoice_print","title":"مشاركة فاتورة تم التحقق منها","group":"الشركات والأساطيل","path":"/staff/fleet-invoice-requests/{request_id}/print","method":"GET","roles":["owner","manager","attendant"],"parameters":[{"name":"request_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"رقم الطلب"}],"fields":[],"file":true,"source":"enterprise_api.py:352"},{"id":"enterprise_api.customer_fleet_invoice_print","title":"مشاركة فاتورة للأسطول","group":"الشركات والأساطيل","path":"/customer/fleet/invoices/{session_id}/print","method":"GET","roles":["customer","customer_vip"],"parameters":[{"name":"session_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الجلسة"}],"fields":[],"file":true,"source":"enterprise_api.py:335"},{"id":"enterprise_api.fleet_vehicle_archive","title":"أرشفة سيارة بالأسطول","group":"الشركات والأساطيل","path":"/api/fleets/{company_id}/vehicles/{vehicle_id}/archive","method":"POST","roles":["owner","manager"],"parameters":[{"name":"company_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الشركة"},{"name":"vehicle_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"السيارة"}],"fields":[],"file":false,"source":"enterprise_api.py:250"},{"id":"enterprise_api.member_archive","title":"أرشفة عضو بالأسطول","group":"الشركات والأساطيل","path":"/api/fleets/{company_id}/members/{customer_id}/archive","method":"POST","roles":["owner","manager"],"parameters":[{"name":"company_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الشركة"},{"name":"customer_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الزبون"}],"fields":[],"file":false,"source":"enterprise_api.py:211"},{"id":"enterprise_api.vehicle_add","title":"إضافة سيارة للأسطول","group":"الشركات والأساطيل","path":"/api/fleets/{company_id}/vehicles","method":"POST","roles":["owner","manager"],"parameters":[{"name":"company_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الشركة"}],"fields":[{"name":"vehicle_id","kind":"integer","nullable":false,"required":true,"gt":0,"label":"السيارة"},{"name":"cost_center","kind":"text","nullable":false,"required":false,"max_length":100,"initial":"","label":"مركز التكلفة"}],"file":false,"source":"enterprise_api.py:230"},{"id":"enterprise_api.fleet_create","title":"إضافة شركة","group":"الشركات والأساطيل","path":"/api/fleets","method":"POST","roles":["owner","manager"],"parameters":[],"fields":[{"name":"name","kind":"text","nullable":false,"required":true,"min_length":2,"max_length":160,"label":"الاسم"},{"name":"registration_number","kind":"text","nullable":false,"required":false,"max_length":80,"initial":"","label":"رقم التسجيل"},{"name":"tax_number","kind":"text","nullable":false,"required":false,"max_length":80,"initial":"","label":"الرقم الضريبي"},{"name":"billing_email","kind":"text","nullable":false,"required":false,"max_length":254,"initial":"","label":"البريد الخاص بالفواتير"},{"name":"phone","kind":"text","nullable":false,"required":false,"max_length":40,"initial":"","label":"رقم الهاتف"},{"name":"monthly_limit_jod","kind":"number","nullable":true,"required":false,"ge":0,"le":999999999,"initial":null,"label":"السقف الشهري د.أ"}],"file":false,"source":"enterprise_api.py:173"},{"id":"enterprise_api.member_add","title":"إضافة عضو للأسطول","group":"الشركات والأساطيل","path":"/api/fleets/{company_id}/members","method":"POST","roles":["owner","manager"],"parameters":[{"name":"company_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الشركة"}],"fields":[{"name":"customer_id","kind":"integer","nullable":false,"required":true,"gt":0,"label":"الزبون"},{"name":"member_role","kind":"choice","choices":["manager","driver"],"required":false,"initial":"driver","label":"دور العضو بالأسطول"}],"file":false,"source":"enterprise_api.py:181"},{"id":"enterprise_api.fleet_update","title":"تعديل بيانات شركة","group":"الشركات والأساطيل","path":"/api/fleets/{company_id}","method":"PUT","roles":["owner","manager"],"parameters":[{"name":"company_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الشركة"}],"fields":[{"name":"name","kind":"text","nullable":false,"required":true,"min_length":2,"max_length":160,"label":"الاسم"},{"name":"registration_number","kind":"text","nullable":false,"required":false,"max_length":80,"initial":"","label":"رقم التسجيل"},{"name":"tax_number","kind":"text","nullable":false,"required":false,"max_length":80,"initial":"","label":"الرقم الضريبي"},{"name":"billing_email","kind":"text","nullable":false,"required":false,"max_length":254,"initial":"","label":"البريد الخاص بالفواتير"},{"name":"phone","kind":"text","nullable":false,"required":false,"max_length":40,"initial":"","label":"رقم الهاتف"},{"name":"monthly_limit_jod","kind":"number","nullable":true,"required":false,"ge":0,"le":999999999,"initial":null,"label":"السقف الشهري د.أ"}],"file":false,"source":"enterprise_api.py:137"},{"id":"enterprise_api.fleet_vehicle_driver","title":"تعيين سائق للسيارة","group":"الشركات والأساطيل","path":"/api/fleets/{company_id}/vehicles/{vehicle_id}/driver","method":"PUT","roles":["owner","manager"],"parameters":[{"name":"company_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الشركة"},{"name":"vehicle_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"السيارة"}],"fields":[{"name":"customer_id","kind":"integer","required":true,"label":"الزبون"}],"file":false,"source":"enterprise_api.py:260"},{"id":"enterprise_api.member_role_update","title":"تغيير دور عضو","group":"الشركات والأساطيل","path":"/api/fleets/{company_id}/members/{customer_id}/role","method":"PUT","roles":["owner","manager"],"parameters":[{"name":"company_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الشركة"},{"name":"customer_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الزبون"}],"fields":[{"name":"member_role","kind":"choice","choices":["manager","driver"],"required":true,"label":"دور العضو بالأسطول"}],"file":false,"source":"enterprise_api.py:203"},{"id":"enterprise_api.fleet_set_active","title":"تفعيل شركة أو أرشفتها","group":"الشركات والأساطيل","path":"/api/fleets/{company_id}/active","method":"POST","roles":["owner","manager"],"parameters":[{"name":"company_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الشركة"}],"fields":[{"name":"active","kind":"bool","nullable":false,"required":true,"label":"نشط"}],"file":false,"source":"enterprise_api.py:147"},{"id":"workflow68.request_invoice","title":"طلب اعتماد فاتورة شركة","group":"الشركات والأساطيل","path":"/customer/fleet-invoice-requests","method":"POST","roles":["customer","customer_vip"],"parameters":[],"fields":[{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"},{"name":"session_id","kind":"integer","nullable":false,"required":true,"gt":0,"label":"الجلسة"}],"file":false,"source":"workflow68.py:62"},{"id":"workflow68.review_invoice_request","title":"مراجعة فاتورة بعد فحص السيارة","group":"الشركات والأساطيل","path":"/api/fleet-invoice-requests/{request_id}/review","method":"POST","roles":["owner","manager","attendant"],"parameters":[{"name":"request_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"رقم الطلب"}],"fields":[{"name":"status","kind":"choice","choices":["approved","rejected"],"required":true,"label":"الحالة"},{"name":"verified_vehicle","kind":"bool","nullable":false,"required":false,"initial":false,"label":"تحققت فعليًا من السيارة"},{"name":"note","kind":"text","nullable":false,"required":false,"max_length":500,"initial":"","label":"ملاحظة"}],"file":false,"source":"workflow68.py:114"},{"id":"api.faults","title":"أعطال الشواحن","group":"الصيانة والأعطال","path":"/api/faults","method":"GET","roles":["owner","manager"],"parameters":[{"name":"limit","kind":"integer","nullable":false,"required":false,"location":"query","initial":50,"label":"عدد النتائج"},{"name":"offset","kind":"integer","nullable":false,"required":false,"location":"query","initial":0,"label":"بدء النتائج من"},{"name":"q","kind":"text","nullable":false,"required":false,"location":"query","initial":"","label":"البحث بالاسم أو الهاتف أو رقم السيارة"}],"fields":[],"file":false,"source":"api.py:196"},{"id":"admin_api.maintenance","title":"مهام الصيانة","group":"الصيانة والأعطال","path":"/api/maintenance","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"admin_api.py:236"},{"id":"admin_api.add_task","title":"إضافة مهمة صيانة","group":"الصيانة والأعطال","path":"/api/maintenance","method":"POST","roles":["owner","manager"],"parameters":[],"fields":[{"name":"title","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":160,"label":"العنوان"},{"name":"charger_id","kind":"text","nullable":true,"required":false,"max_length":60,"initial":null,"label":"الماكينة"},{"name":"priority","kind":"choice","choices":["low","normal","high"],"required":false,"initial":"normal","label":"الأولوية"},{"name":"status","kind":"choice","choices":["open","in_progress","done"],"required":false,"initial":"open","label":"الحالة"},{"name":"notes","kind":"text","nullable":false,"required":false,"max_length":2000,"initial":"","label":"ملاحظات"},{"name":"due_date","kind":"date","nullable":true,"required":false,"initial":null,"label":"تاريخ الاستحقاق"}],"file":false,"source":"admin_api.py:239"},{"id":"admin_api.save_task","title":"تعديل مهمة صيانة","group":"الصيانة والأعطال","path":"/api/maintenance/{task_id}","method":"PUT","roles":["owner","manager"],"parameters":[{"name":"task_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"مهمة الصيانة"}],"fields":[{"name":"title","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":160,"label":"العنوان"},{"name":"charger_id","kind":"text","nullable":true,"required":false,"max_length":60,"initial":null,"label":"الماكينة"},{"name":"priority","kind":"choice","choices":["low","normal","high"],"required":false,"initial":"normal","label":"الأولوية"},{"name":"status","kind":"choice","choices":["open","in_progress","done"],"required":false,"initial":"open","label":"الحالة"},{"name":"notes","kind":"text","nullable":false,"required":false,"max_length":2000,"initial":"","label":"ملاحظات"},{"name":"due_date","kind":"date","nullable":true,"required":false,"initial":null,"label":"تاريخ الاستحقاق"}],"file":false,"source":"admin_api.py:248"},{"id":"control_api.state","title":"اتصالات الماكينات وسجل الأوامر","group":"الماكينات والمنافذ","path":"/api/control","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"control_api.py:27"},{"id":"admin_api.equipment","title":"الماكينات","group":"الماكينات والمنافذ","path":"/api/equipment","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"admin_api.py:140"},{"id":"admin_api.connectors","title":"المنافذ","group":"الماكينات والمنافذ","path":"/api/connector-details","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"admin_api.py:156"},{"id":"qr_api.list_qr","title":"رموز QR للمنافذ","group":"الماكينات والمنافذ","path":"/api/qr-connectors","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"qr_api.py:71"},{"id":"qr_api.qr_svg","title":"مشاركة رمز QR","group":"الماكينات والمنافذ","path":"/api/qr-connectors/{token}/svg","method":"GET","roles":["owner","manager"],"parameters":[{"name":"token","kind":"uuid","nullable":false,"required":true,"location":"path","label":"رمز المنفذ"}],"fields":[],"file":true,"source":"qr_api.py:84"},{"id":"remote_api31.reset","title":"إعادة تشغيل ماكينة","group":"الماكينات والمنافذ","path":"/api/control/{charger}/reset","method":"POST","roles":["owner","manager"],"parameters":[{"name":"charger","kind":"text","nullable":false,"required":true,"location":"path","label":"الماكينة"}],"fields":[{"name":"command_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الأمر"},{"name":"confirmed","kind":"bool","nullable":false,"required":false,"initial":false,"label":"أؤكد تنفيذ هذا الإجراء"}],"file":false,"source":"remote_api31.py:27"},{"id":"control_api.stop","title":"إيقاف جلسة شحن","group":"الماكينات والمنافذ","path":"/api/control/{charger}/stop","method":"POST","roles":["owner","manager"],"parameters":[{"name":"charger","kind":"text","nullable":false,"required":true,"location":"path","label":"الماكينة"}],"fields":[{"name":"command_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الأمر"},{"name":"transaction_id","kind":"integer","nullable":false,"required":true,"gt":0,"label":"رقم جلسة الشحن"}],"file":false,"source":"control_api.py:50"},{"id":"qr_api.create_qr","title":"تجهيز رمز QR لفرد","group":"الماكينات والمنافذ","path":"/api/qr-connectors","method":"POST","roles":["owner","manager"],"parameters":[],"fields":[{"name":"charger_id","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":100,"label":"الماكينة"},{"name":"connector_id","kind":"integer","nullable":false,"required":true,"gt":0,"label":"رقم الفرد"}],"file":false,"source":"qr_api.py:75"},{"id":"admin_api.save_equipment","title":"تسمية ماكينة وترتيبها","group":"الماكينات والمنافذ","path":"/api/equipment","method":"PUT","roles":["owner","manager"],"parameters":[],"fields":[{"name":"charger_id","kind":"text","nullable":false,"required":true,"pattern":"^[A-Za-z0-9_-]{1,60}$","label":"الماكينة"},{"name":"display_name","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":100,"label":"الاسم الظاهر"},{"name":"group_name","kind":"text","nullable":false,"required":false,"max_length":60,"initial":"","label":"المجموعة"},{"name":"notes","kind":"text","nullable":false,"required":false,"max_length":1000,"initial":"","label":"ملاحظات"}],"file":false,"source":"admin_api.py:146"},{"id":"control_api.start","title":"تشغيل شحن ببطاقة","group":"الماكينات والمنافذ","path":"/api/control/{charger}/start","method":"POST","roles":["owner","manager"],"parameters":[{"name":"charger","kind":"text","nullable":false,"required":true,"location":"path","label":"الماكينة"}],"fields":[{"name":"command_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الأمر"},{"name":"connector_id","kind":"integer","nullable":false,"required":true,"ge":1,"le":100,"label":"رقم الفرد"},{"name":"id_tag","kind":"text","nullable":false,"required":true,"pattern":"^[A-Za-z0-9_-]{1,20}$","label":"رقم البطاقة"}],"file":false,"source":"control_api.py:48"},{"id":"admin_api.save_connector","title":"تعديل بيانات فرد","group":"الماكينات والمنافذ","path":"/api/connector-details","method":"PUT","roles":["owner","manager"],"parameters":[],"fields":[{"name":"charger_id","kind":"text","nullable":false,"required":true,"pattern":"^[A-Za-z0-9_-]{1,60}$","label":"الماكينة"},{"name":"connector_id","kind":"integer","nullable":false,"required":true,"ge":1,"le":100,"label":"رقم الفرد"},{"name":"type","kind":"choice","choices":["CCS1","CCS2","GBT","NACS","Type2","Unknown"],"required":true,"label":"نوع المنفذ"},{"name":"rated_kw","kind":"number","nullable":false,"required":true,"ge":0,"le":2000,"label":"القدرة الاسمية kW"},{"name":"display_name","kind":"text","nullable":false,"required":false,"max_length":100,"initial":"","label":"الاسم الظاهر"},{"name":"sort_order","kind":"integer","nullable":false,"required":false,"ge":0,"le":100000,"initial":0,"label":"ترتيب العرض"}],"file":false,"source":"admin_api.py:162"},{"id":"remote_api31.availability","title":"تغيير إتاحة ماكينة أو فرد","group":"الماكينات والمنافذ","path":"/api/control/{charger}/availability","method":"POST","roles":["owner","manager"],"parameters":[{"name":"charger","kind":"text","nullable":false,"required":true,"location":"path","label":"الماكينة"}],"fields":[{"name":"command_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الأمر"},{"name":"connector_id","kind":"integer","nullable":false,"required":true,"ge":0,"le":100,"label":"رقم الفرد"},{"name":"operative","kind":"bool","nullable":false,"required":true,"label":"متاح للشحن"}],"file":false,"source":"remote_api31.py:24"},{"id":"control_api.change_configuration","title":"تغيير إعداد ماكينة","group":"الماكينات والمنافذ","path":"/api/control/{charger}/configuration/set","method":"POST","roles":["owner","manager"],"parameters":[{"name":"charger","kind":"text","nullable":false,"required":true,"location":"path","label":"الماكينة"}],"fields":[{"name":"command_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الأمر"},{"name":"key","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":100,"label":"اسم الإعداد"},{"name":"value","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":100,"label":"القيمة"},{"name":"confirmed","kind":"bool","nullable":false,"required":true,"label":"أؤكد تنفيذ هذا الإجراء"}],"file":false,"source":"control_api.py:52"},{"id":"accounting_api.meter_interval","title":"ضبط فترة إرسال قراءات العداد","group":"الماكينات والمنافذ","path":"/api/control/{charger}/meter-interval","method":"POST","roles":["owner","manager"],"parameters":[{"name":"charger","kind":"text","nullable":false,"required":true,"location":"path","label":"الماكينة"}],"fields":[{"name":"command_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الأمر"},{"name":"confirmed","kind":"bool","nullable":false,"required":false,"initial":false,"label":"أؤكد تنفيذ هذا الإجراء"}],"file":false,"source":"accounting_api.py:399"},{"id":"remote_api31.unlock","title":"فك قفل فرد","group":"الماكينات والمنافذ","path":"/api/control/{charger}/unlock","method":"POST","roles":["owner","manager"],"parameters":[{"name":"charger","kind":"text","nullable":false,"required":true,"location":"path","label":"الماكينة"}],"fields":[{"name":"command_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الأمر"},{"name":"connector_id","kind":"integer","nullable":false,"required":true,"ge":1,"le":100,"label":"رقم الفرد"}],"file":false,"source":"remote_api31.py:21"},{"id":"accounting_api.configuration","title":"قراءة إعدادات ماكينة","group":"الماكينات والمنافذ","path":"/api/control/{charger}/configuration","method":"POST","roles":["owner","manager"],"parameters":[{"name":"charger","kind":"text","nullable":false,"required":true,"location":"path","label":"الماكينة"}],"fields":[{"name":"command_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الأمر"},{"name":"keys","kind":"array","children":[{"name":"item","required":true,"kind":"text","nullable":false,"label":"البند"}],"nullable":true,"required":false,"max_length":100,"initial":null,"label":"أسماء الإعدادات المطلوب قراءتها"}],"file":false,"source":"accounting_api.py:392"},{"id":"staff19.staff_wallets","title":"أرصدة الزبائن","group":"المحافظ والأرصدة","path":"/staff/wallets","method":"GET","roles":["owner","manager","attendant"],"parameters":[],"fields":[],"file":false,"source":"staff19.py:142"},{"id":"equipment21.archive_list","title":"المحافظ المؤرشفة","group":"المحافظ والأرصدة","path":"/api/wallets/archive","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"equipment21.py:56"},{"id":"accounting_api.wallets","title":"المحافظ والأرصدة","group":"المحافظ والأرصدة","path":"/api/wallets","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"accounting_api.py:204"},{"id":"accounting_api.wallet_topups","title":"تقرير شحن أرصدة الزبائن","group":"المحافظ والأرصدة","path":"/api/wallet-topups","method":"GET","roles":["owner","manager","accountant"],"parameters":[{"name":"start_date","kind":"date","nullable":true,"required":false,"location":"query","initial":null,"label":"من تاريخ"},{"name":"end_date","kind":"date","nullable":true,"required":false,"location":"query","initial":null,"label":"إلى تاريخ"},{"name":"q","kind":"text","nullable":true,"required":false,"location":"query","initial":null,"label":"البحث بالاسم أو الهاتف أو رقم السيارة"},{"name":"collector_operator_id","kind":"integer","nullable":true,"required":false,"location":"query","initial":null,"label":"الموظف الذي استلم المبلغ"},{"name":"limit","kind":"integer","nullable":false,"required":false,"location":"query","initial":100,"label":"عدد النتائج"},{"name":"offset","kind":"integer","nullable":false,"required":false,"location":"query","initial":0,"label":"بدء النتائج من"}],"fields":[],"file":false,"source":"accounting_api.py:285"},{"id":"accounting_api.ledger","title":"حركات المحفظة","group":"المحافظ والأرصدة","path":"/api/wallets/{wallet_id}/ledger","method":"GET","roles":["owner","manager"],"parameters":[{"name":"wallet_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"المحفظة"}],"fields":[],"file":false,"source":"accounting_api.py:282"},{"id":"accounting_api.customer_ledger","title":"حركات رصيدي","group":"المحافظ والأرصدة","path":"/customer/ledger","method":"GET","roles":["customer","customer_vip"],"parameters":[],"fields":[],"file":false,"source":"accounting_api.py:523"},{"id":"equipment21.archive","title":"أرشفة محفظة","group":"المحافظ والأرصدة","path":"/api/wallets/{wallet_id}/archive","method":"POST","roles":["owner","manager"],"parameters":[{"name":"wallet_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"المحفظة"}],"fields":[{"name":"reason","kind":"text","nullable":false,"required":true,"min_length":3,"max_length":500,"label":"السبب"}],"file":false,"source":"equipment21.py:62"},{"id":"accounting_api.topup","title":"إضافة رصيد مع تحديد الموظف المستلم","group":"المحافظ والأرصدة","path":"/api/wallets/{wallet_id}/topup","method":"POST","roles":["owner","manager"],"parameters":[{"name":"wallet_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"المحفظة"}],"fields":[{"name":"effective_at","kind":"datetime","nullable":true,"required":false,"initial":null,"label":"وقت الدفعة"},{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"},{"name":"amount_jod","kind":"text","nullable":false,"required":true,"max_length":20,"label":"المبلغ د.أ"},{"name":"reference","kind":"text","nullable":false,"required":true,"min_length":3,"max_length":150,"label":"المرجع"},{"name":"collector_operator_id","kind":"integer","nullable":true,"required":false,"gt":0,"initial":null,"label":"الموظف الذي استلم المبلغ"}],"file":false,"source":"accounting_api.py:252"},{"id":"qr_api.customer_wallet","title":"إنشاء محفظة زبون","group":"المحافظ والأرصدة","path":"/api/wallets/customer","method":"POST","roles":["owner","manager"],"parameters":[],"fields":[{"name":"customer_id","kind":"integer","nullable":false,"required":true,"gt":0,"label":"الزبون"}],"file":false,"source":"qr_api.py:61"},{"id":"equipment21.restore","title":"استعادة محفظة","group":"المحافظ والأرصدة","path":"/api/wallets/{wallet_id}/restore","method":"POST","roles":["owner","manager"],"parameters":[{"name":"wallet_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"المحفظة"}],"fields":[{"name":"reason","kind":"text","nullable":false,"required":true,"min_length":3,"max_length":500,"label":"السبب"}],"file":false,"source":"equipment21.py:67"},{"id":"accounting_api.enabled","title":"تفعيل محفظة أو إيقافها","group":"المحافظ والأرصدة","path":"/api/wallets/{wallet_id}/enabled","method":"PUT","roles":["owner","manager"],"parameters":[{"name":"wallet_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"المحفظة"}],"fields":[{"name":"enabled","kind":"bool","nullable":false,"required":true,"label":"مفعّل"}],"file":false,"source":"accounting_api.py:228"},{"id":"accounting_api.deduct","title":"خصم رصيد مع السبب","group":"المحافظ والأرصدة","path":"/api/wallets/{wallet_id}/deduct","method":"POST","roles":["owner","manager"],"parameters":[{"name":"wallet_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"المحفظة"}],"fields":[{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"},{"name":"amount_jod","kind":"text","nullable":false,"required":true,"max_length":20,"label":"المبلغ د.أ"},{"name":"reason","kind":"text","nullable":false,"required":true,"min_length":5,"max_length":300,"label":"السبب"},{"name":"confirmed","kind":"bool","nullable":false,"required":false,"initial":false,"label":"أؤكد تنفيذ هذا الإجراء"}],"file":false,"source":"accounting_api.py:269"},{"id":"accounting_api.bind","title":"ربط بطاقة بمحفظة","group":"المحافظ والأرصدة","path":"/api/wallets/bind","method":"POST","roles":["owner","manager"],"parameters":[],"fields":[{"name":"id_tag","kind":"text","nullable":false,"required":true,"pattern":"^[A-Za-z0-9_-]{1,20}$","label":"رقم البطاقة"},{"name":"kind","kind":"choice","choices":["employee_credit","customer_prepaid"],"required":true,"label":"النوع"},{"name":"customer_id","kind":"integer","nullable":true,"required":false,"gt":0,"initial":null,"label":"الزبون"},{"name":"enabled","kind":"bool","nullable":false,"required":false,"initial":false,"label":"مفعّل"}],"file":false,"source":"accounting_api.py:207"},{"id":"staff19.staff_wallet_topup","title":"شحن رصيد زبون","group":"المحافظ والأرصدة","path":"/staff/wallets/{wallet_id}/topup","method":"POST","roles":["attendant"],"parameters":[{"name":"wallet_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"المحفظة"}],"fields":[{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"},{"name":"amount_jod","kind":"text","nullable":false,"required":true,"max_length":20,"label":"المبلغ د.أ"},{"name":"reference","kind":"text","nullable":false,"required":true,"min_length":3,"max_length":150,"label":"المرجع"}],"file":false,"source":"staff19.py:152"},{"id":"admin_api.cards","title":"البطاقات","group":"الموظفون والبطاقات والشفتات","path":"/api/cards","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"admin_api.py:189"},{"id":"staff19.shifts","title":"الشفتات والتسليمات","group":"الموظفون والبطاقات والشفتات","path":"/staff/shifts","method":"GET","roles":["owner","manager","accountant","attendant"],"parameters":[],"fields":[],"file":false,"source":"staff19.py:329"},{"id":"card_counters.counters","title":"العدادات اليومية للبطاقات","group":"الموظفون والبطاقات والشفتات","path":"/api/card-counters","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"card_counters.py:68"},{"id":"admin_api.operators","title":"الموظفون","group":"الموظفون والبطاقات والشفتات","path":"/api/operators","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"admin_api.py:172"},{"id":"accounting_api.dues","title":"ذمم الموظفين والتسليمات","group":"الموظفون والبطاقات والشفتات","path":"/api/handovers","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"accounting_api.py:325"},{"id":"card_counters.history","title":"سجل تصفير بطاقة","group":"الموظفون والبطاقات والشفتات","path":"/api/cards/{id_tag}/counter-history","method":"GET","roles":["owner","manager"],"parameters":[{"name":"id_tag","kind":"text","nullable":false,"required":true,"location":"path","label":"رقم البطاقة"},{"name":"offset","kind":"integer","nullable":false,"required":false,"location":"query","initial":0,"label":"بدء النتائج من"}],"fields":[],"file":false,"source":"card_counters.py:77"},{"id":"operations_api.statement_report","title":"كشف حساب موظف","group":"الموظفون والبطاقات والشفتات","path":"/api/statements/{operator_id}","method":"GET","roles":["owner","manager"],"parameters":[{"name":"operator_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الموظف"},{"name":"start","kind":"datetime","nullable":false,"required":true,"location":"query","label":"من وقت"},{"name":"end","kind":"datetime","nullable":false,"required":true,"location":"query","label":"إلى وقت"},{"name":"export","kind":"bool","nullable":false,"required":false,"location":"query","initial":false,"label":"تنزيل التقرير"}],"fields":[],"file":false,"source":"operations_api.py:64"},{"id":"admin_api.save_card","title":"إضافة أو تعديل بطاقة","group":"الموظفون والبطاقات والشفتات","path":"/api/cards","method":"PUT","roles":["owner","manager"],"parameters":[],"fields":[{"name":"id_tag","kind":"text","nullable":false,"required":true,"pattern":"^[A-Za-z0-9_-]{1,20}$","label":"رقم البطاقة"},{"name":"label","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":100,"label":"التسمية"},{"name":"operator_id","kind":"integer","nullable":true,"required":false,"gt":0,"initial":null,"label":"الموظف"},{"name":"active","kind":"bool","nullable":false,"required":false,"initial":false,"label":"نشط"}],"file":false,"source":"admin_api.py:192"},{"id":"admin_api.add_operator","title":"إضافة موظف","group":"الموظفون والبطاقات والشفتات","path":"/api/operators","method":"POST","roles":["owner","manager"],"parameters":[],"fields":[{"name":"name","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":100,"label":"الاسم"},{"name":"shift_label","kind":"text","nullable":false,"required":false,"max_length":60,"initial":"","label":"اسم الشفت"},{"name":"active","kind":"bool","nullable":false,"required":false,"initial":true,"label":"نشط"}],"file":false,"source":"admin_api.py:175"},{"id":"staff19.close","title":"إغلاق شفت","group":"الموظفون والبطاقات والشفتات","path":"/staff/shifts/{operator_id}/close","method":"POST","roles":["owner","manager","attendant"],"parameters":[{"name":"operator_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الموظف"}],"fields":[{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"},{"name":"reference","kind":"text","nullable":false,"required":false,"min_length":3,"max_length":150,"initial":"إغلاق شفت وتصفير عدّاد","label":"المرجع"},{"name":"auto_handover","kind":"bool","nullable":false,"required":false,"initial":false,"label":"تسجيل تسليم مالي تلقائي مع الإغلاق"}],"file":false,"source":"staff19.py:337"},{"id":"staff19.start","title":"بدء شحن من بطاقة الموظف","group":"الموظفون والبطاقات والشفتات","path":"/staff/start","method":"POST","roles":["attendant"],"parameters":[],"fields":[{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"},{"name":"charger_id","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":100,"label":"الماكينة"},{"name":"connector_id","kind":"integer","nullable":false,"required":true,"gt":0,"le":100,"label":"رقم الفرد"},{"name":"id_tag","kind":"text","nullable":false,"required":true,"pattern":"^[A-Za-z0-9_-]{1,20}$","label":"رقم البطاقة"}],"file":false,"source":"staff19.py:295"},{"id":"accounting_api.pay","title":"تسجيل تسليم مالي","group":"الموظفون والبطاقات والشفتات","path":"/api/handovers/{operator_id}","method":"POST","roles":["owner","manager"],"parameters":[{"name":"operator_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الموظف"}],"fields":[{"name":"effective_at","kind":"datetime","nullable":true,"required":false,"initial":null,"label":"وقت الدفعة"},{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"},{"name":"amount_jod","kind":"text","nullable":false,"required":true,"max_length":20,"label":"المبلغ د.أ"},{"name":"reference","kind":"text","nullable":false,"required":true,"min_length":3,"max_length":150,"label":"المرجع"}],"file":false,"source":"accounting_api.py:363"},{"id":"card_counters.reset","title":"تصفير عداد بطاقة","group":"الموظفون والبطاقات والشفتات","path":"/api/cards/{id_tag}/reset-daily","method":"POST","roles":["owner","manager"],"parameters":[{"name":"id_tag","kind":"text","nullable":false,"required":true,"location":"path","label":"رقم البطاقة"}],"fields":[{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"},{"name":"note","kind":"text","nullable":false,"required":false,"max_length":250,"initial":"","label":"ملاحظة"}],"file":false,"source":"card_counters.py:73"},{"id":"admin_api.save_operator","title":"تعديل موظف","group":"الموظفون والبطاقات والشفتات","path":"/api/operators/{operator_id}","method":"PUT","roles":["owner","manager"],"parameters":[{"name":"operator_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الموظف"}],"fields":[{"name":"name","kind":"text","nullable":false,"required":true,"min_length":1,"max_length":100,"label":"الاسم"},{"name":"shift_label","kind":"text","nullable":false,"required":false,"max_length":60,"initial":"","label":"اسم الشفت"},{"name":"active","kind":"bool","nullable":false,"required":false,"initial":true,"label":"نشط"}],"file":false,"source":"admin_api.py:182"},{"id":"staff19.bind","title":"ربط بطاقة بموظف","group":"الموظفون والبطاقات والشفتات","path":"/staff/cards/bind","method":"POST","roles":["owner","manager"],"parameters":[],"fields":[{"name":"id_tag","kind":"text","nullable":false,"required":true,"pattern":"^[A-Za-z0-9_-]{1,20}$","label":"رقم البطاقة"},{"name":"operator_id","kind":"integer","nullable":false,"required":true,"gt":0,"label":"الموظف"}],"file":false,"source":"staff19.py:221"},{"id":"staff19.reverse","title":"عكس تسليم مالي","group":"الموظفون والبطاقات والشفتات","path":"/staff/handovers/{handover_id}/reverse","method":"POST","roles":["owner","manager"],"parameters":[{"name":"handover_id","kind":"uuid","nullable":false,"required":true,"location":"path","label":"التسليم المالي"}],"fields":[{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"},{"name":"reason","kind":"text","nullable":false,"required":true,"min_length":5,"max_length":500,"label":"السبب"}],"file":false,"source":"staff19.py:376"},{"id":"loyalty25.points_customers","title":"أرصدة نقاط الزبائن","group":"النقاط والعروض","path":"/owner/points/customers","method":"GET","roles":["owner"],"parameters":[{"name":"q","kind":"text","nullable":false,"required":false,"location":"query","initial":"","label":"البحث بالاسم أو الهاتف أو رقم السيارة"},{"name":"limit","kind":"integer","nullable":false,"required":false,"location":"query","initial":50,"label":"عدد النتائج"},{"name":"offset","kind":"integer","nullable":false,"required":false,"location":"query","initial":0,"label":"بدء النتائج من"}],"fields":[],"file":false,"source":"loyalty25.py:167"},{"id":"accounting_api.cashback_settings","title":"إعدادات استرداد الرصيد","group":"النقاط والعروض","path":"/api/wallet-cashback","method":"GET","roles":["owner","manager"],"parameters":[],"fields":[],"file":false,"source":"accounting_api.py:240"},{"id":"offers37.get_promotions","title":"إعدادات العروض","group":"النقاط والعروض","path":"/api/promotions","method":"GET","roles":["owner"],"parameters":[],"fields":[],"file":false,"source":"offers37.py:116"},{"id":"offers37.customer_offers","title":"العروض المتاحة لي","group":"النقاط والعروض","path":"/customer/offers","method":"GET","roles":["customer","customer_vip"],"parameters":[],"fields":[],"file":false,"source":"offers37.py:112"},{"id":"loyalty25.report","title":"طلبات المكافآت وتقرير النقاط","group":"النقاط والعروض","path":"/owner/points","method":"GET","roles":["owner"],"parameters":[{"name":"day","kind":"date","nullable":true,"required":false,"location":"query","initial":null,"label":"اليوم"}],"fields":[],"file":false,"source":"loyalty25.py:124"},{"id":"loyalty25.points_customer_detail","title":"كشف نقاط زبون","group":"النقاط والعروض","path":"/owner/points/customers/{customer_id}","method":"GET","roles":["owner"],"parameters":[{"name":"customer_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الزبون"}],"fields":[],"file":false,"source":"loyalty25.py:181"},{"id":"loyalty25.points","title":"نقاطي ومكافآتي","group":"النقاط والعروض","path":"/customer/points","method":"GET","roles":["customer","customer_vip"],"parameters":[],"fields":[],"file":false,"source":"loyalty25.py:86"},{"id":"loyalty25.adjust_points","title":"إضافة نقاط أو خصمها","group":"النقاط والعروض","path":"/owner/points/customers/{customer_id}/adjust","method":"POST","roles":["owner"],"parameters":[{"name":"customer_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"الزبون"}],"fields":[{"name":"adjustment_id","kind":"uuid","nullable":false,"required":true,"label":"رقم تسوية النقاط"},{"name":"direction","kind":"choice","nullable":false,"required":true,"pattern":"^(add|deduct)$","label":"إضافة أو خصم","choices":["add","deduct"]},{"name":"points","kind":"decimal","nullable":false,"required":true,"gt":0,"le":1000000,"label":"النقاط"},{"name":"reason","kind":"text","nullable":false,"required":true,"min_length":2,"max_length":500,"label":"السبب"}],"file":false,"source":"loyalty25.py:202"},{"id":"offers37.save_cashback","title":"تعديل استرداد الرصيد","group":"النقاط والعروض","path":"/api/promotions/cashback","method":"PUT","roles":["owner"],"parameters":[],"fields":[{"name":"enabled","kind":"bool","nullable":false,"required":true,"label":"مفعّل"},{"name":"percent","kind":"decimal","nullable":false,"required":true,"ge":0,"le":100,"label":"النسبة المئوية"}],"file":false,"source":"offers37.py:153"},{"id":"accounting_api.save_cashback_settings","title":"تعديل استرداد الرصيد","group":"النقاط والعروض","path":"/api/wallet-cashback","method":"PUT","roles":["owner"],"parameters":[],"fields":[{"name":"enabled","kind":"bool","nullable":false,"required":true,"label":"مفعّل"},{"name":"percent","kind":"decimal","nullable":false,"required":true,"ge":0,"le":100,"label":"النسبة المئوية"}],"file":false,"source":"accounting_api.py:244"},{"id":"offers37.save_drink","title":"تعديل عرض المشروب","group":"النقاط والعروض","path":"/api/promotions/evening-drink","method":"PUT","roles":["owner"],"parameters":[],"fields":[{"name":"enabled","kind":"bool","nullable":false,"required":true,"label":"مفعّل"},{"name":"title","kind":"text","nullable":false,"required":true,"min_length":2,"max_length":100,"label":"العنوان"},{"name":"description","kind":"text","nullable":false,"required":true,"min_length":3,"max_length":1000,"label":"الوصف"},{"name":"start_time","kind":"text","nullable":false,"required":true,"label":"وقت بدء العرض HH:mm"},{"name":"end_time","kind":"text","nullable":false,"required":true,"label":"وقت نهاية العرض HH:mm"},{"name":"minimum_jod","kind":"decimal","nullable":false,"required":true,"gt":0,"le":100000,"label":"الحد الأدنى د.أ"},{"name":"choices","kind":"array","children":[{"name":"item","required":true,"kind":"text","nullable":false,"label":"البند"}],"required":true,"min_length":1,"max_length":10,"label":"الخيارات المتاحة"}],"file":false,"source":"offers37.py:127"},{"id":"loyalty25.edit","title":"تعديل مكافأة","group":"النقاط والعروض","path":"/owner/points/rewards/{reward_id}","method":"PUT","roles":["owner"],"parameters":[{"name":"reward_id","kind":"integer","nullable":false,"required":true,"location":"path","label":"المكافأة"}],"fields":[{"name":"name","kind":"text","nullable":false,"required":true,"min_length":2,"max_length":100,"label":"الاسم"},{"name":"cost","kind":"integer","nullable":false,"required":true,"ge":1,"le":1000000,"label":"التكلفة بالنقاط"},{"name":"enabled","kind":"bool","nullable":false,"required":true,"label":"مفعّل"},{"name":"expected_version","kind":"integer","nullable":false,"required":true,"ge":1,"label":"نسخة السجل"}],"file":false,"source":"loyalty25.py:156"},{"id":"offers37.save_welcome","title":"تعديل هدية التسجيل","group":"النقاط والعروض","path":"/api/promotions/welcome-bonus","method":"PUT","roles":["owner"],"parameters":[],"fields":[{"name":"enabled","kind":"bool","nullable":false,"required":true,"label":"مفعّل"},{"name":"title","kind":"text","nullable":false,"required":true,"min_length":2,"max_length":100,"label":"العنوان"},{"name":"description","kind":"text","nullable":false,"required":true,"min_length":3,"max_length":1000,"label":"الوصف"},{"name":"reward_jod","kind":"decimal","nullable":false,"required":true,"ge":0,"le":10000,"label":"قيمة الهدية د.أ"}],"file":false,"source":"offers37.py:141"},{"id":"loyalty25.request_reward","title":"طلب استبدال نقاط","group":"النقاط والعروض","path":"/customer/points/requests","method":"POST","roles":["customer","customer_vip"],"parameters":[],"fields":[{"name":"request_id","kind":"uuid","nullable":false,"required":true,"label":"رقم الطلب"},{"name":"reward_id","kind":"integer","nullable":false,"required":true,"gt":0,"label":"المكافأة"},{"name":"expected_cost","kind":"integer","nullable":false,"required":true,"gt":0,"label":"تكلفة المكافأة بالنقاط"},{"name":"expected_version","kind":"integer","nullable":false,"required":true,"ge":1,"label":"نسخة السجل"}],"file":false,"source":"loyalty25.py:106"},{"id":"loyalty25.review","title":"مراجعة طلب مكافأة","group":"النقاط والعروض","path":"/owner/points/{request_id}/review","method":"POST","roles":["owner"],"parameters":[{"name":"request_id","kind":"uuid","nullable":false,"required":true,"location":"path","label":"رقم الطلب"}],"fields":[{"name":"approved","kind":"bool","nullable":false,"required":true,"label":"معتمد"},{"name":"reason","kind":"text","nullable":false,"required":false,"max_length":500,"initial":"","label":"السبب"}],"file":false,"source":"loyalty25.py:136"}]
"""#.utf8))) ?? []

// Account-scoped local event inbox. Only authenticated reads generate events.
// Push delivery while terminated is intentionally not claimed by this build.
private struct StationNotice: Codable, Identifiable {
    var id: String
    var kind: String
    var title: String
    var body: String
    var target: String
    var recordID: String?
    var date: Date
    var read: Bool = false
}
private struct StationSignal {
    let key: String
    let value: String
    let kind: String
    let title: String
    let body: String
    let target: String
    var recordID: String? = nil
}
private final class StationNoticeDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = StationNoticeDelegate()
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        // The inbox is re-authorized against the current signed-in account.
        DispatchQueue.main.async { NotificationCenter.default.post(name: Notification.Name("TartoryOpenInbox"), object: nil) }
        completionHandler()
    }
}
private let noticeKinds = ["sessions", "queue", "wallet", "points", "invoices", "load", "chargers", "requests", "marketing"]
private let noticeLabels = ["sessions":"بدء وانتهاء الشحن", "queue":"الدور والاستدعاء", "wallet":"حركات الرصيد", "points":"النقاط والمكافآت", "invoices":"الفواتير والاعتماد", "load":"الأحمال والطوارئ", "chargers":"اتصال الشواحن والأعطال", "requests":"طلبات الخدمة والتسجيل", "marketing":"العروض والإعلانات الاختيارية"]
private extension StationAppModel {
    var noticeScope: String { "tartory.notices.\(role).\(textValue(person?["id"], fallback: "admin"))" }
    var unreadNotices: Int { notices.filter { !$0.read }.count }
    var permittedNoticeKinds: [String] {
        if isCustomer { return ["sessions", "queue", "wallet", "points", "invoices", "requests", "marketing"] }
        if isOwner { return ["sessions", "queue", "load", "chargers", "requests"] }
        if role == "manager" { return ["sessions", "queue", "chargers"] }
        if role == "accountant" { return ["sessions"] }
        return ["sessions", "queue", "chargers"]
    }
    func noticeEnabled(_ kind: String) -> Bool {
        UserDefaults.standard.object(forKey: noticeScope + ".enabled." + kind) as? Bool ?? (kind != "marketing")
    }
    func setNoticeEnabled(_ kind: String, _ value: Bool) {
        UserDefaults.standard.set(value, forKey: noticeScope + ".enabled." + kind)
        objectWillChange.send()
    }
    func loadNoticeAccount() {
        guard !designPreview else { return }
        guard noticeAccount != noticeScope else { return }
        noticeAccount = noticeScope
        notices = (UserDefaults.standard.data(forKey: noticeScope + ".inbox").flatMap { try? JSONDecoder().decode([StationNotice].self, from: $0) }) ?? []
        UNUserNotificationCenter.current().delegate = StationNoticeDelegate.shared
    }
    func saveNotices() {
        if let data = try? JSONEncoder().encode(notices) { UserDefaults.standard.set(data, forKey: noticeScope + ".inbox") }
    }
    func markNotice(_ id: String) {
        if let index = notices.firstIndex(where: { $0.id == id }) { notices[index].read = true; saveNotices() }
    }
    func markAllNotices() {
        for i in notices.indices { notices[i].read = true }; saveNotices()
    }
    func requestNoticePermission() async {
        guard !designPreview else { return }
        do {
            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            noticePermission = settings.authorizationStatus == .authorized ? "مسموح" : "غير مسموح؛ يمكنك تغييره من إعدادات الآيفون"
        } catch { noticePermission = "تعذر طلب الإذن؛ افتح إعدادات إشعارات الآيفون" }
    }
    func processNoticeSignals(_ signals: [StationSignal]) {
        guard !designPreview, person != nil else { return }
        loadNoticeAccount()
        let key = noticeScope + ".baseline"
        let stored = UserDefaults.standard.dictionary(forKey: key) as? [String:String]
        var baseline = stored ?? [:]
        if stored == nil { UserDefaults.standard.set(Date().timeIntervalSince1970,forKey:noticeScope + ".started") }
        let scope = noticeScope
        // First observation establishes a baseline, not a burst of old alerts.
        var additions: [StationNotice] = []
        for signal in signals {
            let old = baseline[signal.key]
            baseline[signal.key] = signal.value
            guard shouldRecordNotice(hasBaseline:stored != nil,previous:old,value:signal.value,kind:signal.kind,key:signal.key,permitted:permittedNoticeKinds,enabled:noticeEnabled(signal.kind)) else { continue }
            let eventID = signal.key + "|" + signal.value
            let immutable = signal.key.hasPrefix("points:") || signal.key.hasPrefix("soc-target:") || signal.key.hasPrefix("announcement:") || signal.key.hasPrefix("policy-low:")
            guard !immutable || !notices.contains(where: { $0.id.hasPrefix(eventID + "#") }) else { continue }
            additions.append(StationNotice(id:eventID + "#" + UUID().uuidString, kind:signal.kind, title:signal.title, body:signal.body, target:signal.target, recordID:signal.recordID, date:Date()))
        }
        UserDefaults.standard.set(baseline, forKey:key)
        guard !additions.isEmpty else { return }
        notices = Array((Array(additions.reversed()) + notices).prefix(200))
        saveNotices()
        for notice in additions.suffix(5) {
            let content = UNMutableNotificationContent()
            content.title = "الترتوري · " + notice.title
            // Display the actual event text. iOS notification preview settings
            // still determine whether it is visible on the lock screen.
            content.body = notice.body
            content.sound = .default
            content.userInfo = ["account":scope]
            let request = UNNotificationRequest(identifier:scope + ":" + notice.id, content:content, trigger:nil)
            UNUserNotificationCenter.current().add(request) { _ in }
        }
    }
    func collectNoticeSignals() -> [StationSignal] {
        var result: [StationSignal] = []
        for request in serviceRequests113 {
            result.append(StationSignal(key:"service-request:"+textValue(request["id"]),value:textValue(request["status"]),kind:"requests",title:isCustomer ? "تحديث طلبك لدى المحطة":"طلب خدمة لدى المحطة",body:requestKind113(request["kind"])+" · "+requestStatus113(request["status"]),target:"service-requests"))
        }
        let rows = isCustomer ? mergeSessions(list(portal["history"]), updates:list(portal["active"])) : sessions
        for row in rows {
            let id = textValue(row["id"]); let state = textValue(row["status"])
            guard id != "—", state != "—" else { continue }
            result.append(StationSignal(key:"session:"+id,value:state,kind:"sessions",title:sessionNoticeText(state:state,id:id).title,body:sessionNoticeText(state:state,id:id).body,target:"session",recordID:id))
        }
        if isCustomer {
            for row in announcements113 {
                guard let sent=stationDate(row["sent_at"]),sent.timeIntervalSince1970>=UserDefaults.standard.double(forKey:noticeScope+".started") else{continue}
                result.append(StationSignal(key:"announcement:"+textValue(row["id"]),value:"published",kind:"marketing",title:textValue(row["title"]),body:textValue(row["body"]),target:"offers"))
            }
            for session in list(portal["active"]) {
                let id=textValue(session["id"])
                let reading=(session["telemetry"] as? [String:Any])?["soc_percent"] as? [String:Any]
                if targetEnabled113(id),let soc=numeric(reading?["value"]),reading?["stale"] as? Bool != true,soc>=Double(targetSOC113(id)) {
                    result.append(StationSignal(key:"soc-target:"+id+":"+String(targetSOC113(id)),value:"reached",kind:"sessions",title:"وصلت مركبتك للنسبة المطلوبة",body:"نسبة البطارية \(decimal(soc,digits:0))% · جلسة #\(id)",target:"session",recordID:id))
                }
            }
            for wallet in list(portal["wallets"]) {
                let id = textValue(wallet["id"])
                if lowBalanceEnabled113,let available=numeric(wallet["available_jod"]) {
                    result.append(StationSignal(key:"low-wallet:"+id,value:available<=lowBalanceLimit113 ? "low":"normal",kind:"wallet",title:"رصيدك المتاح منخفض",body:"المتاح للشحن: \(amount(available)). يمكنك مراجعة موظف المحطة لإضافة رصيد.",target:"wallet"))
                }
                if let value = numeric(wallet["balance_jod"]) {
                    result.append(StationSignal(key:"wallet:"+id,value:decimal(value,digits:3),kind:"wallet",title:"تغير رصيد محفظتك",body:"الرصيد المسجل: \(amount(value))",target:"wallet"))
                }
            }
            for row in list(points["ledger"]) {
                let key = [textValue(row["at"]),textValue(row["kind"]),textValue(row["session_id"]),textValue(row["points"])].joined(separator:":")
                // New historical ledger entries are bounded to the current day.
                guard let at = stationDate(row["at"]), at.timeIntervalSince1970 >= UserDefaults.standard.double(forKey:noticeScope + ".started"), UserDefaults.standard.double(forKey:noticeScope + ".started") > 0 else { continue }
                result.append(StationSignal(key:"points:"+key,value:"recorded",kind:"points",title:(numeric(row["points"]) ?? 0) < 0 ? "خصم نقاط" : "إضافة نقاط",body:"\(textValue(row["reason"])) · \(decimal(row["points"],digits:2)) نقطة",target:"points"))
            }
            for row in list(customerQueue["items"]) {
                let id = textValue(row["id"]); let state = textValue(row["state"])
                result.append(StationSignal(key:"queue:"+id,value:state+":"+textValue(row["ahead"]),kind:"queue",title:queueNoticeText(state:state,number:row["ticket_number"],ahead:row["ahead"]).title,body:queueNoticeText(state:state,number:row["ticket_number"],ahead:row["ahead"]).body,target:"queue"))
            }
            for row in fleetRequests {
                result.append(StationSignal(key:"invoice:"+textValue(row["id"]),value:textValue(row["status"]),kind:"invoices",title:"تحديث اعتماد فاتورة",body:"جلسة #\(textValue(row["session_id"])) · \(nativeChoice(textValue(row["status"])))",target:"session",recordID:textValue(row["session_id"])))
            }
            for row in list(points["requests"]) {
                result.append(StationSignal(key:"reward:"+textValue(row["id"]),value:textValue(row["state"]),kind:"points",title:"تحديث طلب المكافأة",body:"\(textValue(row["reward_name"])) · \(nativeChoice(textValue(row["state"])))",target:"points"))
            }
        } else {
            for row in list(categoryMonitor126["alerts"]) {
                let detail=row["details"] as? [String:Any] ?? [:]
                result.append(StationSignal(key:"policy-low:"+textValue(row["id"]),value:"recorded",kind:"chargers",title:"تيار الشحن منخفض",body:"\(textValue(row["charger_name"])) · فرد \(textValue(row["connector_id"])) · جلسة #\(textValue(row["session_id"])) · \(decimal((detail["current_a"] as? [String:Any])?["value"])) أمبير",target:"policy126",recordID:textValue(row["session_id"])))
            }
            if role != "accountant" {
                let ports = isOwner ? connectors : list(staff["outlets"])
                for port in ports {
                    guard (numeric(port["connector_id"]) ?? 0) > 0, let status=port["status"] as? String, status != "Unknown" else { continue }
                    let id=textValue(port["charger_id"]); let connector=textValue(port["connector_id"])
                    let fault=status == "Faulted"
                    result.append(StationSignal(key:"fault:"+id+":"+connector,value:fault ? "fault" : "normal",kind:"chargers",title:fault ? "عطل في منفذ الشحن" : "انتهت حالة عطل المنفذ",body:"\(chargerName(id)) · الفرد \(connector) · \(statusLabel(status))",target:"chargers"))
                }
            }
            for row in list(staffQueue["items"]) {
                result.append(StationSignal(key:"staff-queue:"+textValue(row["id"]),value:textValue(row["state"]),kind:"queue",title:"تحديث قائمة الانتظار",body:"دور \(textValue(row["ticket_number"])) · \(nativeChoice(textValue(row["state"])))",target:"queue"))
            }
            if isOwner {
                let runtime = loadControl["runtime"] as? [String:Any] ?? [:]
                let state = textValue(validValue(runtime["mode"],runtime["state"],loadControl["mode"]))
                if state != "—" { result.append(StationSignal(key:"load:mode",value:state,kind:"load",title:"تغير وضع إدارة الأحمال",body:statusLabel(state),target:"load")) }
                let estimate=loadControl["estimate"] as? [String:Any] ?? [:]
                let risk=estimate["danger"] as? Bool == true ? "danger" : estimate["warning"] as? Bool == true ? "warning" : "normal"
                if estimate["load_pct"] != nil { result.append(StationSignal(key:"load:risk",value:risk,kind:"load",title:"تحديث مستوى الحمل",body:"\(statusLabel(risk)) · \(decimal(estimate["load_pct"]))%",target:"load")) }
                for device in list(loadControl["devices"]) {
                    let id=textValue(device["charger_id"])
                    let command=textValue(device["command_status"])
                    if command != "—" {
                        result.append(StationSignal(key:"load-device:"+id,value:textValue(device["last_kind"])+":"+command,kind:"load",title:"رد أمر إدارة الأحمال",body:"\(chargerName(id)) · \(statusLabel(command)). قبول الأمر لا يؤكد تطبيق الحد فعليًا.",target:"load"))
                    }
                }
                for machine in machines {
                    let id = textValue(machine["id"])
                    result.append(StationSignal(key:"connection:"+id,value:connected(id) ? "online" : "offline",kind:"chargers",title:connected(id) ? "عاد اتصال الماكينة" : "انقطع اتصال الماكينة",body:chargerName(id),target:"chargers"))
                }
                for row in list(serverNotices["items"]) {
                    result.append(StationSignal(key:"registration:"+textValue(row["id"]),value:"pending",kind:"requests",title:"طلب تسجيل جديد",body:textValue(row["full_name"]),target:"accounts"))
                }
            }
        }
        return result
    }
}

@MainActor
private struct StationInbox: View {
    @ObservedObject var model: StationAppModel
    var body: some View {
        ScreenBase("الإشعارات") {
            NavigationLink { StationNoticeSettings(model:model) } label: { NativeCard { Label("إعدادات الإشعارات",systemImage:"bell.badge") } }.buttonStyle(.plain)
            HStack { Text("غير المقروء: \(model.unreadNotices)").font(.caption); Spacer(); Button("قراءة الكل") { model.markAllNotices() } }
            if model.notices.isEmpty { NativeCard { Text("لا توجد إشعارات جديدة. تُسجل التغييرات التي يستقبلها التطبيق بعد بدء المتابعة.").foregroundStyle(.secondary) } }
            ForEach(model.notices) { notice in
                NavigationLink {
                    StationNoticeDestination(model:model,notice:notice).onAppear { model.markNotice(notice.id) }
                } label: {
                    NativeCard {
                        VStack(alignment:.leading,spacing:7) {
                            HStack { Image(systemName:notice.read ? "bell" : "bell.badge.fill").foregroundStyle(StationStyle.brand); Text(notice.title).font(.headline); Spacer(); if !notice.read { Circle().fill(StationStyle.brand).frame(width:7,height:7) } }
                            Text(notice.body).font(.subheadline).foregroundStyle(StationStyle.ink)
                            Text(notice.date,style:.relative).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }.buttonStyle(.plain)
            }
        }.task { model.loadNoticeAccount() }.refreshable { await model.refresh() }
    }
}
@MainActor
private struct StationNoticeSettings: View {
    @ObservedObject var model: StationAppModel
    var body: some View {
        ScreenBase("إعدادات الإشعارات") {
            NativeCard {
                VStack(alignment:.leading,spacing:12) {
                    Text("تنبيهات الآيفون").font(.headline)
                    Text(model.noticePermission).font(.caption).foregroundStyle(.secondary)
                    Button("السماح بالتنبيهات") { Task { await model.requestNoticePermission() } }.buttonStyle(StationPrimary120())
                    Button("فتح إعدادات الآيفون") { if let url=URL(string:UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }
                }
            }
            NativeCard {
                VStack(spacing:12) {
                    ForEach(model.permittedNoticeKinds,id:\.self) { kind in
                        Toggle(noticeLabels[kind] ?? kind,isOn:Binding(get:{ model.noticeEnabled(kind) },set:{ model.setNoticeEnabled(kind,$0) }))
                    }
                }.tint(StationStyle.brand)
            }
            Text("تُحدّث البيانات كل 20 ثانية أثناء استخدام التطبيق. إشعارات التطبيق المغلق تحتاج تفعيل Apple Push على الخادم وتوقيعًا يدعمه؛ غير مفعّلة في هذه النسخة.").font(.footnote).foregroundStyle(.secondary)
        }
    }
}
@MainActor
private struct StationNoticeDestination: View {
    @ObservedObject var model: StationAppModel
    let notice: StationNotice
    var body: some View {
        Group {
            if notice.target == "session", let id=notice.recordID {
                SessionDetailScreen(model:model,initial:["id":id])
            } else if notice.target == "points" && model.isCustomer { CustomerPoints(model:model) }
            else if notice.target == "service-requests" && model.isCustomer {CustomerHelp113(model:model)}
            else if notice.target == "service-requests" && ["owner","manager","attendant"].contains(model.role) {StaffMobileRequests113(model:model)}
            else if notice.target == "wallet" && model.isCustomer {CustomerWallet113(model:model)}
            else if notice.target == "offers" && model.isCustomer {CustomerServices113(model:model)}
            else if notice.target == "queue" && model.isCustomer { CustomerQueue(model:model) }
            else if notice.target == "queue" && ["owner","manager","attendant"].contains(model.role) { StaffQueue(model:model) }
            else if notice.target == "policy126" && ["owner","manager","attendant"].contains(model.role) { PolicyDashboard126(model:model) }
            else if notice.target == "load" && model.isOwner { LoadControlView(model:model) }
            else if notice.target == "chargers" && model.isOwner { ChargerList(model:model) }
            else if notice.target == "accounts" && model.isOwner { AccountsDirectory(model:model) }
            else if model.isCustomer { CustomerAccount(model:model) }
            else { StaffHome(model:model) }
        }
    }
}

// MARK: Customer experience 113
private extension StationAppModel {
    var biometricKey113:String { "tartory.biometric." + role + "." + textValue(person?["id"],fallback:"admin") }
    var biometricEnabled:Bool { UserDefaults.standard.bool(forKey:biometricKey113) }
    func unlockAccount() async {
        guard privacyLocked,!unlocking else { return }
        unlocking=true;unlockIssue=nil;defer { unlocking=false }
        let context=LAContext();context.localizedCancelTitle="إلغاء"
        do {
            let success=try await context.evaluatePolicy(.deviceOwnerAuthentication,localizedReason:"افتح حساب الترتوري بأمان")
            if success { privacyLocked=false }
        } catch {
            if let code=(error as? LAError)?.code, [.userCancel,.systemCancel,.appCancel].contains(code) { return }
            unlockIssue="تعذر التحقق. جرّب مجددًا أو سجّل خروجك للدخول بكلمة المرور."
        }
    }
    func setBiometric113(_ enabled:Bool) async {
        if !enabled {
            let context=LAContext()
            do {
                if try await context.evaluatePolicy(.deviceOwnerAuthentication,localizedReason:"تأكيد إيقاف حماية التطبيق") { UserDefaults.standard.set(false,forKey:biometricKey113);objectWillChange.send() }
            } catch { if (error as? LAError)?.code != .userCancel { message="لم يتم تغيير الحماية" } }
            return
        }
        let context=LAContext();var reason:NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication,error:&reason) else { message="فعّل رمز قفل الآيفون أولًا لاستخدام حماية الحساب";return }
        do {
            if try await context.evaluatePolicy(.deviceOwnerAuthentication,localizedReason:"تفعيل بصمة الوجه أو رمز الجهاز لحساب الترتوري") {
                UserDefaults.standard.set(true,forKey:biometricKey113);objectWillChange.send()
            }
        } catch { if (error as? LAError)?.code != .userCancel { message="لم يتم تفعيل الحماية" } }
    }
}
@MainActor private struct StationPrivacyGate113:View {
    @ObservedObject var model:StationAppModel
    var body:some View {
        ZStack {
            StationStyle.bg.ignoresSafeArea()
            VStack(spacing:22) {
                StationBrandMark(size:88)
                Text("حسابك محمي").font(.title.bold())
                Text("افتح الحساب ببصمة الوجه أو رمز قفل الآيفون").font(.subheadline).foregroundStyle(.secondary)
                if let issue=model.unlockIssue { Text(issue).font(.caption).foregroundStyle(.red) }
                Button { Task { await model.unlockAccount() } } label: { Label(model.unlocking ? "جارٍ التحقق…":"فتح الحساب",systemImage:"faceid") }.buttonStyle(StationPrimary120()).disabled(model.unlocking)
                Button("تسجيل الخروج") { Task { await model.signOut() } }
            }.padding(24)
        }.accessibilityAddTraits(.isModal)
    }
}
@MainActor private struct StationSecurity113:View {
    @ObservedObject var model:StationAppModel
    var body:some View {
        ScreenBase("حماية الحساب") {
            NativeCard {
                Toggle("بصمة الوجه أو رمز الجهاز",isOn:Binding(get:{model.biometricEnabled},set:{value in Task { await model.setBiometric113(value) }}))
                Text("تُقفل واجهة التطبيق عند مغادرته. لا نحفظ كلمة مرور حسابك؛ تسجيل الدخول يبقى معتمدًا على جلسة السيرفر.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Random install id kept in the Keychain (survives reinstall). The server only stores its SHA-256 to stop one phone opening many accounts.
private let stationDeviceID147:String = {
    let base:[String:Any]=[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"com.altartoryev.station.device",kSecAttrAccount as String:"install-id"]
    var read=base
    read[kSecReturnData as String]=true
    read[kSecMatchLimit as String]=kSecMatchLimitOne
    var item:CFTypeRef?
    if SecItemCopyMatching(read as CFDictionary,&item)==errSecSuccess,let data=item as? Data,let text=String(data:data,encoding:.utf8),text.count>=16{return text}
    let fresh=UUID().uuidString
    var add=base
    add[kSecValueData as String]=Data(fresh.utf8)
    add[kSecAttrAccessible as String]=kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    SecItemAdd(add as CFDictionary,nil)
    return fresh
}()

@MainActor private struct DeleteAccount147:View {
    @ObservedObject var model:StationAppModel
    @State private var password=""
    @State private var understood=false
    @State private var working=false
    @State private var issue:String?
    @State private var confirming=false
    @State private var pending=false
    @State private var message:String?
    var body:some View {
        ScreenBase("طلب حذف الحساب") {
            NativeCard {
                Text("بنرسل طلبك لإدارة المحطة وبنراجعه ونحذف الحساب خلال يومين. عند الموافقة بنحذف اسمك ورقم هاتفك وسياراتك وبنعطّل دخولك نهائيًا، ولا يمكن استرجاع الحساب.").font(.subheadline)
                Text("السجلات المالية (الجلسات والفواتير وعمليات المحفظة) بتبقى بدون بيانات تعرّف فيك، لأن القوانين المحاسبية تطلب ذلك.").font(.caption).foregroundStyle(.secondary)
                Text("لازم ما يكون عندك رصيد بالمحفظة أو مبلغ مستحق أو جلسة شحن جارية. استلم رصيدك من المحطة قبل الموافقة.").font(.caption).foregroundStyle(.secondary)
            }
            if pending {
                NativeCard {
                    Text(message ?? "طلب حذف حسابك قيد المراجعة عند إدارة المحطة.").font(.subheadline).foregroundStyle(.orange)
                    Button("إلغاء الطلب"){Task{await cancel()}}.buttonStyle(StationSecondary120()).disabled(working)
                }
            } else {
                NativeCard {
                    SecureField("كلمة المرور",text:$password).textContentType(.password).textInputAutocapitalization(.never).autocorrectionDisabled().padding(12)
                    Toggle("أفهم أن حسابي رح ينحذف بعد موافقة الإدارة ولا يمكن استرجاعه",isOn:$understood)
                    if let issue { Text(issue).font(.footnote).foregroundStyle(.red) }
                    Button(role:.destructive){confirming=true}label:{if working{ProgressView()}else{Text("إرسال طلب حذف الحساب")}}
                        .disabled(working || password.isEmpty || !understood)
                }
            }
        }
        .task{await refresh()}
        .confirmationDialog("إرسال طلب حذف الحساب؟",isPresented:$confirming,titleVisibility:.visible){
            Button("أرسل الطلب",role:.destructive){Task{await send()}}
            Button("إلغاء",role:.cancel){}
        }
    }
    private func refresh() async {
        if let result=try? await model.api("/customer/account/deletion-status") as? [String:Any],let request=result["request"] as? [String:Any]{
            pending = textValue(request["status"],fallback:"") == "pending"
        }
    }
    private func send() async {
        guard !working else { return }
        working=true;issue=nil
        defer{working=false}
        do{
            let result=try await model.api("/customer/account/delete",method:"POST",body:["password":password,"confirmed":true]) as? [String:Any]
            password=""
            message=textValue(result?["message"],fallback:"وصل طلبك لإدارة المحطة.")
            pending=true
        }catch{
            issue=(error as? StationAPIError)?.errorDescription ?? stationReadFailure(error) ?? "تعذّر إرسال الطلب"
        }
    }
    private func cancel() async {
        guard !working else { return }
        working=true;defer{working=false}
        do{_=try await model.api("/customer/account/deletion-cancel",method:"POST",body:[:]);pending=false;message=nil}
        catch{issue=(error as? StationAPIError)?.errorDescription ?? "تعذّر إلغاء الطلب"}
    }
}
@MainActor private struct CustomerWallet113:View {
    @ObservedObject var model:StationAppModel
    @State private var response:[String:Any]=[:]
    @State private var offset=0
    @State private var busy=false
    @State private var issue:String?
    private var items:[[String:Any]] { list(response["items"]) }
    private var summary:[String:Any] { response["summary"] as? [String:Any] ?? [:] }
    var body:some View {
        ScreenBase("المحفظة وسجل شحن الرصيد") {
            NavigationLink{CustomerCredit135(model:model)}label:{SportQuickLink(title:"الشحن بالسالب وحد الحساب",detail:"الحد المسموح والمديونية والمتاح للشحن",icon:"creditcard")}.buttonStyle(.plain)
            NativeCard{
                Toggle("تنبيه انخفاض الرصيد",isOn:Binding(get:{model.lowBalanceEnabled113},set:{v in model.setPreference113("low-balance-enabled",v)}))
                if model.lowBalanceEnabled113{Stepper("نبهني عند \(decimal(model.lowBalanceLimit113,digits:1)) د.أ أو أقل",value:Binding(get:{model.lowBalanceLimit113},set:{v in model.setPreference113("low-balance-limit",v)}),in:0.5...50,step:0.5)}
                Text("التنبيه الحالي يعمل عند تحديث التطبيق؛ الإشعارات من السيرفر للتطبيق المغلق تحتاج تفعيل Apple Push.").font(.caption).foregroundStyle(.secondary)
            }
            HeroBanner(title:"الرصيد المتاح الآن",value:amount(response["available_jod"]),detail:"الرصيد المتبقي بعد حجز الجلسات الجارية",icon:"wallet.bifold.fill")
            NativeCard {
                ValueLine(title:"مجموع الرصيد المشحون",value:amount(summary["topped_up_jod"]))
                ValueLine(title:"الكاش باك",value:amount(summary["cashback_jod"]))
                ValueLine(title:"هدايا الترحيب",value:amount(summary["welcome_bonus_jod"]))
                ValueLine(title:"المحجوز حاليًا",value:amount(response["held_jod"]))
            }
            NativeCard{Text("إضافة الرصيد لدى موظف المحطة بالنقد أو Visa أو CliQ حسب المتاح. الرصيد يتحدث بعد تسجيل العملية وتأكيدها؛ لا يضاف تلقائيًا بمجرد إرسال صورة تحويل.").font(.subheadline)}
            Text("المجاميع تشمل كل الإضافات المسجلة. استهلاك الشحن والخصومات لا يدخلان في مجموع الرصيد المشحون.").font(.caption).foregroundStyle(.secondary)
            if busy { ProgressView("جارٍ تحميل السجل…") }
            if let issue { NativeCard { Text(issue).foregroundStyle(.red);Button("إعادة المحاولة") { Task { await load() } } } }
            if !busy && issue == nil && items.isEmpty { NativeCard { Text("لا توجد إضافات رصيد مسجلة") } }
            ForEach(Array(items.enumerated()),id:\.offset) { _,row in
                NativeCard {
                    HStack {
                        VStack(alignment:.leading,spacing:5) {
                            Text(["topup":"شحن رصيد","cashback":"كاش باك","welcome_bonus":"هدية ترحيبية"][textValue(row["kind"])] ?? "إضافة رصيد").font(.headline)
                            Text(localDate(row["created_at"])).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer();Text("+ " + amount(row["amount_jod"])).font(.headline).monospacedDigit().foregroundStyle(StationStyle.green)
                    }
                }
            }
            HStack {
                Button("السابق") { offset=max(0,offset-25);Task { await load() } }.disabled(offset==0 || busy)
                Spacer();Text("\(offset+items.count) / \(textValue(summary["count"],fallback:"0"))").font(.caption).monospacedDigit();Spacer()
                Button("التالي") { offset+=25;Task { await load() } }.disabled(busy || offset+items.count >= Int(numeric(summary["count"]) ?? 0))
            }
            if let service=nativeServiceCatalog.first(where:{$0.id=="accounting_api.customer_ledger"}) {
                NavigationLink { NativeServiceScreen(model:model,service:service) } label: { NativeCard { Label("كل الحركات والاستهلاك والخصومات",systemImage:"list.bullet.rectangle") } }.buttonStyle(.plain)
            }
        }.task { await load() }.refreshable { await load() }
    }
    private func load() async {
        #if DEBUG
        if model.designPreview {
            response=["available_jod":5.084,"held_jod":0,"summary":["count":2,"topped_up_jod":10,"cashback_jod":1,"welcome_bonus_jod":0],"items":[["kind":"topup","amount_jod":10,"created_at":"2026-10-18T17:00:00Z"],["kind":"cashback","amount_jod":1,"created_at":"2026-10-18T17:00:00Z"]]];return
        }
        #endif
        guard !busy else { return };busy=true;issue=nil;defer {busy=false}
        do { response=try await model.api("/customer/wallet-topups?limit=25&offset=\(offset)") as? [String:Any] ?? [:] }
        catch { issue=stationReadFailure(error) }
    }
}
@MainActor private struct CustomerHelp113:View {
    @ObservedObject var model:StationAppModel
    var body:some View { CustomerRequestComposer113(model:model,kind:"help") }
}
@MainActor private struct ManualCharge113:View {
    @ObservedObject var model:StationAppModel
    @State private var port=""
    @State private var vehicle=""
    @State private var confirm=false
    @State private var profiles:[[String:Any]]=[]
    @State private var showAll=false
    private var ports:[[String:Any]] {
        let expected=profiles.first(where:{textValue($0["vehicle_id"])==vehicle})?["connector_type"] as? String
        return list(model.portal["chargers"]).filter { (numeric($0["connector_id"]) ?? 0)>0 && !isTestMachine(["id":$0["charger_id"] as Any]) && (showAll || expected==nil || textValue($0["type"])==expected) }
    }
    private var cars:[[String:Any]] {list(model.portal["vehicles"])}
    private func code(_ p:[String:Any])->String {textValue(p["charger_id"]) + textValue(p["connector_id"])}
    var body:some View {
        ScreenBase("اختيار الشاحن يدويًا") {
            NativeCard {
                VStack(alignment:.leading,spacing:12) {
                    Text("تأكد أنك واقف عند الشاحن والفرد المختار قبل الإرسال").font(.headline)
                    Picker("الشاحن والفرد",selection:$port) {
                        Text("اختر الموصل").tag("")
                        ForEach(Array(ports.enumerated()),id:\.offset) { _,p in Text("\(textValue(p["display_name"])) · الفرد \(textValue(p["connector_id"])) · \(textValue(p["type"]))").tag(code(p)) }
                    }.pickerStyle(.menu)
                    Picker("سيارتك",selection:$vehicle) {
                        Text("اختر السيارة").tag("")
                        ForEach(Array(cars.enumerated()),id:\.offset) { _,car in Text(textValue(car["plate_number"]) + " · " + vehicleName(car)).tag(textValue(car["id"])) }
                    }.pickerStyle(.menu)
                    if let selected=ports.first(where:{code($0)==port}) {
                        ValueLine(title:"حالة الموصل",value:statusLabel(selected["status"]))
                        ValueLine(title:"القدرة الاسمية للموصل",value:decimal(selected["rated_kw"])+" kW")
                    }
                    Toggle("عرض جميع الموصلات بدل نوع سيارتي المحفوظ",isOn:$showAll)
                    ValueLine(title:"التعرفة الحالية",value:tariffText113(model.portal))
                    ValueLine(title:"رصيدك المتاح",value:amount(list(model.portal["wallets"]).first?["available_jod"]))
                    Text("القدرة الفعلية تعتمد على السيارة وحالة الشحن. وجود منتظرين بالدور لا يمنع إرسال طلب تشغيل مسموح.").font(.caption).foregroundStyle(.secondary)
                    Button("مراجعة وإرسال طلب الشحن") {confirm=true}.buttonStyle(StationPrimary120()).disabled(port.isEmpty || vehicle.isEmpty || model.busy)
                }
            }
        }.task{if !model.designPreview{do{profiles=list(try await model.api("/customer/mobile/vehicle-connectors"))}catch{}}}
        .onChange(of:vehicle){_ in port=""}
        .onChange(of:showAll){_ in port=""}
        .confirmationDialog("تأكيد السيارة والموصل",isPresented:$confirm,titleVisibility:.visible) {
            Button("تأكيد طلب الشحن") {Task {await model.scanCharger(port);if model.pendingOutlet != nil,let id=Int(vehicle) {await model.startScannedCharge(vehicleID:id)}}}
            Button("إلغاء",role:.cancel){}
        } message: {Text("لن يبدأ الشحن إلا بعد قبول الطلب من النظام والشاحن. تأكد من توصيل الفرد الصحيح بسيارتك.")}
    }
}

@MainActor private final class StationLocation113:NSObject,ObservableObject,CLLocationManagerDelegate {
    @Published var coordinate:CLLocationCoordinate2D?
    @Published var issue:String?
    @Published var locating=false
    private let manager=CLLocationManager()
    override init(){super.init();manager.delegate=self;manager.desiredAccuracy=kCLLocationAccuracyHundredMeters}
    func request(){
        issue=nil;locating=true
        switch manager.authorizationStatus {
        case .authorizedAlways,.authorizedWhenInUse:manager.requestLocation()
        case .notDetermined:manager.requestWhenInUseAuthorization()
        default:locating=false;issue="الموقع غير مسموح؛ فعّله من إعدادات الآيفون أو حدد مكان السيارة على الخريطة"
        }
    }
    func locationManagerDidChangeAuthorization(_ manager:CLLocationManager){
        guard locating else{return}
        if [.authorizedAlways,.authorizedWhenInUse].contains(manager.authorizationStatus){manager.requestLocation()}
        else if manager.authorizationStatus != .notDetermined {locating=false;issue="لم يُسمح باستخدام الموقع"}
    }
    func locationManager(_ manager:CLLocationManager,didUpdateLocations locations:[CLLocation]){coordinate=locations.last?.coordinate;locating=false}
    func locationManager(_ manager:CLLocationManager,didFailWithError error:Error){locating=false;issue="تعذر تحديد موقعك. حاول مجددًا أو حدد مكان السيارة على الخريطة"}
}
@MainActor private struct CustomerRequestComposer113:View {
    @ObservedObject var model:StationAppModel
    var kind:String
    var initialSessionID=""
    @StateObject private var location=StationLocation113()
    @State private var message=""
    @State private var vehicle=""
    @State private var charger=""
    @State private var sessionID=""
    @State private var locationConfirmed116=false
    @State private var latitude=""
    @State private var longitude=""
    @State private var stars=5
    @State private var photoItem:PhotosPickerItem?
    @State private var photoData:Data?
    @State private var requestID=UUID().uuidString.lowercased()
    @State private var sending=false
    @State private var issue:String?
    @State private var rows:[[String:Any]]=[]
    @State private var shared:NativeShareFile?
    private var title:String {kind=="rescue" ? "طلب إنقاذ وشحن متنقل":kind=="rating" ? "تقييم تجربة الشحن":"طلب مساعدة من المحطة"}
    var body:some View {
        ScreenBase(title) {
            NativeCard {
                VStack(alignment:.leading,spacing:12) {
                    if kind=="rating" {Stepper("التقييم: \(stars) من 5",value:$stars,in:1...5)}
                    if kind=="rescue" {
                        Picker("السيارة",selection:$vehicle){Text("اختر سيارتك").tag("");ForEach(Array(list(model.portal["vehicles"]).enumerated()),id:\.offset){_,v in Text(textValue(v["plate_number"])+" · "+vehicleName(v)).tag(textValue(v["id"]))}}
                        Button(location.locating ? "جارٍ تحديد الموقع…":"استخدم موقعي الحالي"){location.request()}.disabled(location.locating)
                        RescueMap116(latitude:$latitude,longitude:$longitude,confirmed:$locationConfirmed116).frame(height:300).clipShape(RoundedRectangle(cornerRadius:14))
                        Text("اضغط على الخريطة أو اسحب الدبوس إلى مكان السيارة بالضبط").font(.caption).foregroundStyle(.secondary)
                        Button(locationConfirmed116 ? "تم تأكيد مكان السيارة ✓":"تأكيد موقع السيارة"){locationConfirmed116=true}.buttonStyle(StationPrimary120()).disabled(latitude.isEmpty || longitude.isEmpty)
                        if let t=location.issue {Text(t).font(.caption).foregroundStyle(.red)}
                        Text("لا تتحرك سيارة الخدمة إلا بعد قبول الطلب والتواصل معك لتأكيد إمكانية الخدمة والتكلفة.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        TextField("رقم الجلسة إن وُجد",text:$sessionID).keyboardType(.numberPad).textFieldStyle(.roundedBorder).disabled(kind=="rating")
                        if kind=="help" {
                            Picker("الشاحن (اختياري)",selection:$charger){Text("بدون تحديد").tag("");ForEach(Array(visibleChargerNames.enumerated()),id:\.offset){_,p in Text(textValue(p["display_name"])).tag(textValue(p["charger_id"]))}}
                        }
                    }
                    Text(kind=="rating" ? "اكتب ملاحظتك عن التجربة":"وصف المشكلة ورقم الفرد أو تفاصيل طلبك").font(.subheadline.bold())
                    TextEditor(text:$message).frame(minHeight:110).overlay(RoundedRectangle(cornerRadius:8).stroke(.gray.opacity(0.25)))
                    if kind != "rating" {
                        PhotosPicker(selection:$photoItem,matching:.images){Label(photoData == nil ? "إرفاق صورة اختيارية":"تغيير الصورة المرفقة",systemImage:"photo")}
                        if photoData != nil {Button("إزالة الصورة",role:.destructive){photoData=nil;photoItem=nil}}
                    }
                    Button(sending ? "جارٍ الإرسال…":"إرسال الطلب"){Task{await submit()}}.buttonStyle(StationPrimary120()).disabled(sending || message.trimmingCharacters(in:.whitespacesAndNewlines).count<5)
                    if let issue {Text(issue).font(.caption).foregroundStyle(.red)}
                }
            }
            SectionHeading(title:"طلباتي السابقة")
            ForEach(Array(rows.enumerated()),id:\.offset){_,r in NativeCard{
                Text(textValue(r["message"])).font(.subheadline)
                ValueLine(title:"نوع الطلب",value:requestKind113(r["kind"]))
                ValueLine(title:"الحالة",value:requestStatus113(r["status"]))
                Text(localDate(r["created_at"])).font(.caption).foregroundStyle(.secondary)
                if let note=r["staff_note"] as? String,!note.isEmpty {Text("رد المحطة: "+note).font(.subheadline)}
                if r["has_photo"] as? Bool == true {Button("عرض الصورة المرفقة"){Task{await photo(r)}}}
            }}
        }.task{
            sessionID=initialSessionID
            #if DEBUG
            if model.designPreview {rows=[["id":"preview","kind":"help","message":"تعذر بدء الشحن على الفرد 1","status":"in_progress","created_at":"2026-10-18T17:00:00Z","staff_note":"الموظف يتابع طلبك"]];return}
            #endif
            await load()
        }.refreshable{await load()}
        .onChange(of:location.coordinate?.latitude){_ in if let c=location.coordinate {latitude=String(c.latitude);longitude=String(c.longitude);locationConfirmed116=false}}
        .onChange(of:location.coordinate?.longitude){_ in if let c=location.coordinate {latitude=String(c.latitude);longitude=String(c.longitude);locationConfirmed116=false}}
        .onChange(of:photoItem){item in Task{
            guard let item else{return}
            do {
                guard let original=try await item.loadTransferable(type:Data.self),let image=UIImage(data:original) else{issue="تعذر قراءة الصورة";return}
                let maxSide:CGFloat=1400;let scale=min(1,maxSide/max(image.size.width,image.size.height));let size=CGSize(width:image.size.width*scale,height:image.size.height*scale)
                let resized=UIGraphicsImageRenderer(size:size).image{_ in image.draw(in:CGRect(origin:.zero,size:size))}
                guard let data=resized.jpegData(compressionQuality:0.65),data.count<=1500000 else{issue="الصورة كبيرة؛ اختر صورة أصغر";return}
                photoData=data
            }catch{issue="تعذر تحميل الصورة"}
        }}.sheet(item:$shared){f in NativeActivitySheet(items:[f.url])}
    }
    private var visibleChargerNames:[[String:Any]] {
        var seen=Set<String>();return list(model.portal["chargers"]).filter{seen.insert(textValue($0["charger_id"])).inserted}
    }
    private func load()async{do{rows=list(try await model.api("/customer/mobile/requests"))}catch{issue=stationReadFailure(error)}}
    private func photo(_ row:[String:Any])async{do{shared=NativeShareFile(url:try await model.downloadNativeFile("/customer/mobile/requests/\(textValue(row["id"]))/photo",title:"صورة الطلب"))}catch{issue=stationReadFailure(error)}}
    private func submit()async{
        guard kind == "help" || kind == "rating" else {issue="هذه الخدمة لم تعد متاحة";return}
        guard !sending else{return};sending=true;issue=nil;defer{sending=false}
        var body:[String:Any]=["request_id":requestID,"kind":kind,"message":message]
        if let id=Int(nativeDigits(sessionID)),id>0 {body["session_id"]=id}
        if kind=="rating" {body["rating"]=stars}
        if !charger.isEmpty {body["charger_id"]=charger}
        if let data=photoData {body["photo_base64"]=data.base64EncodedString()}
        if kind=="rescue" {
            guard locationConfirmed116 else{issue="أكد مكان السيارة على الخريطة أولًا";return}
            guard let id=Int(vehicle),let lat=Double(nativeDigits(latitude)),let lon=Double(nativeDigits(longitude)),(-90...90).contains(lat),(-180...180).contains(lon) else{issue="اختر سيارتك وحدد مكانها على الخريطة";return}
            body["vehicle_id"]=id;body["latitude"]=lat;body["longitude"]=lon
        }
        do{_=try await model.api("/customer/mobile/requests",method:"POST",body:body);requestID=UUID().uuidString.lowercased();message="";photoData=nil;photoItem=nil;model.message="تم تسجيل الطلب. تابع رد المحطة هنا";await load()}
        catch{issue=stationWriteFailure(error)}
    }
}
private func requestKind113(_ value:Any?)->String{["help":"مساعدة","rescue":"طلب سابق · خدمة ملغاة","rating":"تقييم جلسة"][textValue(value)] ?? textValue(value)}
private func requestStatus113(_ value:Any?)->String{["new":"جديد","in_progress":"قيد المتابعة","resolved":"تمت المعالجة","rejected":"تعذر تنفيذ الطلب"][textValue(value)] ?? textValue(value)}

@MainActor private struct CustomerSessionHistory113:View {
    @ObservedObject var model:StationAppModel
    @State private var dateFrom=Calendar.current.date(byAdding:.month,value:-1,to:Date()) ?? Date()
    @State private var dateTo=Date()
    @State private var query=""
    @State private var status=""
    @State private var offset=0
    @State private var response:[String:Any]=[:]
    @State private var loading=false
    @State private var exporting=false
    @State private var issue:String?
    @State private var share:NativeShareFile?
    private var summary:[String:Any]{response["summary"] as? [String:Any] ?? [:]}
    private var items:[[String:Any]]{list(response["items"])}
    var body:some View {
        ScreenBase("الجلسات وكشف الحساب") {
            NativeCard{VStack(alignment:.leading,spacing:10){
                DatePicker("من تاريخ",selection:$dateFrom,displayedComponents:.date)
                DatePicker("إلى تاريخ",selection:$dateTo,displayedComponents:.date)
                TextField("رقم الجلسة أو لوحة السيارة",text:$query).textFieldStyle(.roundedBorder)
                Picker("الحالة",selection:$status){Text("الكل").tag("");Text("نشطة").tag("active");Text("مكتملة").tag("completed");Text("تحتاج مراجعة").tag("needs_review")}
                Button("عرض الفترة"){offset=0;Task{await load()}}.buttonStyle(StationPrimary120())
            }}.disabled(loading || exporting)
            HStack{
                MetricTile(title:"طاقة الجلسات المكتملة",value:decimal(summary["energy_kwh"],digits:2),detail:"kWh · الفترة المختارة",icon:"bolt.fill")
                MetricTile(title:"مجموع الجلسات المكتملة",value:decimal(summary["amount_jod"],digits:3),detail:"د.أ · حسب الفواتير المسجلة",icon:"doc.text")
            }
            if (numeric(summary["needs_review"]) ?? 0)>0 {Text("في الفترة جلسات تحتاج مراجعة؛ لم تدخل في مجموع الجلسات المكتملة").font(.caption).foregroundStyle(.orange)}
            Button{Task{await export()}}label:{Label(exporting ? "جارٍ تجهيز الكشف…":"تنزيل ومشاركة كشف CSV",systemImage:"square.and.arrow.up")}.disabled(loading || exporting)
            if loading {ProgressView("جارٍ التحميل…")}
            if let issue {NativeCard{Text(issue).foregroundStyle(.red);Button("إعادة المحاولة"){Task{await load()}}}}
            if !loading && items.isEmpty && issue==nil {NativeCard{Text("لا توجد جلسات ضمن الفترة والفلاتر المختارة")}}
            ForEach(Array(items.enumerated()),id:\.offset){_,row in NavigationLink{SessionDetailScreen(model:model,initial:row)}label:{SessionSummary(session:model.enrichedSession(row))}.buttonStyle(.plain)}
            HStack{
                Button("السابق"){offset=max(0,offset-25);Task{await load()}}.disabled(loading || offset==0)
                Spacer();Text("\(offset+items.count) / \(textValue(summary["count"],fallback:"0"))").font(.caption).monospacedDigit();Spacer()
                Button("التالي"){offset+=25;Task{await load()}}.disabled(loading || offset+items.count>=Int(numeric(summary["count"]) ?? 0))
            }
        }.task{await load()}.refreshable{await load()}.sheet(item:$share){file in NativeActivitySheet(items:[file.url])}
    }
    private func date(_ d:Date)->String{let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.timeZone=TimeZone(identifier:"Asia/Amman");f.dateFormat="yyyy-MM-dd";return f.string(from:d)}
    private func path(export:Bool=false)->String{
        var parts=URLComponents();parts.path="/customer/mobile/sessions"
        parts.queryItems=[URLQueryItem(name:"date_from",value:date(dateFrom)),URLQueryItem(name:"date_to",value:date(dateTo)),URLQueryItem(name:"q",value:query),URLQueryItem(name:"limit",value:"25"),URLQueryItem(name:"offset",value:String(offset)),URLQueryItem(name:"export",value:export ? "true":"false")]
        if !status.isEmpty{parts.queryItems?.append(URLQueryItem(name:"status",value:status))}
        return parts.string ?? "/customer/mobile/sessions"
    }
    private func load()async{
        #if DEBUG
        if model.designPreview{response=["items":model.sessions,"summary":["count":model.sessions.count,"energy_kwh":21.06,"amount_jod":4.002,"needs_review":0]];return}
        #endif
        guard !loading else{return};loading=true;issue=nil;defer{loading=false}
        do{response=try await model.api(path()) as? [String:Any] ?? [:]}catch{issue=stationReadFailure(error)}
    }
    private func export()async{guard !exporting else{return};exporting=true;defer{exporting=false};do{share=NativeShareFile(url:try await model.downloadNativeFile(path(export:true),title:"كشف حساب الترتوري"))}catch{issue=stationReadFailure(error)}}
}
@MainActor private struct CustomerServices113:View {
    @ObservedObject var model:StationAppModel
    private var station:[String:Any]{model.portal["station"] as? [String:Any] ?? [:]}
    var body:some View{
        ScreenBase("محطة الترتوري وخدماتك"){
            GeometryReader{geometry in Image("SportStation").resizable().scaledToFill().frame(width:geometry.size.width,height:190).clipped()}.frame(height:190).clipShape(RoundedRectangle(cornerRadius:18))
            NativeCard{
                Text(textValue(station["name"],fallback:"محطة الترتوري لشحن المركبات")).font(.title2.bold())
                Text(textValue(station["address"],fallback:"عمّان · الأردن")).foregroundStyle(.secondary)
                Text("مفتوحة 24 ساعة · استراحة · مصلى · كافتيريا · Wi-Fi").font(.subheadline)
                Link(destination:URL(string:"https://maps.app.goo.gl/UrK4C9VtxQmGFETr6")!){Label("الاتجاهات إلى المحطة",systemImage:"location.fill")}
                if let phone=station["phone"] as? String,let url=URL(string:"tel:"+phone.filter{"+0123456789".contains($0)}){Link("اتصل بالمحطة",destination:url)}
            }
            NavigationLink{CustomerCoupons113(model:model)}label:{SportQuickLink(title:"كوبونات المشروبات",detail:"العروض المستحقة وسجل استخدامها",icon:"gift.fill")}.buttonStyle(.plain)
            NavigationLink{CustomerHelp113(model:model)}label:{SportQuickLink(title:"المساعدة والطلبات",detail:"مشكلة شحن أو استفسار ومتابعة الرد",icon:"bubble.left.and.bubble.right")}.buttonStyle(.plain)
            NavigationLink{CustomerSessionHistory113(model:model)}label:{SportQuickLink(title:"كشف حسابي",detail:"الفترة والسيارة والفواتير والتصدير",icon:"doc.text.fill")}.buttonStyle(.plain)
            NavigationLink{NativeServiceGroup(model:model,group:"النقاط والعروض")}label:{SportQuickLink(title:"العروض والنقاط",detail:"الشروط والمكافآت المتاحة لحسابك",icon:"star.fill")}.buttonStyle(.plain)
        }
    }
}
private func couponImage113(_ value:String)->UIImage?{
    let filter=CIFilter.qrCodeGenerator();filter.message=Data(value.utf8);filter.correctionLevel="M"
    guard let output=filter.outputImage?.transformed(by:CGAffineTransform(scaleX:8,y:8)),let cg=CIContext().createCGImage(output,from:output.extent) else{return nil}
    return UIImage(cgImage:cg)
}
@MainActor private struct CustomerCoupons113:View{
    @ObservedObject var model:StationAppModel
    var sessionID=""
    @State private var rows:[[String:Any]]=[]
    @State private var issue:String?
    @State private var claiming=false
    var body:some View{
        ScreenBase("كوبونات العروض"){
            NativeCard{Text("الكوبون لجلسة مؤهلة حسب شروط عرض المشروب. يُستخرج ويُستخدم في يوم الجلسة، ولا يمكن استخدامه أكثر من مرة.").font(.subheadline)}
            if !sessionID.isEmpty{Button(claiming ? "جارٍ التحقق…":"تحقق من استحقاق كوبون الجلسة #"+sessionID){Task{await claim()}}.buttonStyle(StationPrimary120()).disabled(claiming)}
            if let issue{Text(issue).foregroundStyle(.red).font(.caption)}
            if rows.isEmpty{NativeCard{Text("لا توجد كوبونات. افتح جلسة مكتملة مؤهلة واختر كوبون المشروب")}}
            ForEach(Array(rows.enumerated()),id:\.offset){_,r in NativeCard{
                Text(textValue(r["title"])).font(.headline)
                ValueLine(title:"الجلسة",value:textValue(r["session_id"]))
                Text("الخيارات: "+((r["choices"] as? [String]) ?? []).joined(separator:" · ")).font(.subheadline)
                if !(r["used_at"] is NSNull) && r["used_at"] != nil{StatusPill(label:"مستخدم · "+textValue(r["used_choice"]));Text(localDate(r["used_at"])).font(.caption)}
                else if let expiry=stationDate(r["expires_at"]),expiry<Date(){StatusPill(label:"منتهي الصلاحية",color:.gray)}
                else{
                    if let image=couponImage113("tartory-coupon:"+textValue(r["id"])) {Image(uiImage:image).interpolation(.none).resizable().scaledToFit().frame(width:190,height:190).padding(12).background(.white)}
                    Text(textValue(r["id"])).font(.system(size:10,design:.monospaced)).textSelection(.enabled)
                    Text("اعرض الرمز للموظف عند استلام المشروب").font(.caption).foregroundStyle(.secondary)
                }
                Text("الصلاحية: "+localDate(r["expires_at"])).font(.caption).foregroundStyle(.secondary)
            }}
        }.task{await load()}.refreshable{await load()}
    }
    private func load()async{
        #if DEBUG
        if model.designPreview{rows=[["id":"B0C316E6-CA44-452E-92EA-D9C3B18A2991","title":"مشروب مع الشحن","session_id":2197,"choices":["قهوة","شاي"],"expires_at":"2099-01-01T00:00:00Z","used_at":NSNull()]];return}
        #endif
        do{rows=list(try await model.api("/customer/mobile/coupons"))}catch{issue=stationReadFailure(error)}
    }
    private func claim()async{guard !claiming,let id=Int(sessionID) else{return};claiming=true;issue=nil;defer{claiming=false};do{_=try await model.api("/customer/mobile/coupons/claim",method:"POST",body:["session_id":id]);await load()}catch{issue=stationWriteFailure(error)}}
}
@MainActor private struct StaffMobileRequests113:View{
    @ObservedObject var model:StationAppModel
    @State private var rows:[[String:Any]]=[]
    @State private var query116=""
    @State private var kind116=""
    @State private var status116=""
    @State private var offset116=0
    @State private var total116=0
    @State private var issue:String?
    @State private var selected:[String:Any]?
    @State private var note=""
    @State private var status="in_progress"
    @State private var review=false
    @State private var saving=false
    @State private var share:NativeShareFile?
    var body:some View{
        ScreenBase("طلبات المساعدة والتقييمات"){
            TextField("الاسم أو الهاتف أو لوحة السيارة",text:$query116).textFieldStyle(.roundedBorder)
            Picker("نوع الطلب",selection:$kind116){Text("الكل").tag("");Text("طلبات الخدمة الملغاة").tag("rescue");Text("مساعدة").tag("help");Text("تقييم").tag("rating")}
            Picker("الحالة",selection:$status116){Text("الكل").tag("");Text("جديد").tag("new");Text("قيد التنفيذ").tag("in_progress");Text("تمت المعالجة").tag("resolved");Text("تعذر التنفيذ").tag("rejected")}
            Button("بحث وتحديث"){offset116=0;Task{await load()}}
            HStack{Button("السابق"){offset116=max(0,offset116-50);Task{await load()}}.disabled(offset116==0);Spacer();Text("\(offset116+rows.count) / \(total116)").font(.caption);Spacer();Button("التالي"){offset116+=50;Task{await load()}}.disabled(offset116+rows.count>=total116)}
            if let issue{Text(issue).font(.caption).foregroundStyle(.red)}
            if rows.isEmpty{NativeCard{Text("لا توجد طلبات مسجلة")}}
            ForEach(Array(rows.enumerated()),id:\.offset){_,r in NativeCard{
                HStack{Text(requestKind113(r["kind"])).font(.headline);Spacer();StatusPill(label:requestStatus113(r["status"]))}
                Text(textValue(r["full_name"])).font(.subheadline.bold())
                if let plate=r["plate_number"] as? String{Label(plate,systemImage:"car.fill")}
                Text(textValue(r["message"])).font(.subheadline)
                if let id=r["session_id"],!(id is NSNull){ValueLine(title:"الجلسة",value:textValue(id))}
                if let ch=r["charger_id"] as? String{ValueLine(title:"الشاحن",value:model.chargerName(ch))}
                if let lat=numeric(r["latitude"]),let lon=numeric(r["longitude"]),let url=URL(string:"https://maps.apple.com/?ll=\(lat),\(lon)"){Link("افتح موقع الطلب",destination:url)}
                if let phone=r["phone"] as? String,let url=URL(string:"tel:"+phone.filter{"+0123456789".contains($0)}){Link("اتصل بالزبون",destination:url)}
                if r["has_photo"] as? Bool == true{Button("عرض الصورة"){Task{await photo(r)}}}
                Button("تحديث حالة الطلب والرد"){selected=r;note=textValue(r["staff_note"],fallback:"");status="in_progress";review=true}.buttonStyle(StationSecondary120())
            }}
        }.task{await load()}.refreshable{await load()}
        .sheet(isPresented:$review){NavigationStack{Form{Picker("الحالة",selection:$status){Text("قيد المتابعة").tag("in_progress");Text("تمت المعالجة").tag("resolved");Text("تعذر التنفيذ").tag("rejected")};TextField("رد للزبون",text:$note,axis:.vertical);Button(saving ? "جارٍ الحفظ…":"تأكيد الحفظ"){Task{await save()}}.disabled(saving)}.navigationTitle("متابعة الطلب").toolbar{ToolbarItem(placement:.cancellationAction){Button("إغلاق"){review=false}}}}}
        .sheet(item:$share){f in NativeActivitySheet(items:[f.url])}
    }
    private func load()async{
        #if DEBUG
        if model.designPreview{rows=[["id":"preview","full_name":"زبون تجريبي","kind":"rescue","message":"طلب شحن متنقل في عمّان","status":"new","latitude":31.95,"longitude":35.91]];total116=1;return}
        #endif
        var p=URLComponents();p.path="/staff/service-center116";p.queryItems=[URLQueryItem(name:"q",value:query116),URLQueryItem(name:"offset",value:String(offset116))]
        if !kind116.isEmpty{p.queryItems?.append(URLQueryItem(name:"kind",value:kind116))};if !status116.isEmpty{p.queryItems?.append(URLQueryItem(name:"status",value:status116))}
        do{let response=try await model.api(p.string ?? "/staff/service-center116") as? [String:Any] ?? [:];rows=list(response["items"]);total116=Int(numeric(response["total"]) ?? 0);issue=nil}catch{issue=stationReadFailure(error)}
    }
    private func save()async{guard !saving,let r=selected else{return};saving=true;defer{saving=false};do{_=try await model.api("/staff/mobile/requests/\(textValue(r["id"]))/review",method:"POST",body:["status":status,"note":note]);review=false;await load()}catch{model.message=stationWriteFailure(error)}}
    private func photo(_ r:[String:Any])async{do{share=NativeShareFile(url:try await model.downloadNativeFile("/staff/mobile/requests/\(textValue(r["id"]))/photo",title:"صورة الطلب"))}catch{issue=stationReadFailure(error)}}
}
@MainActor private struct StaffCoupon113:View{
    @ObservedObject var model:StationAppModel
    @State private var code=""
    @State private var choice=""
    @State private var scanning=false
    @State private var confirm=false
    @State private var working=false
    @State private var coupon:[String:Any]=[:]
    @State private var issue:String?
    var body:some View{
        ScreenBase("تسليم كوبون المشروب"){
            NavigationLink{StaffCouponHistory116(model:model)}label:{NativeCard{Label("سجل إصدار وتسليم الكوبونات",systemImage:"clock.arrow.circlepath")}}.buttonStyle(.plain)

            NativeCard{VStack(alignment:.leading,spacing:12){
                TextField("رقم الكوبون",text:$code).textFieldStyle(.roundedBorder).textInputAutocapitalization(.never)
                Button("امسح QR الكوبون"){scanning=true}.buttonStyle(StationSecondary120())
                Button("التحقق من الكوبون"){Task{await read()}}.buttonStyle(StationPrimary120()).disabled(working || code.isEmpty)
                if !coupon.isEmpty{
                    Text(textValue(coupon["title"])).font(.headline)
                    Text("الجلسة #"+textValue(coupon["session_id"])).font(.caption)
                    Picker("المشروب المسلّم",selection:$choice){Text("اختر المشروب").tag("");ForEach((coupon["choices"] as? [String]) ?? [],id:\.self){Text($0).tag($0)}}
                    Button("تأكيد تسليم المشروب واستخدام الكوبون"){confirm=true}.buttonStyle(StationPrimary120()).disabled(choice.isEmpty || working)
                }
                if let issue{Text(issue).font(.caption).foregroundStyle(.red)}
            }}
        }.sheet(isPresented:$scanning){QRScannerView(onCode:{value in code=value.replacingOccurrences(of:"tartory-coupon:",with:"");scanning=false;coupon=[:]},onCancel:{scanning=false})}
        .confirmationDialog("هل سلّمت المشروب للزبون؟",isPresented:$confirm,titleVisibility:.visible){Button("نعم، تأكيد الاستخدام"){Task{await consume()}};Button("إلغاء",role:.cancel){}}
        .onChange(of:code){_ in coupon=[:];choice=""}
    }
    private func token()->String{code.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:"tartory-coupon:",with:"")}
    private func read()async{guard UUID(uuidString:token()) != nil else{issue="رقم الكوبون غير صالح";return};working=true;issue=nil;defer{working=false};do{coupon=try await model.api("/staff/mobile/coupons/\(token())") as? [String:Any] ?? [:]}catch{issue=stationReadFailure(error)}}
    private func consume()async{guard !working else{return};working=true;issue=nil;defer{working=false};do{_=try await model.api("/staff/mobile/coupons/consume",method:"POST",body:["coupon_id":token(),"choice":choice,"confirmed":true]);coupon=[:];code="";choice="";model.message="تم تسجيل تسليم المشروب؛ الكوبون مستخدم الآن"}catch{issue=stationWriteFailure(error)}}
}

private extension StationAppModel{
    func setPreference113(_ key:String,_ value:Any){UserDefaults.standard.set(value,forKey:noticeScope+".preference."+key);objectWillChange.send()}
    var lowBalanceEnabled113:Bool{UserDefaults.standard.bool(forKey:noticeScope+".preference.low-balance-enabled")}
    var lowBalanceLimit113:Double{let value=UserDefaults.standard.double(forKey:noticeScope+".preference.low-balance-limit");return value>0 ? value:2}
    func targetEnabled113(_ id:String)->Bool{UserDefaults.standard.bool(forKey:noticeScope+".preference.target-enabled."+id)}
    func targetSOC113(_ id:String)->Int{let value=UserDefaults.standard.integer(forKey:noticeScope+".preference.target-soc."+id);return value>0 ? value:80}
}
@MainActor private struct SessionTarget113:View{
    @ObservedObject var model:StationAppModel
    let sessionID:String
    @State private var estimate:[String:Any]=[:]
    var body:some View{NativeCard{
        Toggle("نبهني عند نسبة بطارية محددة",isOn:Binding(get:{model.targetEnabled113(sessionID)},set:{v in model.setPreference113("target-enabled."+sessionID,v)}))
        if model.targetEnabled113(sessionID){Stepper("النسبة المطلوبة: \(model.targetSOC113(sessionID))%",value:Binding(get:{model.targetSOC113(sessionID)},set:{v in model.setPreference113("target-soc."+sessionID,v)}),in:50...100,step:5)}
        if estimate["available"] as? Bool == true {
            if estimate["reached"] as? Bool == true{Text("وصلت إلى النسبة المطلوبة").font(.subheadline).foregroundStyle(StationStyle.green)}
            else{Text("تقدير الوصول إلى \(model.targetSOC113(sessionID))%: \(textValue(estimate["low_minutes"]))–\(textValue(estimate["high_minutes"])) دقيقة").font(.subheadline.bold())}
        }else{Text("تقدير الوقت غير متوفر؛ نحتاج قراءات بطارية كافية وحديثة").font(.caption).foregroundStyle(.secondary)}
        Text("التنبيه حسب قراءة البطارية التي يرسلها الشاحن. لا يوقف الشحن تلقائيًا، ويعمل حاليًا أثناء تحديث التطبيق.").font(.caption).foregroundStyle(.secondary)
    }.task(id:"\(sessionID)-\(model.targetSOC113(sessionID))-\(model.lastRefreshed?.timeIntervalSince1970 ?? 0)"){
        if model.designPreview{return}
        do{estimate=try await model.api("/customer/mobile/sessions/\(sessionID)/estimate?target=\(model.targetSOC113(sessionID))") as? [String:Any] ?? [:]}catch{if !stationCancelled(error){estimate=[:]}}
    }}
}
@MainActor private struct StartRequestStatus113:View{
    @ObservedObject var model:StationAppModel
    let row:[String:Any]
    private var state:String{textValue(row["state"])}
    private var status:String{
        if state=="bound"{return "بدأت الجلسة وتم ربطها بحسابك"}
        if state=="expired"{return "انتهت مهلة طلب البدء؛ تحقق من حالة الشاحن قبل إعادة المحاولة"}
        if ["rejected","expired"].contains(textValue(row["command_status"])){return "لم يقبل الشاحن طلب البدء"}
        return "طلب التشغيل مُرسل؛ بانتظار بدء الجلسة فعليًا"
    }
    var body:some View{NativeCard{
        Label(status,systemImage:state=="bound" ? "checkmark.circle.fill":"clock").font(.subheadline.bold())
        Text(model.chargerName(textValue(row["charger_id"]))+" · الفرد "+textValue(row["connector_id"])).font(.caption).foregroundStyle(.secondary)
        if let id=numeric(row["session_id"]){NavigationLink("افتح الجلسة"){SessionDetailScreen(model:model,initial:["id":Int(id),"status":"active"])}}
    }}
}

private extension StationAppModel {
    func liveState113(_ row:[String:Any],ended:Bool=false)->ChargingActivity113.ContentState{
        let telemetry=row["telemetry"] as? [String:Any] ?? [:]
        let bill=row["billing"] as? [String:Any] ?? [:]
        let power=telemetry["power_kw"] as? [String:Any]
        let soc=telemetry["soc_percent"] as? [String:Any]
        let readingDate=[power?["sampled_at"],soc?["sampled_at"],(telemetry["energy_wh"] as? [String:Any])?["sampled_at"]].compactMap{stationDate($0)}.max() ?? lastRefreshed ?? Date().addingTimeInterval(-120)
        return ChargingActivity113.ContentState(soc:soc?["stale"] as? Bool == true ? nil:numeric(soc?["value"]),power:power?["stale"] as? Bool == true ? nil:numeric(power?["value"]),energy:numeric(validValue(row["delivered_kwh"],row["energy_kwh"])),amount:numeric(validValue(bill["amount_jod"],row["approved_amount"],row["amount_jod"])),updatedAt:readingDate,ended:ended)
    }
    func startLive113(_ row:[String:Any])async{
        guard isCustomer,!designPreview,ActivityAuthorizationInfo().areActivitiesEnabled else{message="متابعة شاشة القفل غير متاحة. راجع إعدادات Live Activities للتطبيق";return}
        let id=textValue(row["id"])
        guard !Activity<ChargingActivity113>.activities.contains(where:{$0.attributes.accountScope==noticeScope && $0.attributes.sessionID==id}) else{return}
        let attributes=ChargingActivity113(accountScope:noticeScope,sessionID:id,chargerName:chargerName(textValue(row["charger_id"])))
        let state=liveState113(row)
        do{_=try Activity<ChargingActivity113>.request(attributes:attributes,content:ActivityContent(state:state,staleDate:state.updatedAt.addingTimeInterval(60)),pushType:nil)}
        catch{message="تعذر فتح متابعة شاشة القفل؛ تأكد من تفعيل Live Activities ومن تثبيت امتداد التطبيق"}
    }
    func syncLiveActivities113()async{
        guard isCustomer,!designPreview else{return}
        let active=list(portal["active"])
        for activity in Activity<ChargingActivity113>.activities where activity.attributes.accountScope==noticeScope {
            if let row=active.first(where:{textValue($0["id"])==activity.attributes.sessionID}){
                let state=liveState113(row)
                await activity.update(ActivityContent(state:state,staleDate:state.updatedAt.addingTimeInterval(60)))
            }else if let row=list(portal["history"]).first(where:{textValue($0["id"])==activity.attributes.sessionID && textValue($0["status"]) != "active"}){
                await activity.end(ActivityContent(state:liveState113(row,ended:true),staleDate:Date()),dismissalPolicy:.default)
            }
        }
    }
    func endLiveActivities113()async{
        for activity in Activity<ChargingActivity113>.activities where activity.attributes.accountScope==noticeScope{await activity.end(nil,dismissalPolicy:.immediate)}
    }
}

@MainActor private struct OwnerMobileSettings113:View {
    @ObservedObject var model:StationAppModel
    @State private var minutes=5
    @State private var saving=false
    @State private var issue:String?
    var body:some View{
        ScreenBase("مهلة تأكيد الدور"){
            NativeCard{
                Stepper("مهلة الرد بعد النداء: \(minutes) دقائق",value:$minutes,in:2...30)
                Text("عند انتهاء المهلة يُؤجّل رقم الدور فقط. لا يُرسل أي أمر للشاحن ولا تتوقف جلسة شحن. العودة بعد التأجيل تكون لآخر فئة الأولوية.").font(.caption).foregroundStyle(.secondary)
                Button(saving ? "جارٍ الحفظ…":"حفظ المهلة"){Task{await save()}}.buttonStyle(StationPrimary120()).disabled(saving)
                if let issue{Text(issue).foregroundStyle(.red).font(.caption)}
            }
        }.task{do{let r=try await model.api("/owner/mobile/settings") as? [String:Any] ?? [:];minutes=Int(numeric(r["queue_grace_minutes"]) ?? 5)}catch{issue=stationReadFailure(error)}}
    }
    private func save()async{guard !saving else{return};saving=true;defer{saving=false};do{_=try await model.api("/owner/mobile/settings",method:"PUT",body:["queue_grace_minutes":minutes]);model.message="تم حفظ مهلة النداء للأدوار الجديدة"}catch{issue=stationWriteFailure(error)}}
}

private func tariffText113(_ portal:[String:Any])->String{
    guard let plan=list(portal["tariff"]).first else{return "التعرفة غير متوفرة؛ راجع المحطة"}
    var calendar=Calendar(identifier:.gregorian);calendar.timeZone=TimeZone(identifier:"Asia/Amman")!
    let parts=calendar.dateComponents([.hour,.minute],from:Date());let minute=(parts.hour ?? 0)*60+(parts.minute ?? 0)
    guard let period=list(plan["periods"]).first(where:{minute>=Int(numeric($0["start_minute"]) ?? -1) && minute<Int(numeric($0["end_minute"]) ?? -1)}),numeric(period["price_jod"]) != nil else{return "حسب التعرفة الزمنية المعتمدة بالمحطة"}
    return amount(period["price_jod"])+" لكل kWh · تتغير حسب الفترة"
}

// MARK: Shareable error diagnostics 114
@MainActor private struct StationDiagnosticsView114:View {
    @Environment(\.dismiss) private var dismiss
    @State private var report=StationDiagnostics114.snapshot()
    @State private var shared:NativeShareFile?
    @State private var issue:String?
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    Text("هذا السجل يساعدنا نحدد الخدمة التي فشلت ووقت الخطأ وكوده. لا يحتوي كلمات مرور أو محتوى الطلبات أو بيانات الزبائن.").font(.subheadline)
                    Text("أعد تنفيذ المشكلة، ثم اضغط تحديث السجل وشاركه معنا.").font(.subheadline.bold())
                    HStack {
                        Button("تحديث السجل"){report=StationDiagnostics114.snapshot()}.buttonStyle(StationSecondary120())
                        Button("مشاركة ملف Logs"){
                            do {
                                report=StationDiagnostics114.snapshot()
                                let url=FileManager.default.temporaryDirectory.appendingPathComponent("AlTartory-Logs-\(UUID().uuidString).json")
                                try report.write(to:url,atomically:true,encoding:.utf8);shared=NativeShareFile(url:url)
                            } catch {issue="تعذر تجهيز السجل؛ حاول مجددًا"}
                        }.buttonStyle(StationPrimary120())
                    }
                    if let issue {Text(issue).foregroundStyle(.red)}
                    Text(report).font(.system(size:10,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading).environment(\.layoutDirection,.leftToRight)
                    Button("مسح السجل",role:.destructive){StationDiagnostics114.clear();report=StationDiagnostics114.snapshot()}.buttonStyle(StationSecondary120())
                }.padding()
            }.navigationTitle("سجل الأخطاء والتشخيص")
             .toolbar{ToolbarItem(placement:.cancellationAction){Button("إغلاق"){dismiss()}}}
             .sheet(item:$shared){NativeActivitySheet(items:[$0.url])}
        }.environment(\.layoutDirection, StationLang.direction)
    }
}



// Update116: native draggable rescue map, vehicle identifiers and linked workspaces.
@MainActor private struct RescueMap116: UIViewRepresentable {
    @Binding var latitude: String
    @Binding var longitude: String
    @Binding var confirmed: Bool
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> MKMapView {
        let view=MKMapView();view.delegate=context.coordinator
        view.setRegion(MKCoordinateRegion(center:CLLocationCoordinate2D(latitude:31.9539,longitude:35.9106),span:MKCoordinateSpan(latitudeDelta:0.09,longitudeDelta:0.09)),animated:false)
        let tap=UITapGestureRecognizer(target:context.coordinator,action:#selector(Coordinator.tap(_:)))
        tap.cancelsTouchesInView=false;view.addGestureRecognizer(tap)
        view.accessibilityLabel="خريطة مكان السيارة. اضغط لتحديد الدبوس أو اسحبه إلى مكان السيارة"
        return view
    }
    func updateUIView(_ view: MKMapView, context: Context) {
        context.coordinator.parent=self
        guard let lat=Double(latitude),let lon=Double(longitude),CLLocationCoordinate2DIsValid(CLLocationCoordinate2D(latitude:lat,longitude:lon)) else {return}
        let point=CLLocationCoordinate2D(latitude:lat,longitude:lon)
        let c=context.coordinator
        if let previous=c.lastCoordinate,abs(previous.latitude-lat)<0.0000001,abs(previous.longitude-lon)<0.0000001{return}
        c.lastCoordinate=point
        if let pin=c.pin {pin.coordinate=point} else {let pin=MKPointAnnotation();pin.title="مكان السيارة";pin.coordinate=point;c.pin=pin;view.addAnnotation(pin)}
        if !view.region.contains116(point) {view.setRegion(MKCoordinateRegion(center:point,span:MKCoordinateSpan(latitudeDelta:0.012,longitudeDelta:0.012)),animated:true)}
    }
    final class Coordinator:NSObject,MKMapViewDelegate {
        var parent:RescueMap116
        var pin:MKPointAnnotation?
        var lastCoordinate:CLLocationCoordinate2D?
        init(_ parent:RescueMap116){self.parent=parent}
        func select(_ p:CLLocationCoordinate2D){guard CLLocationCoordinate2DIsValid(p) else{return};parent.latitude=String(p.latitude);parent.longitude=String(p.longitude);parent.confirmed=false}
        @objc func tap(_ gesture:UITapGestureRecognizer){guard gesture.state == .ended,let map=gesture.view as? MKMapView else{return};select(map.convert(gesture.location(in:map),toCoordinateFrom:map))}
        func mapView(_ mapView:MKMapView,viewFor annotation:MKAnnotation)->MKAnnotationView? {
            guard annotation is MKPointAnnotation else{return nil}
            let id="car-location116",view=(mapView.dequeueReusableAnnotationView(withIdentifier:id) as? MKMarkerAnnotationView) ?? MKMarkerAnnotationView(annotation:annotation,reuseIdentifier:id)
            view.annotation=annotation;view.isDraggable=true;view.canShowCallout=true;view.markerTintColor=UIColor.systemOrange;view.glyphImage=UIImage(systemName:"car.fill");return view
        }
        func mapView(_ mapView:MKMapView,annotationView view:MKAnnotationView,didChange newState:MKAnnotationView.DragState,fromOldState oldState:MKAnnotationView.DragState){if newState == .ending,let p=view.annotation?.coordinate{select(p)};if newState == .ending || newState == .canceling{view.dragState = .none}}
    }
}
private extension MKCoordinateRegion {
    func contains116(_ p:CLLocationCoordinate2D)->Bool {abs(p.latitude-center.latitude)<span.latitudeDelta*0.43 && abs(p.longitude-center.longitude)<span.longitudeDelta*0.43}
}

@MainActor private struct VehicleRegistry116:View {
    @ObservedObject var model:StationAppModel
    @State private var rows:[[String:Any]]=[]
    @State private var query=""
    @State private var archived=false
    @State private var loading=false
    @State private var issue:String?
    private var service:NativeService?{nativeServiceCatalog.first{$0.id=="vehicle_registry76.vehicle_registry" || $0.path=="/api/vehicle-registry"}}
    var body:some View {
        ScreenBase("السيارات والشواصي وMAC") {
            TextField("اسم صاحب الحساب أو الهاتف أو اللوحة أو الشصي أو MAC",text:$query).textFieldStyle(.roundedBorder).onSubmit{Task{await load()}}
            Toggle("إظهار السيارات المؤرشفة",isOn:$archived)
            Button("بحث وتحديث"){Task{await load()}}.buttonStyle(StationPrimary120()).disabled(loading)
            if loading{ProgressView("جارٍ تحميل سجل السيارات…")}
            if let issue{NativeCard{Text(issue).foregroundStyle(.red);Button("إعادة المحاولة"){Task{await load()}}}}
            if !loading && rows.isEmpty && issue==nil {NativeCard{Text("لا توجد سيارات ضمن البحث")}}
            ForEach(Array(rows.enumerated()),id:\.offset){_,row in
                NavigationLink{VehicleDetail116(model:model,row:row,service:service)}label:{NativeCard{
                    HStack{Image(systemName:"car.fill").foregroundStyle(StationStyle.blue);Text(textValue(row["plate_number"],fallback:"سيارة بدون لوحة")).font(.headline);Spacer();Image(systemName:"chevron.left").font(.caption)}
                    Text(textValue(row["customer_name"],fallback:"حساب غير مرتبط")).font(.subheadline)
                    Text("الشصي: "+textValue(row["chassis_number"])).font(.caption).foregroundStyle(.secondary)
                    Text("MAC: "+textValue(row["mac_address"])).font(.caption.monospaced()).foregroundStyle(.secondary)
                    if let fleet=row["fleet_name"] as? String,!fleet.isEmpty{Label(fleet,systemImage:"building.2")}
                }}.buttonStyle(.plain)
            }
        }.task{await load()}.refreshable{await load()}
    }
    private func load()async{
        guard !loading else{return};loading=true;issue=nil;defer{loading=false}
        #if DEBUG
        if model.designPreview{rows=[["record_type":"vehicle","vehicle_id":9,"plate_number":"11-7764","customer_name":"حساب تجريبي","chassis_number":"WDBFA67E1RF086651","mac_address":"90.12.A1.70.05.9F"]];return}
        #endif
        var p=URLComponents();p.path="/api/vehicle-registry";p.queryItems=[URLQueryItem(name:"q",value:query),URLQueryItem(name:"include_archived",value:archived ? "true":"false")]
        do{rows=list(try await model.api(p.string ?? "/api/vehicle-registry"))}catch{issue=stationReadFailure(error)}
    }
}
@MainActor private struct VehicleDetail116:View {
    @ObservedObject var model:StationAppModel
    @State var row:[String:Any]
    var service:NativeService?
    @State private var edit:String?
    private var vehicleID:Int?{numeric(row["vehicle_id"]).map{Int($0)}}
    var body:some View{
        ScreenBase("تفاصيل السيارة"){
            NativeCard{
                Label(textValue(row["plate_number"]),systemImage:"car.fill").font(.title2.bold())
                ValueLine(title:"صاحب الحساب",value:textValue(row["customer_name"]))
                ValueLine(title:"رقم الهاتف",value:textValue(row["customer_phone"]))
                ValueLine(title:"رقم الشصي",value:textValue(row["chassis_number"]))
                ValueLine(title:"عنوان MAC",value:textValue(row["mac_address"]))
                ValueLine(title:"المحفظة المرتبطة",value:textValue(row["wallet_id"]))
                if let name=row["fleet_name"] as? String,!name.isEmpty {ValueLine(title:"الأسطول",value:name);ValueLine(title:"السائق",value:textValue(row["driver_name"]))}
                ValueLine(title:"الجلسات المسجلة",value:textValue(row["sessions"]))
                ValueLine(title:"آخر جلسة",value:localDate(row["last_session"]))
            }
            if vehicleID != nil && (row["archived_at"] == nil || row["archived_at"] is NSNull){
                NativeCard{
                    Button("تعديل رقم الشصي"){edit="vin"}
                    Button(textValue(row["mac_address"],fallback:"").isEmpty ? "إضافة MAC وربط بطاقته بالحساب":"تعديل MAC وبطاقته"){edit="mac"}
                    Text("الشصي وMAC حقلان مستقلان. يتم التحقق من ملكية المحفظة وعدم وجود جلسة نشطة أو ربط متعارض قبل الحفظ.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if let service{
                let context=nativeRecordContext(row,service:service,inherited:[:])
                NavigationLink{NativeRecordDetail(model:model,service:service,row:row,context:context)}label:{NativeCard{Label("بيانات السيارة وإجراءات الربط والأرشفة",systemImage:"slider.horizontal.3")}}.buttonStyle(.plain)
                RelatedRecords116(model:model,context:context)
            }
        }.sheet(isPresented:Binding(get:{edit != nil},set:{if !$0{edit=nil}})){
            if let mode=edit,let id=vehicleID{VehicleIdentifierEdit116(model:model,vehicleID:id,mode:mode,original:mode=="mac" ? textValue(row["mac_address"],fallback:""):textValue(row["chassis_number"],fallback:""),ownerName:textValue(row["customer_name"])) {value in row[mode=="mac" ? "mac_address":"chassis_number"]=value;edit=nil}}
        }
    }
}
@MainActor private struct VehicleIdentifierEdit116:View {
    @ObservedObject var model:StationAppModel
    var vehicleID:Int
    var mode:String
    var original:String
    var ownerName:String
    var done:(String)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var value=""
    @State private var confirm=false
    @State private var saving=false
    @State private var issue:String?
    private var cleaned:String{value.trimmingCharacters(in:.whitespacesAndNewlines).uppercased()}
    private var valid:Bool{cleaned.range(of:mode=="mac" ? "^([0-9A-F]{12}|([0-9A-F]{2}\\.){5}[0-9A-F]{2}|([0-9A-F]{2}:){5}[0-9A-F]{2}|([0-9A-F]{2}-){5}[0-9A-F]{2}|[0-9A-F]{4}(\\.[0-9A-F]{4}){2})$":"^[A-HJ-NPR-Z0-9]{17}$",options:.regularExpression) != nil}
    var body:some View{
        NavigationStack{Form{
            Section("الحساب المرتبط"){Text(ownerName);Text("القيمة السابقة: "+(original.isEmpty ? "غير مسجلة":original)).font(.caption)}
            Section(mode=="mac" ? "عنوان MAC مستقل عن الشصي":"رقم الشصي · 17 خانة"){
                TextField(mode=="mac" ? "90.12.A1.70.05.9F":"رقم الشصي",text:$value).textInputAutocapitalization(.characters).autocorrectionDisabled().environment(\.layoutDirection,.leftToRight)
                if mode=="mac"{Text("يُنشأ أو يُربط كرت بنفس عنوان MAC بمحفظة صاحب السيارة. البطاقة المعطلة سابقًا لا تُفعّل تلقائيًا.").font(.footnote)}
                else{Text("يحفظ سجل الشحن والفواتير السابق، ولا يغيّر عنوان MAC.").font(.footnote)}
            }
            if let issue{Section{Text(issue).foregroundStyle(.red)}}
            Section{Button(saving ? "جارٍ الحفظ…":"مراجعة وحفظ"){confirm=true}.disabled(!valid || saving || cleaned==original)}
        }.interactiveDismissDisabled(saving).navigationTitle(mode=="mac" ? "تعديل MAC":"تعديل الشصي").toolbar{ToolbarItem(placement:.cancellationAction){Button("إلغاء"){dismiss()}.disabled(saving)}}
        .onAppear{value=original}
        .confirmationDialog("تأكيد تعديل بيانات السيارة",isPresented:$confirm,titleVisibility:.visible){Button("تأكيد الحفظ"){Task{await save()}};Button("إلغاء",role:.cancel){}}message:{Text("الحساب: "+ownerName+"\nالقيمة الجديدة: "+cleaned)}
        }
    }
    private func save()async{guard !saving,valid else{return};saving=true;issue=nil;defer{saving=false};let next=cleaned
        let body:[String:Any]=mode=="mac" ? ["mac_address":next,"expected_mac":original,"confirmed":true]:["chassis_number":next,"expected_identifier":original,"confirmed":true]
        do{_=try await model.api("/api/vehicle-registry/vehicles/\(vehicleID)/"+(mode=="mac" ? "mac":"identifier"),method:"PUT",body:body);done(next)}catch{issue=stationWriteFailure(error)}
    }
}

@MainActor private struct RelatedRecords116:View{
    @ObservedObject var model:StationAppModel
    let context:[String:Any]
    private func op(_ id:String)->NativeService?{nativeServiceCatalog.first{$0.id==id && model.serviceVisible($0)}}
    var body:some View{
        if context["wallet_id"] != nil,let service=nativeServiceCatalog.first(where:{$0.path=="/api/wallets/{wallet_id}/ledger" && model.serviceVisible($0)}){NavigationLink{NativeServiceScreen(model:model,service:service,context:context)}label:{NativeCard{Label("حركات المحفظة المرتبطة",systemImage:"wallet.bifold.fill")}}.buttonStyle(.plain)}
        if context["company_id"] != nil,let service=nativeServiceCatalog.first(where:{$0.path=="/api/fleets/{company_id}/report" && model.serviceVisible($0)}){NavigationLink{NativeServiceScreen(model:model,service:service,context:context)}label:{NativeCard{Label("كشف حساب الأسطول",systemImage:"doc.text")}}.buttonStyle(.plain)}
        if context["customer_id"] != nil,let service=nativeServiceCatalog.first(where:{$0.path=="/owner/points/customers/{customer_id}" && model.serviceVisible($0)}){NavigationLink{NativeServiceScreen(model:model,service:service,context:context)}label:{NativeCard{Label("نقاط صاحب الحساب وحركاتها",systemImage:"star.fill")}}.buttonStyle(.plain)}
    }
}
@MainActor private struct ServiceWorkspace116:View{
    @ObservedObject var model:StationAppModel
    let group:String
    @State private var query=""
    private var allowed:[NativeService]{nativeServiceCatalog.filter{$0.group==group && model.serviceVisible($0)}}
    private var visible:[NativeService]{allowed.filter{query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)}}
    var body:some View{
        ScreenBase(group){
            TextField("بحث داخل القسم",text:$query).textFieldStyle(.roundedBorder)
            if group=="السيارات والشواصي" && ["owner","manager"].contains(model.role){NavigationLink{VehicleRegistry116(model:model)}label:{NativeCard{Label("دليل السيارات · الشصي وMAC والحساب",systemImage:"car.2.fill").font(.headline)}}.buttonStyle(.plain)}
            ForEach(visible.filter{!$0.isWrite && !$0.file && $0.parameters.allSatisfy{!$0.required || $0.location != "path"}}){service in
                NavigationLink{NativeServiceScreen(model:model,service:service)}label:{NativeServiceLink(service:service)}.buttonStyle(.plain)
            }
            DisclosureGroup("الإجراءات والإضافة والتصدير"){
                ForEach(visible.filter{$0.isWrite || $0.file || $0.parameters.contains{$0.required && $0.location=="path"}}){service in NavigationLink{NativeServiceScreen(model:model,service:service)}label:{NativeServiceLink(service:service)}.buttonStyle(.plain)}
            }
            Text("افتح السجل من القائمة للوصول لإجراءاته مع تعبئة الحساب أو السيارة تلقائيًا. كل إجراء يخضع لصلاحيات حسابك وتأكيد الحفظ.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

@MainActor private struct StaffCouponHistory116:View {
    @ObservedObject var model:StationAppModel
    @State private var rows:[[String:Any]]=[]
    @State private var query=""
    @State private var offset=0
    @State private var total=0
    @State private var loading=false
    @State private var issue:String?
    var body:some View{
        ScreenBase("سجل الكوبونات"){
            TextField("الاسم أو الهاتف أو رقم الجلسة",text:$query).textFieldStyle(.roundedBorder)
            Button("بحث"){offset=0;Task{await load()}}.disabled(loading)
            if loading{ProgressView()}
            if let issue{Text(issue).foregroundStyle(.red)}
            ForEach(Array(rows.enumerated()),id:\.offset){_,r in NativeCard{
                Text(textValue(r["full_name"])).font(.headline)
                ValueLine(title:"الجلسة",value:textValue(r["session_id"]))
                Text(textValue(r["title"]))
                if stationDate(r["used_at"]) != nil{StatusPill(label:"مستخدم · "+textValue(r["used_choice"]));Text(localDate(r["used_at"])).font(.caption)}
                else if let expiry=stationDate(r["expires_at"]),expiry<Date(){StatusPill(label:"منتهي",color:.gray)}
                else{StatusPill(label:"متاح")}
                Text("تاريخ الإصدار: "+localDate(r["created_at"])).font(.caption).foregroundStyle(.secondary)
            }}
            if !loading && rows.isEmpty && issue==nil{NativeCard{Text("لا توجد كوبونات ضمن البحث")}}
            HStack{Button("السابق"){offset=max(0,offset-50);Task{await load()}}.disabled(offset==0 || loading);Spacer();Text("\(offset+rows.count) / \(total)");Spacer();Button("التالي"){offset+=50;Task{await load()}}.disabled(offset+rows.count>=total || loading)}
        }.task{await load()}.refreshable{await load()}
    }
    private func load()async{guard !loading else{return};loading=true;issue=nil;defer{loading=false}
        var parts=URLComponents();parts.path="/staff/coupon-history116";parts.queryItems=[URLQueryItem(name:"q",value:query),URLQueryItem(name:"offset",value:String(offset))]
        do{let data=try await model.api(parts.string ?? "/staff/coupon-history116") as? [String:Any] ?? [:];rows=list(data["items"]);total=Int(numeric(data["total"]) ?? 0)}catch{issue=stationReadFailure(error)}
    }
}

// Glass117: native presentation only. All account/charging operations remain on 116.
private struct GlassBackground117:View {
    var body:some View {
        LinearGradient(colors:[Color(red:0.98,green:0.94,blue:0.88),Color(red:0.99,green:0.98,blue:0.96),Color(red:0.96,green:0.94,blue:0.91)],startPoint:.topLeading,endPoint:.bottomTrailing)
            .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}
private struct GlassSurface117:ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduced
    var radius:CGFloat=22
    func body(content:Content)->some View {
        content.background {
            let shape=RoundedRectangle(cornerRadius:radius,style:.continuous)
            shape.fill(LinearGradient(colors:reduced ? [.white,.white]:[Color.white,Color(red:0.99,green:0.98,blue:0.96)],startPoint:.topLeading,endPoint:.bottomTrailing))
        }
        .overlay(RoundedRectangle(cornerRadius:radius,style:.continuous).stroke(LinearGradient(colors:[.white,Color.white.opacity(0.55),StationStyle.blue.opacity(0.10)],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:1))
    }
}
private extension View {
    func glass117(_ radius:CGFloat=22)->some View{modifier(GlassSurface117(radius:radius))}
}
private struct GlassPrimary117:ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration)->some View {
        configuration.label.foregroundStyle(.white)
            .background(StationStyle.blue,in:RoundedRectangle(cornerRadius:16,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(Color.white.opacity(0.16),lineWidth:1))
            .opacity(enabled ? (configuration.isPressed ? 0.78:1):0.42)
    }
}
// Presentation only. Native roles, enabled state, confirmation and action closures stay intact.
private struct StationPrimary120:ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:15,weight:.semibold))
            .multilineTextAlignment(.center).padding(.horizontal,16).padding(.vertical,10)
            .frame(minHeight:48).foregroundStyle(.white)
            .background {
                let shape=RoundedRectangle(cornerRadius:16,style:.continuous)
                if configuration.role == .destructive {shape.fill(Color.red)} else {shape.fill(.tint)}
            }
            .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(Color.white.opacity(0.16),lineWidth:1))
            .contentShape(RoundedRectangle(cornerRadius:16,style:.continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.78:1):0.42)
    }
}
private struct StationSecondary120:ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration:Configuration)->some View {
        let color=configuration.role == .destructive ? Color.red:StationStyle.blue
        configuration.label.font(.system(size:14,weight:.semibold))
            .multilineTextAlignment(.center).padding(.horizontal,14).padding(.vertical,9)
            .frame(minHeight:46).foregroundStyle(color)
            .background(color.opacity(configuration.isPressed ? 0.15:0.07),in:RoundedRectangle(cornerRadius:16,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:16,style:.continuous).strokeBorder(color.opacity(0.20),lineWidth:1))
            .contentShape(RoundedRectangle(cornerRadius:16,style:.continuous))
            .opacity(enabled ? 1:0.42)
    }
}
private struct GlassTabBar117:View {
    @Binding var selection:Int
    let items:[(Int,String,String)]
    var body:some View {
        HStack(spacing:3) {
            ForEach(Array(items.enumerated()),id:\.offset){_,item in
                Button {selection=item.0} label:{
                    VStack(spacing:4){Image(systemName:item.2).font(.system(size:20,weight:selection==item.0 ? .semibold:.regular));Text(item.1).font(.system(size:10,weight:selection==item.0 ? .bold:.medium)).lineLimit(1).minimumScaleFactor(0.8)}
                        .foregroundStyle(selection==item.0 ? StationStyle.blue:StationStyle.ink.opacity(0.72))
                        .frame(maxWidth:.infinity,minHeight:52)
                        .background(selection==item.0 ? StationStyle.blue.opacity(0.11):Color.clear,in:RoundedRectangle(cornerRadius:18))
                }.buttonStyle(.plain).accessibilityLabel(item.1).accessibilityAddTraits(selection==item.0 ? .isSelected:[])
            }
        }.padding(6).glass117(26).padding(.horizontal,12).padding(.top,5).padding(.bottom,3)
    }
}
private struct GlassServiceTile117:View {
    let title:String
    let detail:String
    let icon:String
    var color:Color=StationStyle.blue
    var body:some View{
        HStack(spacing:9){
            Image(systemName:icon).font(.system(size:20,weight:.semibold)).foregroundStyle(color).frame(width:40,height:40).background(color.opacity(0.10),in:RoundedRectangle(cornerRadius:13,style:.continuous))
            VStack(alignment:.leading,spacing:5){Text(title).font(.system(size:13,weight:.bold));Text(detail).font(.system(size:11)).foregroundStyle(StationStyle.ink.opacity(0.74)).lineLimit(2).fixedSize(horizontal:false,vertical:true)}
            Spacer(minLength:0)
            Image(systemName:"chevron.left").font(.system(size:10,weight:.bold)).foregroundStyle(color).frame(width:20,height:28)
        }.foregroundStyle(StationStyle.ink).padding(12).frame(maxWidth:.infinity,minHeight:76,alignment:.leading).glass117(19)
    }
}
private struct GlassScan117:View {
    var diameter:CGFloat=132
    var body:some View {
        VStack(spacing:6){
            VStack(spacing:5){Image(systemName:"qrcode.viewfinder").font(.system(size:37,weight:.medium));Text("امسح QR").font(.system(size:18,weight:.bold));Text("وابدأ الشحن").font(.system(size:12,weight:.medium))}
                .foregroundStyle(.white).frame(width:diameter,height:diameter)
                .background(LinearGradient(colors:[Color(red:0.82,green:0.32,blue:0.02),StationStyle.blue],startPoint:.topLeading,endPoint:.bottomTrailing),in:Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.95),lineWidth:2).padding(3))
                .overlay(Circle().stroke(StationStyle.blue.opacity(0.14),lineWidth:5).padding(-3))
            Text("اختر الفرد وأكد طلب الشحن").font(.system(size:11,weight:.medium)).foregroundStyle(StationStyle.blue)
        }.frame(maxWidth:.infinity).padding(.vertical,4).contentShape(Rectangle())
    }
}
private func glassQueueDetail117(_ rows:[[String:Any]],vehicleID:String)->String {
    let matching=rows.first{vehicleID.isEmpty || textValue($0["vehicle_id"],fallback:"")==vehicleID}
    guard let row=matching ?? rows.first(where:{$0["vehicle_id"]==nil || $0["vehicle_id"] is NSNull}) else{return rows.isEmpty ? "احجز دورك":"عندك دور لسيارة أخرى"}
    switch textValue(row["state"]){
    case "called":return "حان دورك · أكّد حضورك"
    case "admitted":return "تم تأكيد حضورك"
    case "paused":return "دورك مؤجّل"
    case "waiting":
        guard let ahead=numeric(row["ahead"]),ahead>=0 else{return "بانتظار النداء"}
        if ahead==0{return "بانتظار النداء"}
        if ahead==1{return "قدامك سيارة"}
        if ahead==2{return "قدامك سيارتين"}
        return "قدامك \(Int(ahead)) سيارة"
    default:return statusLabel(row["state"])
    }
}


// Category limits and diagnostics126. Native forms, existing authenticated API.
private let policyGroups126:[(String,String)]=[("chinese","الصيني"),("korean","الكوري"),("tesla","تسلا"),("european","الأوروبي")]
private let policyTypes126=["GBT","CCS1","CCS2","NACS","Type2"]
private func policyCurrent126(_ row:[String:Any])->Double? {
    let t=row["telemetry"] as? [String:Any] ?? [:]
    return numeric((t["current_a"] as? [String:Any])?["value"])
}
private func lowAlertFresh126(_ row:[String:Any],now:Date)->Bool {
    guard row["low_current"] as? Bool == true,
          let monitor=stationDate(row["_monitor_at"]),now.timeIntervalSince(monitor)>=0,now.timeIntervalSince(monitor)<=30,
          let t=row["telemetry"] as? [String:Any],let current=t["current_a"] as? [String:Any],
          let at=stationDate(current["at"]),now.timeIntervalSince(at)>=0,now.timeIntervalSince(at)<=30,
          let value=numeric(current["value"]),value>=0 else{return false}
    return true
}
private func policyKind126(_ kind:Any?)->String {
    ["limit_soc":"طلب إيقاف عند حد البطارية","limit_time":"طلب إيقاف عند حد المدة",
     "low_current":"تيار شحن منخفض","current_recovered":"عاد التيار واستقر"][textValue(kind)] ?? textValue(kind)
}
private struct PolicyGroup126:Codable {
    var limits_enabled=false
    var mode="either"
    var soc_limit=80
    var minutes_limit=30
    var low_enabled=false
    var amps_limit=30
    var low_seconds=120
    var startup_seconds=60
}

@MainActor private struct PolicyDashboard126:View {
    @ObservedObject var model:StationAppModel
    @State private var data:[String:Any]=[:]
    @State private var issue:String?
    var body:some View {
        ScreenBase("حدود الشحن والتنبيهات") {
            NativeCard {Text("متابعة التيار وحدود الجلسات حسب الفئة. تنبيه الأمبير لا يفصل السيارة.").font(.subheadline)}
            if model.isOwner {
                NavigationLink {PolicySettings126(model:model)}label:{SportQuickLink(title:"إعدادات الفئات",detail:"حد البطارية والوقت وتنبيه الأمبير",icon:"slider.horizontal.3")}.buttonStyle(.plain)
            }
            NavigationLink {PolicyDecisions126(model:model)}label:{SportQuickLink(title:"سجل قرارات النظام",detail:"القراءة والحد وحالة أمر الإيقاف",icon:"list.bullet.clipboard")}.buttonStyle(.plain)
            if model.isOwner || model.role=="manager" {
                NavigationLink {PolicyFaults126(model:model)}label:{SportQuickLink(title:"الأعطال المتكررة",detail:"حسب الماكينة والفرد والفترة",icon:"chart.bar.xaxis")}.buttonStyle(.plain)
            }
            if let issue {NativeCard{Text(issue).foregroundStyle(.red)}}
            if !data.isEmpty {
                let runtime=data["runtime"] as? [String:Any] ?? [:]
                if runtime["healthy"] as? Bool != true {NativeCard{Label("دورة المتابعة غير حديثة؛ أعد التحديث",systemImage:"exclamationmark.triangle").foregroundStyle(.orange)}}
                if runtime["dispatcher_ready"] as? Bool != true {NativeCard{Text("تنفيذ حدود الفصل ينتظر تفعيل الخدمة وقت فراغ المحطة. تنبيه الأمبير مستقل.").font(.caption).foregroundStyle(.secondary)}}
                SectionHeading(title:"الجلسات النشطة",detail:"القراءات الأقدم من 30 ثانية لا تُعرض كقراءات حالية")
                ForEach(Array(list(data["items"]).enumerated()),id:\.offset){_,row in session(row)}
                if list(data["items"]).isEmpty {NativeCard{Text("ما في جلسات نشطة حاليًا").foregroundStyle(.secondary)}}
            }
        }.task {
            await load()
            guard !model.designPreview else{return}
            while !Task.isCancelled {
                do{try await Task.sleep(nanoseconds:5_000_000_000)}catch{return}
                await load()
            }
        }.refreshable{await load()}
    }
    private func session(_ row:[String:Any])->some View {
        let t=row["telemetry"] as? [String:Any] ?? [:]
        let p=row["policy"] as? [String:Any] ?? [:]
        var alert=row
        alert["_monitor_at"]=data["at"]
        return NativeCard {
            VStack(alignment:.leading,spacing:9){
                Text(textValue(row["charger_name"])+" · فرد "+textValue(row["connector_id"])).font(.headline)
                Text("جلسة #\(textValue(row["id"])) · \(policyGroups126.first{$0.0==textValue(row["category"])}?.1 ?? "بدون فئة مفعلة")").font(.caption).foregroundStyle(.secondary)
                HStack{ValueLine(title:"الأمبير",value:"\(decimal(policyCurrent126(row))) A");ValueLine(title:"البطارية",value:"\(decimal((t["soc_percent"] as? [String:Any])?["value"],digits:0))%")}
                ValueLine(title:"المدة",value:"\(decimal(numeric(row["elapsed_seconds"]).map{$0/60},digits:1)) دقيقة")
                if lowAlertFresh126(alert,now:Date()) {Label("تيار الشحن منخفض · \(decimal(policyCurrent126(row))) أمبير",systemImage:"exclamationmark.triangle.fill").font(.subheadline.bold()).foregroundStyle(.red)}
                if t["current_a"]==nil {Text("قراءة الأمبير غير متاحة أو قديمة").font(.caption).foregroundStyle(.secondary)}
                if p["limits_enabled"] as? Bool == true && row["limits_cancelled"] as? Bool != true {Text("حدود هذه الجلسة محفوظة عند بدئها: \(textValue(p["soc_limit"]))% / \(textValue(p["minutes_limit"])) دقيقة · \(policyMode126(textValue(p["mode"])))").font(.caption).foregroundStyle(.secondary)}
                NavigationLink {PolicyDecisions126(model:model,initialSession:textValue(row["id"]))}label:{Label("سجل الجلسة",systemImage:"list.bullet.clipboard")}.font(.caption)
            }
        }
    }
    private func load()async {
        #if DEBUG
        if model.designPreview {data=policyPreview126();return}
        #endif
        do{data=try await model.api("/staff/policy126/monitor") as? [String:Any] ?? [:];model.categoryMonitor126=data;issue=nil;model.processNoticeSignals(model.collectNoticeSignals())}
        catch{if let value=stationReadFailure(error){issue=value}}
    }
}
private func policyMode126(_ mode:String)->String { ["soc":"النسبة فقط","time":"المدة فقط","either":"أول حد يتحقق"][mode] ?? mode }

@MainActor private struct PolicySettings126:View {
    @ObservedObject var model:StationAppModel
    @State private var groups:[String:PolicyGroup126]=[:]
    @State private var mapping:[String:String]=[:]
    @State private var outlets:[[String:Any]]=[]
    @State private var version:Int?
    @State private var ready=false
    @State private var confirmed=false
    @State private var saving=false
    @State private var issue:String?
    var body:some View {
        ScreenBase("إعدادات الفئات") {
            NativeCard {Text("القيم الجديدة للجلسات الجديدة. إطفاء الفئة يلغي طلباتها المعلقة؛ الأمر الذي أُرسل لا يمكن سحبه. لا نعيد الأمر تلقائيًا إذا كان الرد غير مؤكد.").font(.caption).foregroundStyle(.secondary)}
            if let issue {NativeCard{Text(issue).foregroundStyle(.red)}}
            if let _=version {
                if !ready {NativeCard{Text("خدمة الفصل غير مفعلة بعد. فعّلها وقت فراغ المحطة؛ تنبيه الأمبير متاح مستقلًا.").font(.caption).foregroundStyle(.orange)}}
                NativeCard {
                    VStack(alignment:.leading,spacing:10){
                        Text("تأكيد توزيع الفئات").font(.headline)
                        Text("اختَر الكوري والأوروبي حسب المنافذ الفعلية عندك؛ اسم السيارة لا يحدد الفئة.").font(.caption).foregroundStyle(.secondary)
                        ForEach(policyTypes126,id:\.self){type in
                            HStack {
                                Text(type).font(.subheadline.bold())
                                Spacer()
                                Picker("الفئة",selection:Binding(get:{mapping[type] ?? ""},set:{mapping[type]=$0})) {
                                Text("غير مصنّف").tag("")
                                ForEach(policyGroups126,id:\.0){group in Text(group.1).tag(group.0)}
                                }.labelsHidden()
                            }
                        }
                        ForEach(Array(outlets.enumerated()),id:\.offset){_,port in Text("\(textValue(port["charger_name"])) · \(textValue(port["connector_name"])) · \(textValue(port["type"]))").font(.caption).foregroundStyle(.secondary)}
                    }
                }
                ForEach(policyGroups126,id:\.0){group in
                    NativeCard {PolicyGroupEditor126(title:group.1,policy:Binding(get:{groups[group.0] ?? PolicyGroup126()},set:{groups[group.0]=$0}))}
                }
                NativeCard {Toggle("أؤكد توزيع الفئات وقيم الحدود والتنبيهات",isOn:$confirmed).font(.subheadline)}
                Button(saving ? "جارٍ الحفظ…":"حفظ إعدادات الفئات"){Task{await save()}}.buttonStyle(StationPrimary120()).disabled(saving || model.designPreview)
            }
        }.task{await load()}.refreshable{await load()}
    }
    private func load()async {
        #if DEBUG
        if model.designPreview {groups=Dictionary(uniqueKeysWithValues:policyGroups126.map{($0.0,PolicyGroup126())});mapping=["GBT":"chinese","NACS":"tesla","CCS1":"","CCS2":"","Type2":""];version=1;outlets=[["charger_name":"ماكينة تجريبية","connector_name":"فرد 6","type":"NACS"]];return}
        #endif
        do {
            let response=try await model.api("/owner/policy126/settings") as? [String:Any] ?? [:]
            guard let raw=response["config"] as? [String:Any],let values=raw["groups"] as? [String:Any],let versionValue=numeric(response["version"]) else {throw StationAPIError.message("تعذر قراءة إعدادات الفئات")}
            var next:[String:PolicyGroup126]=[:]
            for (key,_) in policyGroups126 {guard let value=values[key] else{throw StationAPIError.message("إعدادات الفئة غير مكتملة")};next[key]=try JSONDecoder().decode(PolicyGroup126.self,from:JSONSerialization.data(withJSONObject:value))}
            groups=next;let rawMapping=raw["mapping"] as? [String:Any] ?? [:];mapping=Dictionary(uniqueKeysWithValues:policyTypes126.map{($0,rawMapping[$0] as? String ?? "")});outlets=list(response["outlets"]);version=Int(versionValue);ready=response["dispatcher_ready"] as? Bool == true;confirmed=false;issue=nil
        }catch{if let value=stationReadFailure(error){issue=value}}
    }
    private func save()async {
        guard !saving,let version,!model.designPreview else{return};saving=true;defer{saving=false}
        do {
            let groupBody=try JSONSerialization.jsonObject(with:JSONEncoder().encode(groups))
            let mapBody:[String:Any]=Dictionary(uniqueKeysWithValues:policyTypes126.map{($0,(mapping[$0] ?? "").isEmpty ? NSNull() as Any:mapping[$0]! as Any)})
            _=try await model.api("/owner/policy126/settings",method:"PUT",body:["expected_version":version,"confirmed":confirmed,"config":["groups":groupBody,"mapping":mapBody]])
            model.message="تم الحفظ؛ القيم الجديدة للجلسات الجديدة";await load()
        }catch{issue=stationWriteFailure(error)}
    }
}

private struct PolicyGroupEditor126:View {
    let title:String
    @Binding var policy:PolicyGroup126
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            Text(title).font(.headline)
            Toggle("تشغيل حدود الفصل",isOn:$policy.limits_enabled)
            Picker("وضع الفصل",selection:$policy.mode){Text("النسبة فقط").tag("soc");Text("المدة فقط").tag("time");Text("أول حد يتحقق").tag("either")}
            Stepper("البطارية: \(policy.soc_limit)%",value:$policy.soc_limit,in:1...100)
            Stepper("مدة الجلسة: \(policy.minutes_limit) دقيقة",value:$policy.minutes_limit,in:5...240)
            Divider()
            Toggle("تشغيل تنبيه الأمبير",isOn:$policy.low_enabled)
            Stepper("التيار أقل من: \(policy.amps_limit) أمبير",value:$policy.amps_limit,in:1...1000)
            Stepper("استمرار الانخفاض: \(policy.low_seconds) ثانية",value:$policy.low_seconds,in:15...900,step:15)
            Stepper("تجاهل بداية الجلسة: \(policy.startup_seconds) ثانية",value:$policy.startup_seconds,in:30...300,step:15)
            Text("تنبيه الأمبير فقط لا يفصل السيارة. القراءة المفقودة أو القديمة لا تُحسب صفرًا.").font(.caption).foregroundStyle(.secondary)
        }.font(.subheadline)
    }
}

@MainActor private struct PolicyDecisions126:View {
    @ObservedObject var model:StationAppModel
    var initialSession=""
    @State private var sessionID=""
    @State private var data:[String:Any]=[:]
    @State private var offset=0
    @State private var issue:String?
    var body:some View {
        ScreenBase("سجل قرارات النظام") {
            NativeCard {TextField("رقم الجلسة (اختياري)",text:$sessionID).keyboardType(.numberPad);Button("بحث"){offset=0;Task{await load()}}.buttonStyle(StationSecondary120())}
            if let issue {NativeCard{Text(issue).foregroundStyle(.red)}}
            NativeCard{Text("قبول أمر الإيقاف لا يثبت توقف السيارة. نعرض سبب الماكينة والطلب المسجل كلًا على حدة؛ السبب غير المعروف لا نخمنه.").font(.caption).foregroundStyle(.secondary)}
            ForEach(Array(list(data["items"]).enumerated()),id:\.offset){_,row in event(row)}
            SectionHeading(title:"انتهاء الجلسات")
            ForEach(Array(list(data["stopped"]).enumerated()),id:\.offset){_,row in
                NativeCard {
                    Text("جلسة #\(textValue(row["session_id"])) · \(textValue(row["charger_name"])) · فرد \(textValue(row["connector_id"]))").font(.headline)
                    Text(textValue(row["stop_label"])+" · "+textValue(row["stop_reason"])).font(.subheadline)
                    Text(localDate(row["stopped_at"])).font(.caption).foregroundStyle(.secondary)
                    if row["recorded_action"] as? String != nil {Text("طلب مسجل: \(textValue(row["recorded_action"])) · \(textValue(row["recorded_actor"]))").font(.caption).foregroundStyle(.secondary)}
                }
            }
            if !data.isEmpty && list(data["items"]).isEmpty && list(data["stopped"]).isEmpty {NativeCard{Text("لا توجد سجلات مطابقة").foregroundStyle(.secondary)}}
            HStack{Button("السابق"){offset=max(0,offset-50);Task{await load()}}.disabled(offset==0);Spacer();Text("صفحة \(offset/50+1)");Spacer();Button("التالي"){offset+=50;Task{await load()}}.disabled(list(data["items"]).count<50 && list(data["stopped"]).count<50)}.font(.caption)
        }.task{sessionID=initialSession;await load()}.refreshable{await load()}
    }
    private func event(_ row:[String:Any])->some View {
        let d=row["details"] as? [String:Any] ?? [:]
        let t=d["telemetry"] as? [String:Any] ?? [:]
        let p=d["limits"] as? [String:Any] ?? [:]
        return NativeCard {
            VStack(alignment:.leading,spacing:8){
                Text(policyKind126(row["kind"])).font(.headline)
                Text("\(textValue(row["charger_name"])) · فرد \(textValue(row["connector_id"])) · جلسة #\(textValue(row["session_id"]))").font(.subheadline)
                Text(localDate(row["at"])).font(.caption).foregroundStyle(.secondary)
                if !p.isEmpty {Text("الحد وقت القرار: \(textValue(p["soc_limit"]))% / \(textValue(p["minutes_limit"])) دقيقة · إعداد #\(textValue(d["policy_version"]))").font(.caption)}
                ValueLine(title:"البطارية وقت القرار",value:"\(decimal((t["soc_percent"] as? [String:Any])?["value"],digits:0))%")
                ValueLine(title:"الأمبير وقت القرار",value:"\(decimal((t["current_a"] as? [String:Any])?["value"] ?? (d["current_a"] as? [String:Any])?["value"])) A")
                if let command=row["command_id"] as? String,!command.isEmpty {ValueLine(title:"حالة الأمر",value:statusLabel(row["command_status"]));Text(textValue(row["command_detail"])).font(.caption);ValueLine(title:"التوقف الفعلي",value:localDate(row["stopped_at"]));ValueLine(title:"سبب الماكينة",value:textValue(row["stop_reason"]))}
            }
        }
    }
    private func load()async {
        #if DEBUG
        if model.designPreview {data=policyDecisionPreview126();return}
        #endif
        var url=URLComponents();url.path="/staff/policy126/decisions";url.queryItems=[URLQueryItem(name:"offset",value:String(offset))]
        if !sessionID.isEmpty {guard let id=Int(nativeDigits(sessionID)),id>0 else{issue="رقم الجلسة غير صالح";return};url.queryItems?.append(URLQueryItem(name:"session_id",value:String(id)))}
        do{data=try await model.api(url.string ?? "/staff/policy126/decisions") as? [String:Any] ?? [:];issue=nil}catch{if let value=stationReadFailure(error){issue=value}}
    }
}

@MainActor private struct PolicyFaults126:View {
    @ObservedObject var model:StationAppModel
    @State private var days=7
    @State private var rows:[[String:Any]]=[]
    @State private var issue:String?
    var body:some View {
        ScreenBase("الأعطال المتكررة") {
            Picker("الفترة",selection:$days){Text("يوم").tag(1);Text("7 أيام").tag(7);Text("14 يومًا").tag(14);Text("31 يومًا").tag(31)}.pickerStyle(.segmented)
            NativeCard{Text("نحسب الدخول في Faulted مرة واحدة للحالة المستمرة. الأوامر غير المؤكدة والجلسات القصيرة مؤشرات مستقلة، ولا نعتبرها أعطالًا مؤكدة.").font(.caption).foregroundStyle(.secondary)}
            if let issue {NativeCard{Text(issue).foregroundStyle(.red)}}
            ForEach(Array(rows.enumerated()),id:\.offset){_,row in NativeCard{
                Text("\(textValue(row["charger_name"])) · فرد \(textValue(row["connector_id"]))").font(.headline)
                ValueLine(title:"مرات الدخول في عطل",value:textValue(row["fault_episodes"]))
                ValueLine(title:"أوامر بدء مرفوضة",value:textValue(row["rejected_starts"]))
                ValueLine(title:"أوامر بدء غير مؤكدة",value:textValue(row["unconfirmed_starts"]))
                ValueLine(title:"جلسات قصيرة للمراجعة",value:textValue(row["short_sessions"]))
                Text("آخر عطل: "+localDate(row["latest_fault"])).font(.caption).foregroundStyle(.secondary)
            }}
            if rows.isEmpty && issue==nil {NativeCard{Text("لا توجد مؤشرات ضمن الفترة").foregroundStyle(.secondary)}}
        }.task{await load()}.onChange(of:days){_ in Task{await load()}}.refreshable{await load()}
    }
    private func load()async {
        #if DEBUG
        if model.designPreview {rows=[["charger_name":"ماكينة تجريبية","connector_id":6,"fault_episodes":3,"rejected_starts":1,"unconfirmed_starts":2,"short_sessions":1,"latest_fault":ISO8601DateFormatter().string(from:Date())]];return}
        #endif
        do{let data=try await model.api("/staff/policy126/faults?days=\(days)") as? [String:Any] ?? [:];rows=list(data["items"]);issue=nil}catch{if let value=stationReadFailure(error){issue=value}}
    }
}

#if DEBUG
private func policyPreview126()->[String:Any] {
    let now=ISO8601DateFormatter().string(from:Date())
    return ["at":now,"runtime":["healthy":true,"dispatcher_ready":false],"alerts":[],"items":[["id":1001,"charger_id":"TEST_EVSE","charger_name":"ماكينة تجريبية","connector_id":6,"category":"tesla","elapsed_seconds":900,"low_current":true,"limits_cancelled":false,"policy":["limits_enabled":true,"mode":"either","soc_limit":80,"minutes_limit":30],"telemetry":["current_a":["value":24,"at":now],"soc_percent":["value":72,"at":now]]]]]
}
private func policyDecisionPreview126()->[String:Any] {
    let now=ISO8601DateFormatter().string(from:Date())
    return ["items":[["kind":"limit_soc","charger_name":"ماكينة تجريبية","connector_id":6,"session_id":1001,"at":now,"command_id":"fixture","command_status":"accepted","command_detail":"Accepted","details":["policy_version":2,"limits":["soc_limit":80,"minutes_limit":30],"telemetry":["soc_percent":["value":80],"current_a":["value":24]]]]],"stopped":[["session_id":1000,"charger_name":"ماكينة تجريبية","connector_id":1,"stop_label":"غير محدد","stop_reason":"Other","stopped_at":now]]]
}
#endif



// Live139: shared native telemetry and confirmed account-scoped stop controls.
private func liveReading139(_ session:[String:Any],key:String,digits:Int,unit:String)->String {
    let reading=(session["telemetry"] as? [String:Any])?[key] as? [String:Any]
    guard let value=numeric(reading?["value"]),value.isFinite else{return "غير متاحة"}
    return decimal(value,digits:digits)+" "+unit+((reading?["stale"] as? Bool == true) ? " · قراءة قديمة":"")
}
private func liveStopRequest139(role:String,id:Int)throws->(String,[String:Any]) {
    guard id>0,["customer","customer_vip","owner","manager","attendant"].contains(role) else{throw StationAPIError.message("لا تملك صلاحية إيقاف هذه الجلسة")}
    let customer=["customer","customer_vip"].contains(role)
    return (customer ? "/customer/sessions/\(id)/stop":"/staff/orders/\(id)/stop",[customer ? "command_id":"request_id":UUID().uuidString.lowercased()])
}
@MainActor private final class LiveStopStore139:ObservableObject {
    static let shared=LiveStopStore139()
    @Published private(set) var pending:Set<String>=[]
    func key(_ model:StationAppModel,_ id:Int)->String {model.noticeScope+":"+String(id)}
    func send(_ model:StationAppModel,_ id:Int)async {
        let token=key(model,id)
        guard !model.busy,!pending.contains(token),!model.designPreview else{return}
        let rows=model.isCustomer ? list(model.portal["active"]):list(model.staff["active"])
        guard rows.contains(where:{numeric($0["id"])==Double(id)}) else{model.message="الجلسة غير نشطة ضمن حسابك؛ حدّث البيانات أولًا";return}
        pending.insert(token);model.busy=true
        defer{model.busy=false}
        do{
            let(path,body)=try liveStopRequest139(role:model.role,id:id)
            _ = try await model.api(path,method:"POST",body:body)
            model.message="أُرسل طلب الإيقاف؛ الجلسة تبقى نشطة حتى يؤكد الشاحن انتهاءها."
            await model.refreshAfterWrite()
        }catch{
            // A transport failure may hide a successful write; do not repeat it.
            if case StationAPIError.http(let code,_) = error, (400..<500).contains(code){pending.remove(token)}
            model.message=stationWriteFailure(error)
        }
    }
}
private struct LiveReadings139:View {
    let session:[String:Any]
    private var telemetry:[String:Any]{session["telemetry"] as? [String:Any] ?? [:]}
    private var bill:[String:Any]{session["billing"] as? [String:Any] ?? [:]}
    var body:some View {
        VStack(spacing:12){
            VStack(spacing:5){
                Text("نسبة البطارية").font(.caption).foregroundStyle(.secondary)
                Text(liveReading139(session,key:"soc_percent",digits:0,unit:"%")).font(.system(size:30,weight:.bold,design:.rounded)).foregroundStyle(StationStyle.orange).monospacedDigit().minimumScaleFactor(0.6)
                if let soc=numeric((telemetry["soc_percent"] as? [String:Any])?["value"]){ProgressView(value:min(max(soc,0),100),total:100).tint(StationStyle.orange)}
            }.padding(14).frame(maxWidth:.infinity).background(StationStyle.orange.opacity(0.07),in:RoundedRectangle(cornerRadius:16))
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:12){
                reading("الطاقة المسلّمة",numeric(session["delivered_kwh"]) == nil ? "غير متاحة":decimal(session["delivered_kwh"],digits:3)+" kWh")
                reading("المبلغ الجاري",numeric(bill["amount_jod"]) == nil ? "بانتظار التسعير":amount(bill["amount_jod"]))
                reading("قدرة الشحن",liveReading139(session,key:"power_kw",digits:1,unit:"kW"))
                reading("التيار",liveReading139(session,key:"current_a",digits:1,unit:"A"))
                reading("الجهد",liveReading139(session,key:"voltage_v",digits:1,unit:"V"))
                reading("مدة الجلسة",sessionMinutes(session)+" دقيقة")
            }
            Text("آخر قراءة: "+localDate(validValue((telemetry["energy_wh"] as? [String:Any])?["sampled_at"],bill["through"]))).font(.caption2).foregroundStyle(.secondary)
            if session["energy_stale"] as? Bool == true {Text("قراءة الطاقة قديمة؛ المعروض آخر قيمة مستلمة").font(.caption).foregroundStyle(.orange)}
            Text("المبلغ الجاري غير نهائي · البيانات تتحدث أثناء فتح التطبيق").font(.caption2).foregroundStyle(.secondary)
        }
    }
    private func reading(_ title:String,_ value:String)->some View {
        VStack(spacing:5){Text(title).font(.caption).foregroundStyle(.secondary);Text(value).font(.system(size:17,weight:.semibold,design:.rounded)).monospacedDigit().multilineTextAlignment(.center).fixedSize(horizontal:false,vertical:true)}.frame(maxWidth:.infinity,minHeight:64).padding(8).background(StationStyle.ink.opacity(0.035),in:RoundedRectangle(cornerRadius:12))
    }
}
@MainActor private struct LiveStopControl139:View {
    @ObservedObject var model:StationAppModel
    let session:[String:Any]
    @ObservedObject private var store=LiveStopStore139.shared
    @State private var confirm=false
    private var id:Int {Int(numeric(session["id"]) ?? 0)}
    private var pending:Bool {store.pending.contains(store.key(model,id))}
    var body:some View {
        if ["customer","customer_vip","owner","manager","attendant"].contains(model.role){
            Button(pending ? "طلب الإيقاف مسجل · بانتظار الشاحن":"إيقاف الشحن",role:.destructive){confirm=true}.buttonStyle(StationSecondary120()).tint(.red).frame(maxWidth:.infinity).disabled(model.busy || pending || id<=0 || model.designPreview)
                .confirmationDialog("إيقاف جلسة #\(id) · الفرد \(textValue(session["connector_id"]))؟",isPresented:$confirm,titleVisibility:.visible){
                    Button("إرسال طلب الإيقاف",role:.destructive){Task{await store.send(model,id)}}
                    Button("إلغاء",role:.cancel){}
                }message:{Text("انتظر تأكيد الشاحن وانتهاء الجلسة. قبول الطلب لا يعني أن الشحن توقف.")}
        }
    }
}
@MainActor private struct LiveChargingCard139:View {
    @ObservedObject var model:StationAppModel
    let session:[String:Any]
    var body:some View {
        let row=model.enrichedSession(session)
        NativeCard{
            VStack(alignment:.leading,spacing:12){
                HStack{Text(textValue(row["charger_name"] ?? row["charger_id"])).font(.headline);Spacer();StatusPill(label:"قيد الشحن",color:StationStyle.green)}
                Text("جلسة #\(textValue(row["id"])) · الفرد \(textValue(row["connector_id"]))").font(.caption).foregroundStyle(.secondary)
                if let plate=row["vehicle_plate"] as? String,!plate.isEmpty{Label(plate,systemImage:"car.side").font(.caption)}
                LiveReadings139(session:row)
                SessionTemperatures(session:row)
                LiveStopControl139(model:model,session:row)
                NavigationLink("تفاصيل الشحن"){SessionDetailScreen(model:model,initial:row)}.font(.subheadline)
            }
        }
    }
}
@MainActor private struct ActiveCharging139:View {
    @ObservedObject var model:StationAppModel
    @State private var query=""
    private var rows:[[String:Any]]{list(model.staff["active"]).filter{query.isEmpty || [model.chargerName(textValue($0["charger_id"])),textValue($0["id"]),textValue($0["vehicle_plate"]),textValue($0["responsible_operator_name"])].joined(separator:" ").localizedCaseInsensitiveContains(query)}}
    var body:some View {
        ScreenBase("متابعة السيارات"){
            TextField("ابحث بالشاحن أو الجلسة أو السيارة أو الموظف",text:$query).textFieldStyle(.roundedBorder)
            Text("\(rows.count) جلسات ضمن صلاحيات حسابك").font(.caption).foregroundStyle(.secondary)
            ForEach(Array(rows.enumerated()),id:\.offset){_,row in LiveChargingCard139(model:model,session:row)}
            if rows.isEmpty{Text("لا توجد جلسات نشطة مطابقة")}
        }.refreshable{await model.refresh()}
    }
}

// Parity135: use the installed website's credit129 and accountant130 APIs.
// Money and ownership decisions remain exclusively on the authenticated server.
private func parityQuery135(_ path:String,_ values:[URLQueryItem])->String {
    var url=URLComponents();url.path=path;url.queryItems=values
    url.percentEncodedQuery=url.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
    return url.string ?? path
}
private func creditPayload135(enabled:Bool,limit:String,version:Int,reason:String)throws->[String:Any] {
    let value=nativeDigits(limit.trimmingCharacters(in:.whitespacesAndNewlines))
    let note=reason.trimmingCharacters(in:.whitespacesAndNewlines)
    guard value.range(of:"^[0-9]{1,12}(\\.[0-9]{1,3})?$",options:.regularExpression) != nil,
          let decimal=Decimal(string:value,locale:Locale(identifier:"en_US_POSIX")),
          decimal>=0,decimal<=Decimal(string:"999999999999.999")!,(!enabled || decimal>0) else {
        throw StationAPIError.message("أدخل حدًا موجبًا عند التفعيل، وحتى ثلاث منازل عشرية")
    }
    guard version>=0,note.count>=5,note.count<=300 else {throw StationAPIError.message("اكتب سبب التعديل من 5 إلى 300 حرف")}
    return ["enabled":enabled,"limit_jod":value,"expected_version":version,"reason":note]
}
private func shiftQuery135(operatorID:String,filterDates:Bool,start:Date,end:Date,cursor:[String:Any]?)throws->String {
    var items:[URLQueryItem]=[]
    if !operatorID.isEmpty {
        guard let id=Int(operatorID),id>0 else {throw StationAPIError.message("اختر الموظف من القائمة")}
        items.append(URLQueryItem(name:"operator_id",value:String(id)))
    }
    if filterDates {
        guard start<end else {throw StationAPIError.message("نهاية الفترة يجب أن تأتي بعد بدايتها")}
        let format=ISO8601DateFormatter()
        items += [URLQueryItem(name:"start",value:format.string(from:start)),URLQueryItem(name:"end",value:format.string(from:end))]
    }
    if let cursor {
        guard let before=cursor["before"] as? String,stationDate(before) != nil,
              let id=cursor["before_id"] as? String,UUID(uuidString:id) != nil else {throw StationAPIError.message("مؤشر الصفحة غير صالح؛ أعد عرض الفترة")}
        items += [URLQueryItem(name:"before",value:before),URLQueryItem(name:"before_id",value:id)]
    }
    return parityQuery135("/staff/accountant/shift-history130",items)
}
@MainActor private struct CreditSummary135:View {
    let row:[String:Any]
    var body:some View {
        VStack(alignment:.leading,spacing:8){
            ValueLine(title:"الرصيد الفعلي",value:amount(row["balance_jod"]))
            ValueLine(title:"الشحن بالسالب",value:row["credit_enabled129"] as? Bool == true ? "مسموح":"غير مفعّل")
            ValueLine(title:"حد السالب المسموح",value:amount(row["credit_allowance_jod129"]))
            ValueLine(title:"المديونية الحالية",value:amount(row["debt_jod129"]))
            ValueLine(title:"المتاح للشحن شامل الحد",value:amount(row["charging_available_jod129"]))
            Text("حد السالب ليس شحن رصيد ولا إيرادًا. أي إضافة رصيد تسدد المديونية أولًا حسب حساب السيرفر.").font(.caption).foregroundStyle(.secondary)
        }
    }
}
@MainActor private struct CustomerCredit135:View {
    @ObservedObject var model:StationAppModel
    @State private var rows:[[String:Any]]=[]
    @State private var busy=false
    @State private var issue:String?
    var body:some View {
        ScreenBase("حد الشحن بالسالب"){
            if busy {ProgressView("جارٍ تحميل حسابك…")}
            if let issue {Text(issue).foregroundStyle(.red);Button("إعادة المحاولة"){Task{await load()}}}
            ForEach(Array(rows.enumerated()),id:\.offset){_,row in NativeCard{CreditSummary135(row:row)}}
            if !busy && issue==nil && rows.isEmpty {Text("لا توجد محفظة مسبقة الدفع مرتبطة بحسابك")}
        }.task{await load()}.refreshable{await load()}
    }
    private func load()async {
        guard model.isCustomer,!busy else{return};busy=true;issue=nil;defer{busy=false}
        do {
            guard let data=try await model.api("/customer/charging-credit129") as? [String:Any],let items=data["items"] as? [[String:Any]] else {throw StationAPIError.message("تعذّر قراءة بيانات الحد من السيرفر")}
            rows=items
        }catch{issue=stationReadFailure(error)}
    }
}
@MainActor private struct CreditDirectory135:View {
    @ObservedObject var model:StationAppModel
    @State private var rows:[[String:Any]]=[]
    @State private var query=""
    @State private var offset=0
    @State private var more=false
    @State private var canEdit=false
    @State private var busy=false
    @State private var issue:String?
    var body:some View {
        ScreenBase("الشحن بالسالب"){
            Text("صلاحية مستقلة لكل زبون وبنفس الحد المطبق على الموقع وQR والبطاقات.").font(.caption).foregroundStyle(.secondary)
            TextField("اسم الزبون أو الهاتف أو رقم المحفظة",text:$query).textFieldStyle(.roundedBorder).disabled(busy)
            Button("بحث"){offset=0;Task{await load()}}.buttonStyle(StationPrimary120()).disabled(busy)
            if busy {ProgressView()}
            if let issue {Text(issue).foregroundStyle(.red);Button("إعادة المحاولة"){Task{await load()}}}
            ForEach(Array(rows.enumerated()),id:\.offset){_,row in
                NativeCard{
                    VStack(alignment:.leading,spacing:10){
                        Text(textValue(row["customer_name"])).font(.headline)
                        Text("محفظة #"+textValue(row["id"])).font(.caption).foregroundStyle(.secondary)
                        CreditSummary135(row:row)
                        if canEdit && model.isOwner {
                            NavigationLink("تعديل حد هذا الحساب"){CreditEditor135(model:model,row:row)}
                        }
                    }
                }
            }
            if !busy && issue==nil && rows.isEmpty {Text("لا توجد حسابات مطابقة")}
            HStack{
                Button("السابق"){offset=max(0,offset-50);Task{await load()}}.disabled(busy || offset==0)
                Spacer();Text("الصفحة \(offset/50+1)").font(.caption);Spacer()
                Button("التالي"){offset+=50;Task{await load()}}.disabled(busy || !more)
            }
        }.task{await load()}.refreshable{await load()}
    }
    private func load()async {
        guard ["owner","manager"].contains(model.role),!busy else{return};busy=true;issue=nil;defer{busy=false}
        rows=[];more=false;canEdit=false
        do {
            let path=parityQuery135("/staff/customer-credit129",[URLQueryItem(name:"q",value:query),URLQueryItem(name:"offset",value:String(offset))])
            guard let data=try await model.api(path) as? [String:Any],let items=data["items"] as? [[String:Any]] else {throw StationAPIError.message("تعذّر قراءة الحسابات")}
            rows=items;more=data["has_more"] as? Bool == true;canEdit=data["can_edit"] as? Bool == true
        }catch{issue=stationReadFailure(error)}
    }
}
@MainActor private struct CreditEditor135:View {
    @ObservedObject var model:StationAppModel
    let row:[String:Any]
    @State private var enabled=false
    @State private var limit="0"
    @State private var reason=""
    @State private var version:Int?
    @State private var busy=false
    @State private var issue:String?
    @State private var confirm=false
    @State private var result:[String:Any]?
    var body:some View {
        ScreenBase("تعديل الشحن بالسالب"){
            NativeCard{
                VStack(alignment:.leading,spacing:12){
                    Text(textValue(row["customer_name"])).font(.headline)
                    Toggle("السماح بالشحن بالسالب",isOn:$enabled)
                    TextField("الحد بالدينار",text:$limit).keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
                    TextField("سبب التعديل · إلزامي",text:$reason).textFieldStyle(.roundedBorder)
                    Text("لا يمكن خفض الحد أثناء شحن نشط أو طلب QR معلّق، ولا يُمسح الدين عند تعطيل الصلاحية.").font(.caption).foregroundStyle(.secondary)
                }.disabled(busy || result != nil)
            }
            if let issue {Text(issue).foregroundStyle(.red)}
            if let result {NativeCard{Text("حُفظ حد الحساب بنجاح").foregroundStyle(StationStyle.green);CreditSummary135(row:result)}}
            Button(busy ? "جارٍ الحفظ…":"مراجعة وحفظ التعديل"){validate()}.buttonStyle(StationPrimary120()).disabled(!model.isOwner || version==nil || busy || result != nil)
        }.onAppear{
            guard version==nil else{return}
            enabled=row["credit_enabled129"] as? Bool == true
            limit=textValue(row["credit_limit_jod129"],fallback:"0")
            version=(row["credit_version129"] as? NSNumber)?.intValue
        }.confirmationDialog("تأكيد تعديل حد الحساب",isPresented:$confirm,titleVisibility:.visible){
            Button("تأكيد الحفظ"){Task{await save()}}
            Button("إلغاء",role:.cancel){}
        }message:{Text("\(textValue(row["customer_name"])) · \(enabled ? "مسموح":"غير مفعّل") · الحد \(limit) د.أ")}
    }
    private func validate(){
        do{_ = try creditPayload135(enabled:enabled,limit:limit,version:version ?? -1,reason:reason);issue=nil;confirm=true}catch{issue=stationReadFailure(error)}
    }
    private func save()async {
        guard model.isOwner,let version,!busy,let wallet=(row["id"] as? NSNumber)?.intValue else{return}
        busy=true;issue=nil;defer{busy=false}
        do{
            let body=try creditPayload135(enabled:enabled,limit:limit,version:version,reason:reason)
            guard let saved=try await model.api("/staff/customer-credit129/\(wallet)",method:"PUT",body:body) as? [String:Any] else{throw StationAPIError.message("تعذّر تأكيد نتيجة الحفظ؛ ارجع للقائمة وحدّثها قبل أي محاولة جديدة")}
            result=saved
        }catch{issue=stationReadFailure(error)}
    }
}
@MainActor private struct AccountantOverview135:View {
    @ObservedObject var model:StationAppModel
    @State private var rows:[[String:Any]]=[]
    @State private var query=""
    @State private var busy=false
    @State private var issue:String?
    var body:some View {
        ScreenBase("المحاسبة والتحصيل"){
            Text("آخر تسليم مسجل والمطلوب الآن لكل موظف. تفاصيل الشفتات السابقة محفوظة مستقلًا عن الرصيد الحالي.").font(.caption).foregroundStyle(.secondary)
            if model.role=="accountant" {NavigationLink{PayrollHome147(model:model)}label:{SportQuickLink(title:"الرواتب",detail:"كشف الشهر وطلبات الحركات للمالك",icon:"person.text.rectangle")}.buttonStyle(.plain)}
            NavigationLink{AccountantHistory135(model:model)}label:{SportQuickLink(title:"تسكيرات الشفتات",detail:"كل الموظفين أو موظف محدد وفترة محددة",icon:"clock.arrow.circlepath")}.buttonStyle(.plain)
            NavigationLink{NativeServicesHome(model:model)}label:{SportQuickLink(title:"إجراءات الحسابات",detail:"التقارير والتسليمات حسب صلاحيتك",icon:"doc.text")}.buttonStyle(.plain)
            TextField("بحث باسم الموظف",text:$query).textFieldStyle(.roundedBorder)
            if busy {ProgressView()}
            if let issue {Text(issue).foregroundStyle(.red);Button("إعادة المحاولة"){Task{await load()}}}
            ForEach(Array(rows.filter{query.isEmpty || textValue($0["name"]).localizedCaseInsensitiveContains(query)}.enumerated()),id:\.offset){_,row in employee(row)}
            if !busy && issue==nil && rows.isEmpty {Text("لا يوجد موظفون مسجلون")}
        }.task{await load()}.refreshable{await load()}
    }
    private func employee(_ row:[String:Any])->some View {
        NativeCard{
            VStack(alignment:.leading,spacing:10){
                Text(textValue(row["name"])).font(.headline)
                if let last=row["last_handover"] as? [String:Any] {
                    ValueLine(title:"آخر تسليم سابق",value:amount(last["amount_jod"]))
                    Text(localDate(last["effective_at"])).font(.caption).foregroundStyle(.secondary)
                }else{Text("لا يوجد تسليم سابق مسجل").font(.caption).foregroundStyle(.secondary)}
                ValueLine(title:"المطلوب حاليًا تسليمه",value:amount(row["due_jod"]))
                NavigationLink("تسكيرات هذا الموظف"){AccountantHistory135(model:model,initialOperator:textValue(row["id"],fallback:""))}
            }
        }
    }
    private func load()async {
        guard ["owner","manager","accountant"].contains(model.role),!busy else{return};busy=true;issue=nil;defer{busy=false}
        do{
            guard let data=try await model.api("/staff/accountant/overview130") as? [String:Any],let items=data["items"] as? [[String:Any]] else {throw StationAPIError.message("تعذّر قراءة كشف الموظفين")}
            rows=items
        }catch{issue=stationReadFailure(error)}
    }
}
@MainActor private struct AccountantHistory135:View {
    @ObservedObject var model:StationAppModel
    var initialOperator=""
    @State private var operatorID=""
    @State private var operators:[[String:Any]]=[]
    @State private var filterDates=false
    @State private var start=Date().addingTimeInterval(-30*86400)
    @State private var end=Date()
    @State private var response:[String:Any]=[:]
    @State private var page=0
    @State private var cursors:[[String:Any]]=[]
    @State private var activeOperator=""
    @State private var activeFilter=false
    @State private var activeStart=Date()
    @State private var activeEnd=Date()
    @State private var busy=false
    @State private var initialized=false
    @State private var issue:String?
    var body:some View {
        ScreenBase("تسكيرات الشفتات السابقة"){
            NativeCard{
                VStack(alignment:.leading,spacing:12){
                    Picker("الموظف",selection:$operatorID){
                        Text("كل الموظفين").tag("")
                        ForEach(Array(operators.enumerated()),id:\.offset){_,row in Text(textValue(row["name"])+" · #"+textValue(row["id"])).tag(textValue(row["id"],fallback:""))}
                    }
                    Toggle("تحديد فترة التسكير",isOn:$filterDates)
                    if filterDates {
                        DatePicker("من",selection:$start)
                        DatePicker("إلى · غير مشمولة",selection:$end)
                        Text("الأوقات حسب عمّان، والفلترة بتاريخ إغلاق الشفت.").font(.caption).foregroundStyle(.secondary)
                    }
                    Button("عرض التسكيرات"){Task{await search()}}.buttonStyle(StationPrimary120())
                }.disabled(busy)
            }
            if busy {ProgressView()}
            if let issue {Text(issue).foregroundStyle(.red);Button("إعادة المحاولة"){Task{await load()}}}
            Text("عدد التسكيرات المطابقة: "+textValue(response["total"])).font(.caption)
            ForEach(Array(list(response["items"]).enumerated()),id:\.offset){_,row in closure(row)}
            if !busy && issue==nil && list(response["items"]).isEmpty {Text("لا توجد تسكيرات مطابقة للفترة والموظف")}
            HStack{
                Button("الأحدث"){page=max(0,page-1);Task{await load()}}.disabled(busy || page==0)
                Spacer();Text("الصفحة \(page+1)").font(.caption);Spacer()
                Button("الأقدم"){
                    guard let next=response["next"] as? [String:Any] else{return}
                    cursors=Array(cursors.prefix(page));cursors.append(next);page+=1;Task{await load()}
                }.disabled(busy || !(response["next"] is [String:Any]))
            }
        }.environment(\.timeZone,TimeZone(identifier:"Asia/Amman")!)
        .task{if !initialized {initialized=true;operatorID=initialOperator;activeOperator=initialOperator};await load()}
        .refreshable{await load()}
    }
    private func closure(_ row:[String:Any])->some View {
        NativeCard{
            VStack(alignment:.leading,spacing:8){
                Text(textValue(row["name"])).font(.headline)
                Text("بداية الشفت: "+localDate(row["started_at"])).font(.caption)
                Text("وقت التسكير: "+localDate(row["ended_at"])).font(.caption)
                ValueLine(title:"المطلوب وقت التسكير",value:amount((row["snapshot"] as? [String:Any])?["due_jod"]))
                Text(textValue(row["reference"])).font(.caption).foregroundStyle(.secondary)
                NavigationLink("تفاصيل التسكيرة"){AccountantClosure135(model:model,recordID:textValue(row["request_id"]))}
            }
        }
    }
    private func search()async {
        do{_ = try shiftQuery135(operatorID:operatorID,filterDates:filterDates,start:start,end:end,cursor:nil)}catch{issue=stationReadFailure(error);return}
        activeOperator=operatorID;activeFilter=filterDates;activeStart=start;activeEnd=end;page=0;cursors=[];await load()
    }
    private func load()async {
        guard ["owner","manager","accountant"].contains(model.role),!busy else{return};busy=true;issue=nil;defer{busy=false}
        response=[:]
        do{
            let path=try shiftQuery135(operatorID:activeOperator,filterDates:activeFilter,start:activeStart,end:activeEnd,cursor:page>0 ? cursors[page-1]:nil)
            guard let data=try await model.api(path) as? [String:Any],data["items"] is [[String:Any]],let people=data["operators"] as? [[String:Any]] else {throw StationAPIError.message("تعذّر قراءة تسكيرات الشفتات")}
            operators=people;response=data
        }catch{issue=stationReadFailure(error)}
    }
}
@MainActor private struct AccountantClosure135:View {
    @ObservedObject var model:StationAppModel
    let recordID:String
    @State private var row:[String:Any]=[:]
    @State private var issue:String?
    @State private var busy=false
    var body:some View {
        ScreenBase("تفاصيل تسكيرة الشفت"){
            if busy {ProgressView()}
            if let issue {Text(issue).foregroundStyle(.red);Button("إعادة المحاولة"){Task{await load()}}}
            if !row.isEmpty {
                NativeCard{
                    VStack(alignment:.leading,spacing:10){
                        Text(textValue(row["name"])).font(.headline)
                        ValueLine(title:"المطلوب وقت التسكير",value:amount((row["snapshot"] as? [String:Any])?["due_jod"]))
                        Text("بداية الشفت: "+localDate(row["started_at"]))
                        Text("وقت التسكير: "+localDate(row["ended_at"]))
                        Text("المرجع: "+textValue(row["reference"]))
                        Text("أغلقه: "+textValue(row["actor"]))
                        Text("هذه لقطة محفوظة وقت الإغلاق، وقد تختلف عن المطلوب الحالي للموظف.").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }.task{await load()}
    }
    private func load()async {
        guard ["owner","manager","accountant"].contains(model.role),UUID(uuidString:recordID) != nil,!busy else{return};busy=true;issue=nil;defer{busy=false}
        do{row=try await model.api("/staff/accountant/shift-history130/"+recordID) as? [String:Any] ?? [:]}catch{issue=stationReadFailure(error)}
    }
}


// MARK: - الشيكات الصادرة (للمالك فقط) · مطابقة لصفحة الموقع
private let cheque147Statuses:[(String,String)]=[("waiting","انتظار"),("paid","مصروف"),("void","تالف"),("cancelled","ملغي")]
private let cheque147Banks:[String]=["البنك الإسلامي الأردني","بنك الأردن"]
private func cheque147StatusName(_ key:Any?)->String{cheque147Statuses.first{$0.0==textValue(key)}?.1 ?? textValue(key)}
private func cheque147Days(_ due:String,_ today:String)->Int?{
    let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.timeZone=TimeZone(identifier:"UTC");f.dateFormat="yyyy-MM-dd"
    guard let a=f.date(from:due),let b=f.date(from:today) else{return nil}
    return Int((a.timeIntervalSince(b)/86400).rounded())
}
private struct Cheque147Target:Identifiable{let id=UUID();let row:[String:Any]?}
@MainActor private struct Cheques147:View{
    @ObservedObject var model:StationAppModel
    @State private var data:[String:Any]=[:]
    @State private var filter="all"
    @State private var bank=""
    @State private var query=""
    @State private var selecting=false
    @State private var selected:Set<Int>=[]
    @State private var pending:String?
    @State private var busy=false
    @State private var loaded=false
    @State private var issue:String?
    @State private var target:Cheque147Target?
    @State private var share:NativeShareFile?
    private let filters:[(String,String)]=[("all","الكل"),("waiting","انتظار"),("overdue","فات تاريخه"),("soon","خلال 7 أيام"),("paid","مصروف"),("void","تالف"),("cancelled","ملغي"),("incomplete","ناقص بيانات")]
    private var items:[[String:Any]]{list(data["items"])}
    private var today:String{textValue(data["today"],fallback:"")}
    private var summary:[String:Any]{data["summary"] as? [String:Any] ?? [:]}
    private func block(_ key:String)->[String:Any]{summary[key] as? [String:Any] ?? [:]}
    private func days(_ row:[String:Any])->Int?{
        let due=textValue(row["due_date"],fallback:"");return due.isEmpty ? nil:cheque147Days(due,today)
    }
    private func incomplete(_ row:[String:Any])->Bool{
        row["amount_jod"] is NSNull || row["amount_jod"]==nil || textValue(row["due_date"],fallback:"").isEmpty || textValue(row["payee"],fallback:"").isEmpty
    }
    private func matches(_ row:[String:Any],_ key:String)->Bool{
        if !bank.isEmpty && textValue(row["bank"]) != bank {return false}
        let status=textValue(row["status"]);let d=days(row)
        switch key{
        case "all":return true
        case "waiting":return status=="waiting"
        case "overdue":return status=="waiting" && (d ?? 0) < 0 && d != nil
        case "soon":return status=="waiting" && d != nil && (d ?? -1) >= 0 && (d ?? 99) <= 7
        case "incomplete":return status=="waiting" && incomplete(row)
        default:return status==key
        }
    }
    private func searchHit(_ row:[String:Any])->Bool{
        let q=query.trimmingCharacters(in:.whitespacesAndNewlines);if q.isEmpty{return true}
        let text=[row["bank"],row["cheque_no"],row["payee"],row["note"],row["amount_jod"],row["due_date"]].map{textValue($0,fallback:"")}.joined(separator:" ")
        return text.localizedCaseInsensitiveContains(q)
    }
    private var rows:[[String:Any]]{items.filter{matches($0,filter) && searchHit($0)}}
    private var rowsTotal:Double{rows.reduce(0){$0+(numeric($1["amount_jod"]) ?? 0)}}
    var body:some View{
        ScreenBase("الشيكات الصادرة"){
            Text("شيكات المحطة حسب البنك: المستحق والمصروف والتالف · للمالك فقط").font(.caption).foregroundStyle(.secondary)
            if let issue{NativeCard{Text(issue).foregroundStyle(.red);Button("إعادة المحاولة"){Task{await load()}}.buttonStyle(StationSecondary120())}}
            if !loaded && issue==nil{ProgressView("جارٍ تحميل الشيكات…")}
            if loaded{content}
        }
        .task{await load()}
        .refreshable{await load()}
        .sheet(item:$target){t in Cheque147Form(model:model,row:t.row){Task{await load()}}}
        .sheet(item:$share){file in NativeActivitySheet(items:[file.url])}
        .confirmationDialog("تغيير حالة الشيكات المحددة",isPresented:Binding(get:{pending != nil},set:{if !$0{pending=nil}}),titleVisibility:.visible){
            if let pending{Button("تعليم \(selected.count) شيك كـ «\(cheque147StatusName(pending))»"){let s=pending;Task{await bulk(s)}}}
            Button("إلغاء",role:.cancel){}
        }
    }
    @ViewBuilder private var content:some View{
        let waiting=block("waiting"),soon=block("soon"),overdue=block("overdue")
        HStack(spacing:10){
            MetricTile(title:"شيكات بالانتظار",value:decimal(waiting["total_jod"],digits:3),detail:"د.أ · \(textValue(waiting["count"],fallback:"0")) شيك",icon:"clock.fill")
            MetricTile(title:"خلال 7 أيام",value:decimal(soon["total_jod"],digits:3),detail:"د.أ · \(textValue(soon["count"],fallback:"0")) شيك",icon:"calendar")
        }
        HStack(spacing:10){
            MetricTile(title:"فات تاريخه",value:decimal(overdue["total_jod"],digits:3),detail:"د.أ · \(textValue(overdue["count"],fallback:"0")) شيك",icon:"exclamationmark.triangle.fill",tint:.red)
            MetricTile(title:"ناقصة بيانات",value:textValue(summary["incomplete"],fallback:"0"),detail:"بدون مبلغ أو تاريخ أو مستفيد",icon:"questionmark.circle.fill")
        }
        if (numeric(overdue["count"]) ?? 0) > 0{
            NativeCard{Text("عندك \(textValue(overdue["count"])) شيك فات تاريخه وما تعلّم «مصروف». افتح فلتر «فات تاريخه» وعلّمهم دفعة وحدة.").font(.footnote)}
        }
        HStack(spacing:10){
            Button("+ شيك جديد"){target=Cheque147Target(row:nil)}.buttonStyle(StationPrimary120())
            Button("تنزيل CSV"){Task{await export()}}.buttonStyle(StationSecondary120()).disabled(busy)
        }
        Picker("البنك",selection:$bank){Text("كل البنوك").tag("");ForEach(cheque147Banks,id:\.self){Text($0).tag($0)}}.pickerStyle(.menu)
        TextField("بحث: بنك، رقم، مستفيد، ملاحظة",text:$query).textFieldStyle(.roundedBorder)
        ScrollView(.horizontal,showsIndicators:false){
            HStack(spacing:8){
                ForEach(filters,id:\.0){f in
                    let count=items.filter{matches($0,f.0) && searchHit($0)}.count
                    Button("\(f.1) (\(count))"){filter=f.0;selected=[]}.buttonStyle(StationSecondary120()).opacity(filter==f.0 ? 1:0.6)
                }
            }
        }
        SectionHeading(title:"\(rows.count) شيك",detail:rows.isEmpty ? "":"المجموع \(decimal(rowsTotal,digits:3)) د.أ")
        if !rows.isEmpty{
            Toggle("تحديد عدة شيكات لتغيير حالتها دفعة وحدة",isOn:$selecting).font(.footnote).onChange(of:selecting){_ in selected=[]}
            if selecting{
                NativeCard{
                    HStack{
                        Button(selected.count==rows.count ? "إلغاء التحديد":"تحديد كل الظاهر"){selected=selected.count==rows.count ? []:Set(rows.compactMap{Int(textValue($0["id"],fallback:""))})}.font(.caption.bold())
                        Spacer();Text(selected.isEmpty ? "علّم الشيكات اللي بدك":"\(selected.count) محدد").font(.caption).foregroundStyle(.secondary)
                    }
                    ScrollView(.horizontal,showsIndicators:false){
                        HStack(spacing:8){
                            ForEach(cheque147Statuses,id:\.0){s in Button(s.0=="waiting" ? "رجّع انتظار":s.1){pending=s.0}.buttonStyle(StationSecondary120()).disabled(selected.isEmpty||busy)}
                        }
                    }
                }
            }
        }
        if rows.isEmpty{NativeCard{Text("ما في شيكات بهالفلتر.").foregroundStyle(.secondary)}}
        ForEach(Array(rows.enumerated()),id:\.offset){_,row in rowCard(row)}
        summaries
    }
    @ViewBuilder private func rowCard(_ row:[String:Any])->some View{
        let id=Int(textValue(row["id"],fallback:"")) ?? 0
        let d=days(row);let status=textValue(row["status"])
        NativeCard{
            HStack(alignment:.top){
                if selecting{Button{if selected.contains(id){selected.remove(id)}else{selected.insert(id)}}label:{Image(systemName:selected.contains(id) ? "checkmark.circle.fill":"circle").font(.title3)}.buttonStyle(.plain)}
                VStack(alignment:.leading,spacing:3){
                    Text("\(textValue(row["bank"])) · شيك \(textValue(row["cheque_no"]))").font(.system(size:14,weight:.bold))
                    Text(row["amount_jod"] is NSNull || row["amount_jod"]==nil ? "بدون مبلغ":amount(row["amount_jod"])).font(.system(size:15,weight:.semibold)).monospacedDigit()
                }
                Spacer()
                StatusPill(label:cheque147StatusName(status),color:status=="paid" ? StationStyle.green:status=="waiting" ? .orange:.gray)
            }
            ValueLine(title:"الاستحقاق",value:dueText(row,d))
            ValueLine(title:"المستفيد",value:textValue(row["payee"]))
            if !textValue(row["note"],fallback:"").isEmpty{Text(textValue(row["note"])).font(.caption).foregroundStyle(.secondary)}
            HStack(spacing:10){
                Menu{
                    ForEach(cheque147Statuses,id:\.0){s in Button(s.1){Task{await setStatus(id,s.0)}}}
                }label:{Label("تغيير الحالة",systemImage:"arrow.triangle.2.circlepath")}.disabled(busy)
                Button("تعديل"){target=Cheque147Target(row:row)}
            }.font(.caption.bold())
        }
    }
    private func dueText(_ row:[String:Any],_ d:Int?)->String{
        let due=textValue(row["due_date"],fallback:"");if due.isEmpty{return "—"}
        guard textValue(row["status"])=="waiting",let d else{return due}
        if d<0{return "\(due) · فات \(-d) يوم"}
        if d==0{return "\(due) · اليوم"}
        return "\(due) · بعد \(d) يوم"
    }
    @ViewBuilder private var summaries:some View{
        let months=list(summary["months"]),payees=list(summary["payees"])
        DisclosureGroup("ملخص الشيكات المنتظرة حسب شهر الاستحقاق (\(months.count) شهر)"){
            ForEach(Array(months.enumerated()),id:\.offset){_,m in ValueLine(title:"\(textValue(m["month"])) · \(textValue(m["count"])) شيك",value:amount(m["total_jod"]))}
            if (numeric(summary["undated_waiting"]) ?? 0) > 0{Text("في \(textValue(summary["undated_waiting"])) شيك منتظر بدون تاريخ، ما انحسب بأي شهر.").font(.caption).foregroundStyle(.secondary)}
        }.padding(14).background(StationStyle.ink.opacity(0.035),in:RoundedRectangle(cornerRadius:16))
        DisclosureGroup("حسب المستفيد (الشيكات المنتظرة)"){
            ForEach(Array(payees.enumerated()),id:\.offset){_,p in ValueLine(title:"\(textValue(p["payee"])) · \(textValue(p["count"])) شيك",value:amount(p["total_jod"]))}
        }.padding(14).background(StationStyle.ink.opacity(0.035),in:RoundedRectangle(cornerRadius:16))
    }
    private func load()async{
        do{
            data=try await model.api("/staff/cheques147") as? [String:Any] ?? [:]
            loaded=true;issue=nil
        }catch{
            if let message=stationReadFailure(error){issue=(error as? StationAPIError)?.errorDescription ?? message}
        }
    }
    private func setStatus(_ id:Int,_ status:String)async{
        guard !busy else{return};busy=true;defer{busy=false}
        do{_=try await model.api("/staff/cheques147/\(id)/status",method:"POST",body:["status":status]);await load()}
        catch{issue=(error as? StationAPIError)?.errorDescription ?? stationReadFailure(error) ?? "تعذّر تغيير الحالة"}
    }
    private func bulk(_ status:String)async{
        guard !busy,!selected.isEmpty else{return};busy=true;defer{busy=false}
        do{
            _=try await model.api("/staff/cheques147/status-bulk",method:"POST",body:["ids":selected.sorted(),"status":status])
            selected=[];selecting=false;await load()
        }catch{issue=(error as? StationAPIError)?.errorDescription ?? stationReadFailure(error) ?? "تعذّر تغيير الحالات"}
    }
    private func export()async{
        guard !busy else{return};busy=true;defer{busy=false}
        do{share=NativeShareFile(url:try await model.downloadNativeFile("/staff/cheques147/export",title:"الشيكات"))}
        catch{issue=(error as? StationAPIError)?.errorDescription ?? stationReadFailure(error) ?? "تعذّر تنزيل الملف"}
    }
}
@MainActor private struct Cheque147Form:View{
    @ObservedObject var model:StationAppModel
    let row:[String:Any]?
    let onDone:()->Void
    @Environment(\.dismiss) private var dismiss
    @State private var bank=cheque147Banks[1]
    @State private var chequeNo=""
    @State private var amountText=""
    @State private var hasDate=false
    @State private var date=Date()
    @State private var payee=""
    @State private var note=""
    @State private var reason=""
    @State private var saving=false
    @State private var issue:String?
    private var editing:Bool{row != nil}
    private static let formatter:DateFormatter={let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.dateFormat="yyyy-MM-dd";return f}()
    var body:some View{
        NavigationStack{
            Form{
                if editing{Section{Text("\(textValue(row?["bank"])) · شيك \(textValue(row?["cheque_no"]))").font(.headline)}}
                else{
                    Section("الشيك"){
                        Picker("البنك",selection:$bank){ForEach(cheque147Banks,id:\.self){Text($0).tag($0)}}
                        TextField("رقم الشيك",text:$chequeNo).keyboardType(.numberPad)
                    }
                }
                Section("البيانات"){
                    TextField("المبلغ (د.أ)",text:$amountText).keyboardType(.decimalPad)
                    Toggle("له تاريخ استحقاق",isOn:$hasDate)
                    if hasDate{DatePicker("تاريخ الاستحقاق",selection:$date,displayedComponents:.date)}
                    TextField("المستفيد",text:$payee)
                    TextField("ملاحظة",text:$note)
                }
                if editing{Section("سبب التعديل"){TextField("اكتب السبب (3 أحرف على الأقل)",text:$reason);Text("بينسجل التعديل مع السبب وقيمة قبل وبعد.").font(.caption).foregroundStyle(.secondary)}}
                if let issue{Section{Text(issue).foregroundStyle(.red)}}
            }
            .navigationTitle(editing ? "تعديل الشيك":"شيك جديد")
            .toolbar{
                ToolbarItem(placement:.cancellationAction){Button("إلغاء"){dismiss()}}
                ToolbarItem(placement:.confirmationAction){Button("حفظ"){Task{await save()}}.disabled(saving)}
            }
        }
        .onAppear{
            guard let row else{return}
            amountText=row["amount_jod"] is NSNull || row["amount_jod"]==nil ? "":textValue(row["amount_jod"],fallback:"")
            payee=textValue(row["payee"],fallback:"");note=textValue(row["note"],fallback:"")
            let due=textValue(row["due_date"],fallback:"")
            if !due.isEmpty,let parsed=Self.formatter.date(from:due){hasDate=true;date=parsed}
        }
    }
    private func save()async{
        guard !saving else{return}
        let trimmedAmount=amountText.trimmingCharacters(in:.whitespacesAndNewlines)
        var body:[String:Any]=[
            "amount_jod":trimmedAmount.isEmpty ? NSNull():trimmedAmount,
            "due_date":hasDate ? Self.formatter.string(from:date):NSNull(),
            "payee":payee.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? NSNull():payee.trimmingCharacters(in:.whitespacesAndNewlines),
            "note":note.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ? NSNull():note.trimmingCharacters(in:.whitespacesAndNewlines)
        ]
        saving=true;issue=nil;defer{saving=false}
        do{
            if let row{
                let why=reason.trimmingCharacters(in:.whitespacesAndNewlines)
                guard why.count>=3 else{issue="اكتب سبب التعديل";return}
                body["reason"]=why
                _=try await model.api("/staff/cheques147/\(textValue(row["id"],fallback:"0"))",method:"PUT",body:body)
            }else{
                guard let no=Int(chequeNo.trimmingCharacters(in:.whitespacesAndNewlines)),no>=1 else{issue="رقم الشيك غير صالح";return}
                body["bank"]=bank;body["cheque_no"]=no
                _=try await model.api("/staff/cheques147",method:"POST",body:body)
            }
            onDone();dismiss()
        }catch{issue=(error as? StationAPIError)?.errorDescription ?? stationReadFailure(error) ?? "تعذّر الحفظ"}
    }
}

// MARK: - الرواتب (مالك/محاسب) وراتبي (للموظف) · مطابقة لصفحات الموقع
private let pr147Kinds:[(String,String,String,Bool)]=[
    ("withdraw","سحب","سلفة نقدية أو مشتريات؛ بتنزاد على رصيد الموظف.",true),
    ("deduction","خصم أيام","خصم من الراتب بسبب غياب أو تأخير.",true),
    ("social","ضمان","بند الضمان الاجتماعي.",false),
    ("adjustment","تسوية لصالحه","مبلغ إله بينخصم من رصيده.",false),
    ("bonus","إضافي / مكافأة","بينزاد على اللي بيستحقه من راتبه.",false),
    ("overtime","إضافي","ساعات إضافية.",false)]
private func pr147Kind(_ key:Any?)->String{
    let k=textValue(key,fallback:"")
    if k=="advance"{return "سحب"}
    return pr147Kinds.first{$0.0==k}?.1 ?? textValue(key)
}
private func pr147ThisMonth()->String{
    let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.timeZone=TimeZone(identifier:"Asia/Amman");f.dateFormat="yyyy-MM"
    return f.string(from:Date())
}
private func pr147Shift(_ period:String,_ delta:Int)->String{
    let parts=period.split(separator:"-").compactMap{Int($0)}
    guard parts.count==2 else{return period}
    let index=parts[0]*12+(parts[1]-1)+delta
    return String(format:"%04d-%02d",index/12,index%12+1)
}
private func pr147Message(_ error:Error,_ fallback:String)->String{
    (error as? StationAPIError)?.errorDescription ?? stationReadFailure(error) ?? fallback
}
private func pr147Money(_ value:Any?)->String{
    guard numeric(value) != nil else{return "—"}
    return decimal(value,digits:3)
}
private let pr147StatusNames:[String:String]=["pending":"بانتظار المالك","approved":"تمت الموافقة","rejected":"مرفوض","cancelled":"ملغى"]

private struct Pr147Reason:Identifiable{let id=UUID();let title:String;let hint:String;let confirm:String;let action:(String)async throws->Void}

@MainActor private struct Pr147ReasonSheet:View{
    let item:Pr147Reason
    @Environment(\.dismiss) private var dismiss
    @State private var text=""
    @State private var working=false
    @State private var issue:String?
    var body:some View{
        NavigationStack{
            Form{
                Section(item.hint){TextField("اكتب السبب (3 أحرف على الأقل)",text:$text)}
                if let issue{Section{Text(issue).foregroundStyle(.red)}}
            }
            .navigationTitle(item.title)
            .toolbar{
                ToolbarItem(placement:.cancellationAction){Button("إلغاء"){dismiss()}}
                ToolbarItem(placement:.confirmationAction){Button(item.confirm){Task{await run()}}.disabled(working)}
            }
        }
    }
    private func run()async{
        let value=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard value.count>=3 else{issue="اكتب السبب (3 أحرف على الأقل)";return}
        working=true;issue=nil;defer{working=false}
        do{try await item.action(value);dismiss()}catch{issue=pr147Message(error,"تعذّر التنفيذ")}
    }
}

@MainActor private struct PayrollHome147:View{
    @ObservedObject var model:StationAppModel
    private enum Tab:String,CaseIterable,Identifiable{
        case ledger="الكشف",employees="الموظفين",entries="الحركات",requests="الطلبات",notes="الملاحظات",tools="أدوات"
        var id:String{rawValue}
    }
    @State private var tab:Tab = Tab.ledger
    @State private var period=pr147ThisMonth()
    @State private var issue:String?
    @State private var reason:Pr147Reason?
    @State private var share:NativeShareFile?
    @State private var ledger:[String:Any]=[:]
    @State private var employees:[[String:Any]]=[]
    @State private var entries:[[String:Any]]=[]
    @State private var requests:[String:Any]=[:]
    @State private var requestStatus="pending"
    @State private var notes:[[String:Any]]=[]
    @State private var noteStatus="open"
    @State private var showInactive=false
    @State private var entryTarget:Pr147EntryTarget?
    @State private var employeeTarget:Pr147EmployeeTarget?
    @State private var linkTarget:Pr147EmployeeTarget?
    @State private var reviewTarget:Pr147PeriodTarget?
    @State private var moveTarget:Pr147MoveTarget?
    @State private var busy=false
    @State private var loading=false
    private var isOwner:Bool{model.role=="owner"}
    private var taskKey:String{
        let inactive:String=showInactive ? "1":"0"
        return [tab.rawValue,period,requestStatus,noteStatus,inactive].joined(separator:"|")
    }
    private var activeEmployees:[[String:Any]]{employees.filter{textValue($0["active"],fallback:"1") != "0"}}
    private var tabs:[Tab]{isOwner ? Tab.allCases:[.ledger,.employees,.entries,.requests]}
    var body:some View{
        ScreenBase("الرواتب"){
            Picker("القسم",selection:$tab){ForEach(tabs){Text($0.rawValue).tag($0)}}.pickerStyle(.segmented)
            if tab == Tab.ledger || tab == Tab.entries {monthBar}
            if let issue{NativeCard{Text(issue).foregroundStyle(.red);Button("إعادة المحاولة"){Task{await load()}}.buttonStyle(StationSecondary120())}}
            if loading{ProgressView()}
            switch tab{
            case .ledger:ledgerView
            case .employees:employeesView
            case .entries:entriesView
            case .requests:requestsView
            case .notes:notesView
            case .tools:PayrollTools147(model:model)
            }
        }
        .task(id:taskKey){await load()}
        .refreshable{await load()}
        .sheet(item:$reason){item in Pr147ReasonSheet(item:item)}
        .sheet(item:$entryTarget){t in Pr147EntryForm(model:model,employees:activeEmployees,period:period,owner:isOwner,preset:t.employeeID){Task{await load()}}}
        .sheet(item:$employeeTarget){t in Pr147EmployeeForm(model:model,row:t.row,period:period){Task{await load()}}}
        .sheet(item:$linkTarget){t in Pr147LinkSheet(model:model,employee:t.row ?? [:]){Task{await load()}}}
        .sheet(item:$share){file in NativeActivitySheet(items:[file.url])}
        .sheet(item:$reviewTarget){t in Pr147ReviewSheet(model:model,period:t.period){Task{await load()}}}
        .sheet(item:$moveTarget){t in Pr147MoveSheet(model:model,target:t){Task{await load()}}}
    }
    private var monthBar:some View{
        HStack{
            Button{period=pr147Shift(period,-1)}label:{Image(systemName:"chevron.right")}.buttonStyle(.plain)
            Spacer();Text(period).font(.headline).monospacedDigit();Spacer()
            Button{period=pr147Shift(period,1)}label:{Image(systemName:"chevron.left")}.buttonStyle(.plain)
        }.padding(12).background(StationStyle.ink.opacity(0.04),in:RoundedRectangle(cornerRadius:14))
    }
    // MARK: الكشف
    @ViewBuilder private var ledgerView:some View{
        let rows=list(ledger["rows"]);let totals=ledger["totals"] as? [String:Any] ?? [:]
        let closed=ledger["closed"] as? Bool==true;let canClose=ledger["can_close"] as? Bool==true
        if !ledger.isEmpty{
            NativeCard{
                HStack{StatusPill(label:closed ? "الشهر مقفل":"الشهر مفتوح",color:closed ? StationStyle.green:.orange);Spacer()}
                Text("الأرقام بالدينار الأردني. الحساب كله بيتم من السيرفر والتطبيق بيعرض بس.").font(.caption).foregroundStyle(.secondary)
                if ledger["cap_jod"] != nil && !(ledger["cap_jod"] is NSNull){Text("سقف الرصيد على الموظف: \(pr147Money(ledger["cap_jod"])) د.أ").font(.caption).foregroundStyle(.secondary)}
            }
            HStack(spacing:10){
                MetricTile(title:"إجمالي الرواتب",value:pr147Money(totals["salary_jod"]),detail:"د.أ",icon:"banknote")
                MetricTile(title:"المستحق للموظفين",value:pr147Money(totals["due_jod"]),detail:"د.أ · راتب ما انسحب",icon:"arrow.down.circle")
            }
            HStack(spacing:10){
                MetricTile(title:"المسحوب",value:pr147Money(totals["withdrawals_jod"]),detail:"د.أ",icon:"arrow.up.circle")
                MetricTile(title:"عليهم للشهر الجاي",value:pr147Money(totals["closing_jod"]),detail:"د.أ · رصيد مرحّل",icon:"arrow.right.circle",tint:.red)
            }
            if isOwner{
                HStack(spacing:10){
                    if canClose{Button("مراجعة وإقفال الشهر"){reviewTarget=Pr147PeriodTarget(period:period)}.buttonStyle(StationPrimary120()).disabled(busy)}
                    if closed{Button("فتح الإقفال"){
                        reason=Pr147Reason(title:"فتح إقفال \(period)",hint:"بتقدر تفتح آخر شهر مقفل فقط.",confirm:"فتح"){text in
                            _=try await model.api("/staff/payroll142/periods/\(period)/reopen",method:"POST",body:["reason":text]);await load()}
                    }.buttonStyle(StationSecondary120())}
                    Button("تنزيل CSV"){Task{await exportMonth()}}.buttonStyle(StationSecondary120()).disabled(busy)
                }
            }
            if rows.isEmpty{NativeCard{Text("ما في موظفين بهالشهر.").foregroundStyle(.secondary)}}
            ForEach(Array(rows.enumerated()),id:\.offset){_,row in
                NavigationLink{PayrollEmployee147(model:model,employeeID:Int(textValue(row["employee_id"],fallback:"")) ?? 0,name:textValue(row["full_name"]),period:period,owner:isOwner)}label:{ledgerCard(row)}.buttonStyle(.plain)
            }
        }
    }
    private func ledgerCard(_ row:[String:Any])->some View{
        NativeCard{
            HStack{
                VStack(alignment:.leading,spacing:2){
                    Text(textValue(row["full_name"])).font(.system(size:15,weight:.bold))
                    if !textValue(row["job_title"],fallback:"").isEmpty{Text(textValue(row["job_title"])).font(.caption).foregroundStyle(.secondary)}
                }
                Spacer()
                Image(systemName:"chevron.left").font(.caption).foregroundStyle(.secondary)
            }
            ValueLine(title:"الراتب",value:pr147Money(row["salary_jod"]))
            ValueLine(title:"رصيد سابق عليه",value:pr147Money(row["opening_jod"]))
            ValueLine(title:"سحب",value:pr147Money(row["withdrawals_jod"]))
            ValueLine(title:"خصم",value:pr147Money(row["deductions_jod"]))
            ValueLine(title:"ضمان",value:pr147Money(row["social_jod"]))
            ValueLine(title:"تسوية لصالحه",value:pr147Money(row["adjustments_jod"]))
            ValueLine(title:"إضافي / مكافأة",value:pr147Money(row["additions_jod"]))
            Divider()
            ValueLine(title:"مجموع الحساب",value:pr147Money(row["total_jod"]))
            ValueLine(title:"المستحق له",value:pr147Money(row["due_jod"]))
            ValueLine(title:"عليه للشهر الجاي",value:pr147Money(row["closing_jod"]))
        }
    }
    // MARK: الموظفين
    @ViewBuilder private var employeesView:some View{
        HStack(spacing:10){
            if isOwner{Button("+ موظف جديد"){employeeTarget=Pr147EmployeeTarget(row:nil)}.buttonStyle(StationPrimary120())}
            Toggle("عرض غير الفعّالين",isOn:$showInactive).font(.footnote)
        }
        if employees.isEmpty && !loading{NativeCard{Text("ما في موظفين.").foregroundStyle(.secondary)}}
        ForEach(Array(employees.enumerated()),id:\.offset){_,row in
            NativeCard{
                HStack{
                    Text(textValue(row["full_name"])).font(.system(size:15,weight:.bold))
                    Spacer()
                    StatusPill(label:(row["active"] as? Bool)==false ? "غير فعّال":"فعّال",color:(row["active"] as? Bool)==false ? .gray:StationStyle.green)
                }
                if !textValue(row["job_title"],fallback:"").isEmpty{Text(textValue(row["job_title"])).font(.caption).foregroundStyle(.secondary)}
                ValueLine(title:"الراتب الأساسي",value:pr147Money(row["base_salary_jod"]))
                ValueLine(title:"الرصيد الافتتاحي",value:pr147Money(row["opening_balance_jod"]))
                ValueLine(title:"من شهر",value:textValue(row["start_period"]))
                ValueLine(title:"إلى شهر",value:textValue(row["end_period"],fallback:"مستمر"))
                ValueLine(title:"حساب التطبيق",value:textValue(row["account_name"],fallback:"غير مربوط"))
                HStack(spacing:12){
                    NavigationLink{PayrollEmployee147(model:model,employeeID:Int(textValue(row["id"],fallback:"")) ?? 0,name:textValue(row["full_name"]),period:period,owner:isOwner)}label:{Text("كشف الموظف")}
                    if isOwner{
                        Button("تعديل"){employeeTarget=Pr147EmployeeTarget(row:row)}
                        Button("ربط حساب"){linkTarget=Pr147EmployeeTarget(row:row)}
                    }
                }.font(.caption.bold())
            }
        }
    }
    // MARK: الحركات
    @ViewBuilder private var entriesView:some View{
        Button(isOwner ? "+ حركة جديدة":"+ طلب حركة جديدة"){entryTarget=Pr147EntryTarget(employeeID:nil)}.buttonStyle(StationPrimary120())
        if !isOwner{Text("المحاسب بيطلب والمالك بيوافق. الطلب المعلّق ما بينحسب بأي رصيد.").font(.caption).foregroundStyle(.secondary)}
        if entries.isEmpty && !loading{NativeCard{Text("ما في حركات بهالشهر.").foregroundStyle(.secondary)}}
        ForEach(Array(entries.enumerated()),id:\.offset){_,row in entryCard(row)}
    }
    private func entryCard(_ row:[String:Any])->some View{
        let voided = !(row["voided_at"] is NSNull) && row["voided_at"] != nil
        return NativeCard{
            HStack{
                VStack(alignment:.leading,spacing:2){
                    Text(textValue(row["full_name"])).font(.system(size:14,weight:.bold))
                    Text("\(pr147Kind(row["kind"])) · \(textValue(row["entry_date"],fallback:textValue(row["period"])))").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(pr147Money(row["amount_jod"])) د.أ").font(.system(size:15,weight:.semibold)).monospacedDigit().strikethrough(voided)
            }
            if !textValue(row["label"],fallback:"").isEmpty{Text(textValue(row["label"])).font(.caption)}
            if !textValue(row["note"],fallback:"").isEmpty{Text(textValue(row["note"])).font(.caption).foregroundStyle(.secondary)}
            if voided{StatusPill(label:"ملغاة · \(textValue(row["void_reason"],fallback:""))",color:.gray)}
            else if !(row["pending_void_request"] is NSNull) && row["pending_void_request"] != nil{StatusPill(label:"طلب حذف معلّق",color:.orange)}
            else{
                if isOwner{
                    Button("نقل لشهر آخر"){moveTarget=Pr147MoveTarget(entryID:Int(textValue(row["id"],fallback:"0")) ?? 0,period:textValue(row["period"],fallback:period))}.font(.caption.bold())
                }
                Button(isOwner ? "إلغاء الحركة":"طلب حذف",role:.destructive){
                    let id=textValue(row["id"],fallback:"0")
                    reason=Pr147Reason(title:isOwner ? "إلغاء الحركة":"طلب حذف الحركة",hint:"بينسجل السبب بسجل النشاط.",confirm:isOwner ? "إلغاء الحركة":"إرسال الطلب"){text in
                        if isOwner{_=try await model.api("/staff/payroll142/entries/\(id)/void",method:"POST",body:["reason":text])}
                        else{_=try await model.api("/staff/payroll142/requests/void",method:"POST",body:["entry_id":Int(id) ?? 0,"reason":text])}
                        await load()}
                }.font(.caption.bold())
            }
        }
    }
    // MARK: الطلبات
    @ViewBuilder private var requestsView:some View{
        let items=list(requests["items"])
        Picker("الحالة",selection:$requestStatus){Text("المعلّقة").tag("pending");Text("تمت").tag("approved");Text("مرفوضة").tag("rejected");Text("الكل").tag("all")}.pickerStyle(.segmented)
        if items.isEmpty && !loading{NativeCard{Text("ما في طلبات.").foregroundStyle(.secondary)}}
        ForEach(Array(items.enumerated()),id:\.offset){_,row in
            let status=textValue(row["status"]);let id=textValue(row["id"],fallback:"0")
            NativeCard{
                HStack{
                    Text(textValue(row["req_type"])=="void" ? "طلب حذف حركة":"طلب حركة جديدة").font(.system(size:14,weight:.bold))
                    Spacer();StatusPill(label:pr147StatusNames[status] ?? status,color:status=="approved" ? StationStyle.green:status=="pending" ? .orange:.gray)
                }
                ValueLine(title:"الموظف",value:textValue(row["employee_name"]))
                ValueLine(title:"النوع",value:pr147Kind(row["kind"]))
                ValueLine(title:"المبلغ",value:"\(pr147Money(row["amount_jod"])) د.أ")
                ValueLine(title:"الشهر",value:textValue(row["period"]))
                ValueLine(title:"طلبه",value:textValue(row["requested_by_name"],fallback:textValue(row["requested_by"])))
                if !textValue(row["label"],fallback:"").isEmpty{Text(textValue(row["label"])).font(.caption)}
                if !textValue(row["reason"],fallback:"").isEmpty{Text("السبب: "+textValue(row["reason"])).font(.caption).foregroundStyle(.secondary)}
                if !textValue(row["decision_note"],fallback:"").isEmpty{Text("ملاحظة القرار: "+textValue(row["decision_note"])).font(.caption).foregroundStyle(.secondary)}
                if status=="pending"{
                    HStack(spacing:10){
                        if isOwner{
                            Button("موافقة"){Task{await decide(id,"approve",nil)}}.buttonStyle(StationPrimary120()).disabled(busy)
                            Button("رفض",role:.destructive){
                                reason=Pr147Reason(title:"رفض الطلب",hint:"السبب بيوصل للمحاسب.",confirm:"رفض"){text in
                                    _=try await model.api("/staff/payroll142/requests/\(id)/reject",method:"POST",body:["reason":text]);await load()}
                            }.buttonStyle(StationSecondary120())
                        }else{
                            Button("إلغاء الطلب",role:.destructive){Task{await decide(id,"cancel",nil)}}.buttonStyle(StationSecondary120()).disabled(busy)
                        }
                    }
                }
            }
        }
    }
    // MARK: الملاحظات
    @ViewBuilder private var notesView:some View{
        Picker("الحالة",selection:$noteStatus){Text("بدون رد").tag("open");Text("تم الرد").tag("answered");Text("الكل").tag("all")}.pickerStyle(.segmented)
        if notes.isEmpty && !loading{NativeCard{Text("ما في ملاحظات.").foregroundStyle(.secondary)}}
        ForEach(Array(notes.enumerated()),id:\.offset){_,row in
            let id=textValue(row["id"],fallback:"0")
            NativeCard{
                HStack{Text(textValue(row["employee_name"])).font(.system(size:14,weight:.bold));Spacer();Text(textValue(row["period"])).font(.caption).foregroundStyle(.secondary)}
                if !textValue(row["entry_kind"],fallback:"").isEmpty{Text("على حركة: \(pr147Kind(row["entry_kind"])) \(pr147Money(row["entry_amount"])) \(textValue(row["entry_label"],fallback:""))").font(.caption).foregroundStyle(.secondary)}
                Text(textValue(row["message"])).font(.subheadline)
                if textValue(row["status"])=="answered"{Text("ردك: "+textValue(row["response"])).font(.caption).foregroundStyle(StationStyle.green)}
                else{
                    Button("رد"){
                        reason=Pr147Reason(title:"الرد على الموظف",hint:"الرد بيظهر للموظف بصفحة راتبه.",confirm:"إرسال"){text in
                            _=try await model.api("/staff/payroll142/notes/\(id)/reply",method:"POST",body:["reason":text]);await load()}
                    }.buttonStyle(StationSecondary120())
                }
            }
        }
    }
    // MARK: الشبكة
    private func load()async{
        loading=true;defer{loading=false}
        do{
            switch tab{
            case .ledger:ledger=try await model.api("/staff/payroll142/ledger?period=\(period)") as? [String:Any] ?? [:]
            case .employees:employees=list((try await model.api("/staff/payroll142/employees?include_inactive=\(showInactive ? "true":"false")") as? [String:Any])?["items"])
            case .entries:
                entries=list((try await model.api("/staff/payroll142/entries?period=\(period)") as? [String:Any])?["items"])
                employees=list((try await model.api("/staff/payroll142/employees") as? [String:Any])?["items"])
            case .requests:requests=try await model.api("/staff/payroll142/requests?status=\(requestStatus)") as? [String:Any] ?? [:]
            case .notes:notes=list((try await model.api("/staff/payroll142/notes?status=\(noteStatus)") as? [String:Any])?["items"])
            case .tools:break
            }
            issue=nil
        }catch{
            if let message=stationReadFailure(error){issue=(error as? StationAPIError)?.errorDescription ?? message}
        }
    }
    private func closePeriod()async{
        guard !busy else{return};busy=true;defer{busy=false}
        do{_=try await model.api("/staff/payroll142/periods/\(period)/close",method:"POST",body:[:]);await load()}
        catch{issue=pr147Message(error,"تعذّر الإقفال")}
    }
    private func exportMonth()async{
        guard !busy else{return};busy=true;defer{busy=false}
        do{share=NativeShareFile(url:try await model.downloadNativeFile("/staff/payroll142/export?period=\(period)",title:"رواتب \(period)"))}
        catch{issue=pr147Message(error,"تعذّر تنزيل الملف")}
    }
    private func decide(_ id:String,_ action:String,_ body:[String:Any]?)async{
        guard !busy else{return};busy=true;defer{busy=false}
        do{_=try await model.api("/staff/payroll142/requests/\(id)/\(action)",method:"POST",body:body ?? [:]);await load()}
        catch{issue=pr147Message(error,"تعذّر تنفيذ الإجراء")}
    }
}
private struct Pr147EntryTarget:Identifiable{let id=UUID();let employeeID:Int?}
private struct Pr147EmployeeTarget:Identifiable{let id=UUID();let row:[String:Any]?}

@MainActor private struct PayrollEmployee147:View{
    @ObservedObject var model:StationAppModel
    let employeeID:Int;let name:String;let period:String;let owner:Bool
    @State private var rows:[[String:Any]]=[]
    @State private var entries:[[String:Any]]=[]
    @State private var issue:String?
    @State private var loading=true
    @State private var share:NativeShareFile?
    var body:some View{
        ScreenBase(name){
            if let issue{NativeCard{Text(issue).foregroundStyle(.red)}}
            if loading{ProgressView()}
            if owner{Button("تنزيل كشف الموظف CSV"){Task{await export()}}.buttonStyle(StationSecondary120())}
            HStack(spacing:10){
                Button("كشف الشهر PDF"){Task{await statement("month")}}.buttonStyle(StationSecondary120())
                Button("كشف كامل PDF"){Task{await statement("all")}}.buttonStyle(StationSecondary120())
            }
            ForEach(Array(rows.reversed().enumerated()),id:\.offset){_,row in
                NativeCard{
                    HStack{Text(textValue(row["period"])).font(.headline).monospacedDigit();Spacer();StatusPill(label:(row["closed"] as? Bool)==true ? "مقفل":"مفتوح",color:(row["closed"] as? Bool)==true ? StationStyle.green:.orange)}
                    ValueLine(title:"رصيد سابق",value:pr147Money(row["opening_jod"]))
                    ValueLine(title:"سحب",value:pr147Money(row["withdrawals_jod"]))
                    ValueLine(title:"خصم",value:pr147Money(row["deductions_jod"]))
                    ValueLine(title:"ضمان",value:pr147Money(row["social_jod"]))
                    ValueLine(title:"تسوية لصالحه",value:pr147Money(row["adjustments_jod"]))
                    ValueLine(title:"إضافي / مكافأة",value:pr147Money(row["additions_jod"]))
                    ValueLine(title:"المستحق له",value:pr147Money(row["due_jod"]))
                    ValueLine(title:"عليه للشهر الجاي",value:pr147Money(row["closing_jod"]))
                }
            }
            SectionHeading(title:"الحركات",detail:"\(entries.count)")
            ForEach(Array(entries.enumerated()),id:\.offset){_,row in
                let voided = !(row["voided_at"] is NSNull) && row["voided_at"] != nil
                NativeCard{
                    HStack{
                        Text("\(pr147Kind(row["kind"])) · \(textValue(row["entry_date"],fallback:textValue(row["period"])))").font(.caption)
                        Spacer();Text("\(pr147Money(row["amount_jod"])) د.أ").monospacedDigit().strikethrough(voided)
                    }
                    if !textValue(row["label"],fallback:"").isEmpty{Text(textValue(row["label"])).font(.caption).foregroundStyle(.secondary)}
                }
            }
        }
        .task{await load()}
        .sheet(item:$share){file in NativeActivitySheet(items:[file.url])}
    }
    private func load()async{
        loading=true;defer{loading=false}
        do{
            let upto=pr147ThisMonth()
            rows=list((try await model.api("/staff/payroll142/employees/\(employeeID)/ledger?upto=\(upto)") as? [String:Any])?["rows"])
            entries=list((try await model.api("/staff/payroll142/entries?employee_id=\(employeeID)") as? [String:Any])?["items"])
            issue=nil
        }catch{if let message=stationReadFailure(error){issue=(error as? StationAPIError)?.errorDescription ?? message}}
    }
    private func statement(_ scope:String)async{
        do{share=NativeShareFile(url:try await model.downloadNativeFile("/staff/payroll142/employees/\(employeeID)/statement?period=\(period)&scope=\(scope)",title:name+" "+period))}
        catch{issue=pr147Message(error,"تعذّر تنزيل الكشف")}
    }
    private func export()async{
        do{share=NativeShareFile(url:try await model.downloadNativeFile("/staff/payroll142/employees/\(employeeID)/export",title:name))}
        catch{issue=pr147Message(error,"تعذّر تنزيل الملف")}
    }
}

@MainActor private struct Pr147EntryForm:View{
    @ObservedObject var model:StationAppModel
    let employees:[[String:Any]];let period:String;let owner:Bool;let preset:Int?
    let onDone:()->Void
    @Environment(\.dismiss) private var dismiss
    @State private var employeeID=0
    @State private var kind="withdraw"
    @State private var amountText=""
    @State private var label=""
    @State private var note=""
    @State private var hasDate=false
    @State private var date=Date()
    @State private var saving=false
    @State private var issue:String?
    private var kinds:[(String,String,String,Bool)]{owner ? pr147Kinds.filter{$0.0 != "overtime"}:pr147Kinds.filter{$0.0=="withdraw"||$0.0=="deduction"}}
    private static let formatter:DateFormatter={let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX");f.dateFormat="yyyy-MM-dd";return f}()
    var body:some View{
        NavigationStack{
            Form{
                Section("الموظف"){
                    Picker("الموظف",selection:$employeeID){
                        Text("اختر الموظف").tag(0)
                        ForEach(Array(employees.enumerated()),id:\.offset){_,e in Text(textValue(e["full_name"])).tag(Int(textValue(e["id"],fallback:"")) ?? 0)}
                    }
                }
                Section("نوع الحركة"){
                    Picker("النوع",selection:$kind){ForEach(kinds,id:\.0){Text($0.1).tag($0.0)}}
                    Text(kinds.first{$0.0==kind}?.2 ?? "").font(.caption).foregroundStyle(.secondary)
                }
                Section("التفاصيل"){
                    TextField("المبلغ (د.أ)",text:$amountText).keyboardType(.decimalPad)
                    Toggle("تاريخ محدد",isOn:$hasDate)
                    if hasDate{DatePicker("التاريخ",selection:$date,displayedComponents:.date)}
                    else{Text("الشهر: \(period)").font(.caption).foregroundStyle(.secondary)}
                    TextField("بيان (اختياري)",text:$label)
                    TextField("ملاحظة (اختياري)",text:$note)
                }
                if !owner{Section{Text("هاد طلب للمالك، وما بينحسب بأي رصيد إلا بعد موافقته.").font(.caption)}}
                if let issue{Section{Text(issue).foregroundStyle(.red)}}
            }
            .navigationTitle(owner ? "حركة جديدة":"طلب حركة")
            .toolbar{
                ToolbarItem(placement:.cancellationAction){Button("إلغاء"){dismiss()}}
                ToolbarItem(placement:.confirmationAction){Button(owner ? "حفظ":"إرسال"){Task{await save()}}.disabled(saving)}
            }
        }
        .onAppear{if let preset{employeeID=preset}}
    }
    private func save()async{
        guard !saving else{return}
        guard employeeID>0 else{issue="اختر الموظف";return}
        let amount=amountText.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !amount.isEmpty else{issue="اكتب المبلغ";return}
        var body:[String:Any]=["employee_id":employeeID,"kind":kind,"amount_jod":amount]
        if hasDate{body["entry_date"]=Self.formatter.string(from:date)}else{body["period"]=period}
        let l=label.trimmingCharacters(in:.whitespacesAndNewlines);if !l.isEmpty{body["label"]=l}
        let n=note.trimmingCharacters(in:.whitespacesAndNewlines);if !n.isEmpty{body["note"]=n}
        saving=true;issue=nil;defer{saving=false}
        do{
            _=try await model.api(owner ? "/staff/payroll142/entries":"/staff/payroll142/requests/entry",method:"POST",body:body)
            onDone();dismiss()
        }catch{issue=pr147Message(error,"تعذّر الحفظ")}
    }
}

@MainActor private struct Pr147EmployeeForm:View{
    @ObservedObject var model:StationAppModel
    let row:[String:Any]?;let period:String
    let onDone:()->Void
    @Environment(\.dismiss) private var dismiss
    @State private var fullName=""
    @State private var jobTitle=""
    @State private var salary=""
    @State private var opening="0"
    @State private var startPeriod=""
    @State private var endPeriod=""
    @State private var active=true
    @State private var notes=""
    @State private var saving=false
    @State private var issue:String?
    var body:some View{
        NavigationStack{
            Form{
                Section("الموظف"){
                    TextField("الاسم",text:$fullName)
                    TextField("المسمى الوظيفي",text:$jobTitle)
                }
                Section("الأرقام (د.أ)"){
                    TextField("الراتب الأساسي",text:$salary).keyboardType(.decimalPad)
                    TextField("الرصيد عليه قبل شهر البداية",text:$opening).keyboardType(.decimalPad)
                }
                Section("الفترة (صيغة yyyy-MM)"){
                    TextField("شهر البداية",text:$startPeriod).keyboardType(.numbersAndPunctuation)
                    TextField("شهر النهاية (فاضي = لسا شغال)",text:$endPeriod).keyboardType(.numbersAndPunctuation)
                    Toggle("فعّال",isOn:$active)
                }
                Section("ملاحظات"){TextField("ملاحظات",text:$notes)}
                Section{Text("بعد إقفال أشهر ما بيصير تغيير الراتب أو الرصيد الافتتاحي أو شهر البداية.").font(.caption).foregroundStyle(.secondary)}
                if let issue{Section{Text(issue).foregroundStyle(.red)}}
            }
            .navigationTitle(row==nil ? "إضافة موظف":"تعديل موظف")
            .toolbar{
                ToolbarItem(placement:.cancellationAction){Button("إلغاء"){dismiss()}}
                ToolbarItem(placement:.confirmationAction){Button("حفظ"){Task{await save()}}.disabled(saving)}
            }
        }
        .onAppear{
            startPeriod=period
            guard let row else{return}
            fullName=textValue(row["full_name"],fallback:"");jobTitle=textValue(row["job_title"],fallback:"")
            salary=textValue(row["base_salary_jod"],fallback:"");opening=textValue(row["opening_balance_jod"],fallback:"0")
            startPeriod=textValue(row["start_period"],fallback:period);endPeriod=textValue(row["end_period"],fallback:"")
            active=(row["active"] as? Bool) != false;notes=textValue(row["notes"],fallback:"")
        }
    }
    private func clean(_ text:String)->Any{let v=text.trimmingCharacters(in:.whitespacesAndNewlines);return v.isEmpty ? NSNull():v}
    private func save()async{
        guard !saving else{return}
        let name=fullName.trimmingCharacters(in:.whitespacesAndNewlines)
        guard name.count>=2 else{issue="اكتب اسم الموظف";return}
        let salaryText=salary.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !salaryText.isEmpty else{issue="اكتب الراتب الأساسي";return}
        let openingText=opening.trimmingCharacters(in:.whitespacesAndNewlines)
        let body:[String:Any]=["full_name":name,"job_title":clean(jobTitle),"base_salary_jod":salaryText,"opening_balance_jod":openingText.isEmpty ? "0":openingText,
            "start_period":clean(startPeriod),"end_period":clean(endPeriod),"active":active,"notes":clean(notes)]
        saving=true;issue=nil;defer{saving=false}
        do{
            if let row{_=try await model.api("/staff/payroll142/employees/\(textValue(row["id"],fallback:"0"))",method:"PUT",body:body)}
            else{_=try await model.api("/staff/payroll142/employees",method:"POST",body:body)}
            onDone();dismiss()
        }catch{issue=pr147Message(error,"تعذّر الحفظ")}
    }
}

@MainActor private struct Pr147LinkSheet:View{
    @ObservedObject var model:StationAppModel
    let employee:[String:Any]
    let onDone:()->Void
    @Environment(\.dismiss) private var dismiss
    @State private var query=""
    @State private var results:[[String:Any]]=[]
    @State private var issue:String?
    @State private var working=false
    var body:some View{
        NavigationStack{
            Form{
                Section("الموظف: \(textValue(employee["full_name"]))"){
                    Text("الحساب الحالي: \(textValue(employee["account_name"],fallback:"غير مربوط"))").font(.caption)
                    if !(employee["account_id"] is NSNull) && employee["account_id"] != nil{Button("فك الربط",role:.destructive){Task{await link(nil)}}}
                }
                Section("ابحث عن حساب (اسم أو رقم هاتف)"){
                    TextField("حرفين على الأقل",text:$query).onSubmit{Task{await search()}}
                    Button("بحث"){Task{await search()}}.disabled(query.trimmingCharacters(in:.whitespacesAndNewlines).count<2)
                }
                Section{
                    ForEach(Array(results.enumerated()),id:\.offset){_,r in
                        Button{Task{await link(Int(textValue(r["id"],fallback:"")))}}label:{
                            VStack(alignment:.leading){
                                Text(textValue(r["full_name"]));Text(textValue(r["phone"])).font(.caption).foregroundStyle(.secondary)
                                if !textValue(r["linked_to"],fallback:"").isEmpty{Text("مربوط بـ "+textValue(r["linked_to"])).font(.caption).foregroundStyle(.orange)}
                            }
                        }.disabled(working)
                    }
                }
                if let issue{Section{Text(issue).foregroundStyle(.red)}}
            }
            .navigationTitle("ربط حساب")
            .toolbar{ToolbarItem(placement:.cancellationAction){Button("إغلاق"){dismiss()}}}
        }
    }
    private func search()async{
        let q=query.trimmingCharacters(in:.whitespacesAndNewlines);guard q.count>=2 else{return}
        guard let encoded=q.addingPercentEncoding(withAllowedCharacters:.urlQueryAllowed) else{return}
        do{results=list((try await model.api("/staff/payroll142/accounts?q=\(encoded)") as? [String:Any])?["items"]);issue=nil}
        catch{issue=pr147Message(error,"تعذّر البحث")}
    }
    private func link(_ id:Int?)async{
        guard !working else{return};working=true;defer{working=false}
        var body:[String:Any]=[:]
        if let id{body["customer_id"]=id}else{body["customer_id"]=NSNull()}
        do{_=try await model.api("/staff/payroll142/employees/\(textValue(employee["id"],fallback:"0"))/link",method:"PUT",body:body);onDone();dismiss()}
        catch{issue=pr147Message(error,"تعذّر الربط")}
    }
}

// راتبي: الموظف المربوط بحسابه يشوف حسابه فقط. السيرفر بيحدد الموظف من الجلسة.
@MainActor private struct PayrollMe147:View{
    @ObservedObject var model:StationAppModel
    @State private var data:[String:Any]=[:]
    @State private var month=""
    @State private var issue:String?
    @State private var loading=true
    @State private var noteTarget:Pr147NoteTarget?
    private var rows:[[String:Any]]{list(data["rows"])}
    private var current:[String:Any]?{rows.first{textValue($0["period"])==month} ?? rows.last}
    var body:some View{
        ScreenBase("راتبي"){
            if let issue{NativeCard{Text(issue).foregroundStyle(.red)}}
            if loading{ProgressView()}
            if let current{
                Picker("الشهر",selection:$month){ForEach(Array(rows.reversed().enumerated()),id:\.offset){_,r in Text(textValue(r["period"])+((r["closed"] as? Bool)==true ? "":" (الحالي)")).tag(textValue(r["period"]))}}.pickerStyle(.menu)
                let owes=(numeric(current["closing_jod"]) ?? 0)>0
                let due=(numeric(current["due_jod"]) ?? 0)>0
                let shown:Any?=owes ? current["closing_jod"]:(due ? current["due_jod"]:0)
                HeroBanner(title:(current["closed"] as? Bool)==true ? "رصيدك آخر الشهر":"رصيدك (متوقع، الشهر لسا مفتوح)",value:"\(pr147Money(shown)) د.أ",detail:owes ? "عليك. هاد المبلغ زيادة عن راتبك وبيتحسب عليك بالشهر الجاي.":due ? "إلك. راتب ما سحبته كله.":"صفر. حسابك متعادل.",icon:"banknote")
                NativeCard{
                    ValueLine(title:"راتبك الأساسي",value:pr147Money(current["salary_jod"]))
                    ValueLine(title:"رصيد سابق عليك",value:pr147Money(current["opening_jod"]))
                    ValueLine(title:"سحب",value:pr147Money(current["withdrawals_jod"]))
                    ValueLine(title:"خصم",value:pr147Money(current["deductions_jod"]))
                    ValueLine(title:"ضمان",value:pr147Money(current["social_jod"]))
                    ValueLine(title:"تسوية لصالحك",value:pr147Money(current["adjustments_jod"]))
                    ValueLine(title:"إضافي / مكافأة",value:pr147Money(current["additions_jod"]))
                    ValueLine(title:"مجموع الحساب",value:pr147Money(current["total_jod"]))
                }
                SectionHeading(title:"حركات الشهر")
                let entries=list(data["entries"]).filter{textValue($0["period"])==textValue(current["period"])}
                if entries.isEmpty{NativeCard{Text("ما في حركات بهالشهر.").foregroundStyle(.secondary)}}
                ForEach(Array(entries.enumerated()),id:\.offset){_,e in
                    NativeCard{
                        HStack{Text("\(pr147Kind(e["kind"])) · \(textValue(e["entry_date"],fallback:textValue(e["period"])))").font(.caption);Spacer();Text("\(pr147Money(e["amount_jod"])) د.أ").monospacedDigit()}
                        if !textValue(e["label"],fallback:"").isEmpty{Text(textValue(e["label"])).font(.caption).foregroundStyle(.secondary)}
                        Button("عندي ملاحظة على هاي الحركة"){noteTarget=Pr147NoteTarget(entryID:Int(textValue(e["id"],fallback:"")),period:textValue(e["period"]))}.font(.caption.bold())
                    }
                }
                Button("ملاحظة على الشهر"){noteTarget=Pr147NoteTarget(entryID:nil,period:textValue(current["period"]))}.buttonStyle(StationSecondary120())
            }
            let notes=list(data["notes"])
            if !notes.isEmpty{
                SectionHeading(title:"ملاحظاتك")
                ForEach(Array(notes.enumerated()),id:\.offset){_,n in
                    NativeCard{
                        HStack{Text(textValue(n["period"])).font(.caption.bold());Spacer();StatusPill(label:textValue(n["status"])=="answered" ? "تم الرد":"بانتظار الرد",color:textValue(n["status"])=="answered" ? StationStyle.green:.orange)}
                        Text(textValue(n["message"])).font(.subheadline)
                        if !textValue(n["response"],fallback:"").isEmpty{Text("رد الإدارة: "+textValue(n["response"])).font(.caption).foregroundStyle(StationStyle.green)}
                    }
                }
            }
        }
        .task{await load()}
        .refreshable{await load()}
        .sheet(item:$noteTarget){t in Pr147NoteSheet(model:model,target:t){Task{await load()}}}
    }
    private func load()async{
        loading=true;defer{loading=false}
        do{
            data=try await model.api("/customer/payroll142/me") as? [String:Any] ?? [:]
            if month.isEmpty{month=textValue(rows.last?["period"],fallback:"")}
            issue=nil
        }catch{if let message=stationReadFailure(error){issue=(error as? StationAPIError)?.errorDescription ?? message}}
    }
}
// MARK: - Payroll Stage B (review, audit, compare, recurring, settings, move)
private let pr147ActionNames:[String:String]=[
    "payroll_employee_add":"إضافة موظف","payroll_employee_edit":"تعديل موظف","payroll_entry_add":"إضافة حركة","payroll_entry_void":"إلغاء حركة","payroll_entry_move":"نقل حركة",
    "payroll_period_close":"إقفال شهر","payroll_period_reopen":"فتح إقفال","payroll_export":"تصدير","payroll_import":"استيراد","payroll_redistribute":"توزيع أشهر","payroll_request_entry":"طلب حركة",
    "payroll_request_void":"طلب حذف","payroll_request_approve":"موافقة","payroll_request_reject":"رفض","payroll_request_cancel":"إلغاء طلب","payroll_link":"ربط حساب","payroll_unlink":"فصل حساب",
    "payroll_recurring_add":"إضافة متكرر","payroll_recurring_stop":"إيقاف متكرر","payroll_recurring_apply":"تنزيل متكرر","payroll_cap":"السقف","payroll_note_add":"ملاحظة موظف",
    "payroll_note_reply":"رد على ملاحظة","payroll_statement_print":"طباعة كشف","payroll_rates":"نسب الضمان"]
private func pr147Detail(_ value:Any?)->String{
    if let d=value as? [String:Any]{
        let parts:[String]=d.keys.sorted().map{key in key+": "+textValue(d[key],fallback:"")}
        return parts.joined(separator:" · ")
    }
    return textValue(value,fallback:"")
}
private struct Pr147PeriodTarget:Identifiable{let id=UUID();let period:String}
private struct Pr147MoveTarget:Identifiable{let id=UUID();let entryID:Int;let period:String}

@MainActor private struct Pr147ReviewSheet:View{
    @ObservedObject var model:StationAppModel
    let period:String
    let onDone:()->Void
    @Environment(\.dismiss) private var dismiss
    @State private var review:[String:Any]=[:]
    @State private var loading=true
    @State private var working=false
    @State private var issue:String?
    var body:some View{
        NavigationStack{
            ScrollView{
                VStack(alignment:.leading,spacing:12){
                    if loading{ProgressView()}
                    if let issue{NativeCard{Text(issue).foregroundStyle(.red)}}
                    if !review.isEmpty{
                        let checks:[[String:Any]]=list(review["checks"])
                        let totals:[String:Any]=review["totals"] as? [String:Any] ?? [:]
                        NativeCard{
                            Text("مراجعة قبل إقفال \(period)").font(.headline)
                            ValueLine(title:"إجمالي الرواتب",value:pr147Money(totals["salary_jod"]))
                            ValueLine(title:"المستحق للموظفين",value:pr147Money(totals["due_jod"]))
                            ValueLine(title:"المسحوب",value:pr147Money(totals["withdrawals_jod"]))
                            ValueLine(title:"عليهم للشهر الجاي",value:pr147Money(totals["closing_jod"]))
                        }
                        if checks.isEmpty{NativeCard{Text("ما في ملاحظات؛ الشهر جاهز للإقفال.").foregroundStyle(StationStyle.green)}}
                        ForEach(Array(checks.enumerated()),id:\.offset){_,check in
                            let level:String=textValue(check["level"],fallback:"info")
                            NativeCard{
                                HStack{
                                    Text(textValue(check["title"])).font(.system(size:14,weight:.bold))
                                    Spacer()
                                    StatusPill(label:level=="error" ? "يمنع":level=="warn" ? "تنبيه":"معلومة",color:level=="error" ? .red:level=="warn" ? .orange:.gray)
                                }
                                Text(textValue(check["detail"],fallback:"")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        let canClose:Bool=review["can_close"] as? Bool==true
                        Button("تأكيد إقفال الشهر"){Task{await close()}}.buttonStyle(StationPrimary120()).disabled(!canClose || working)
                        if !canClose && !loading{Text("ما بتقدر تقفل الشهر الآن؛ راجع الملاحظات فوق.").font(.caption).foregroundStyle(.secondary)}
                    }
                }.padding(16)
            }
            .navigationTitle("مراجعة الإقفال")
            .toolbar{ToolbarItem(placement:.cancellationAction){Button("إغلاق"){dismiss()}}}
            .task{await load()}
        }
    }
    private func load()async{
        loading=true;defer{loading=false}
        do{review=try await model.api("/staff/payroll142/periods/\(period)/review") as? [String:Any] ?? [:];issue=nil}
        catch{issue=pr147Message(error,"تعذّر تحميل المراجعة")}
    }
    private func close()async{
        guard !working else{return};working=true;defer{working=false}
        do{_=try await model.api("/staff/payroll142/periods/\(period)/close",method:"POST",body:[:]);onDone();dismiss()}
        catch{issue=pr147Message(error,"تعذّر الإقفال")}
    }
}

@MainActor private struct Pr147MoveSheet:View{
    @ObservedObject var model:StationAppModel
    let target:Pr147MoveTarget
    let onDone:()->Void
    @Environment(\.dismiss) private var dismiss
    @State private var newPeriod:String=""
    @State private var text=""
    @State private var working=false
    @State private var issue:String?
    var body:some View{
        NavigationStack{
            Form{
                Section("الشهر الحالي: \(target.period)"){
                    HStack{
                        Button{newPeriod=pr147Shift(newPeriod,-1)}label:{Image(systemName:"chevron.right")}.buttonStyle(.plain)
                        Spacer();Text(newPeriod).font(.headline).monospacedDigit();Spacer()
                        Button{newPeriod=pr147Shift(newPeriod,1)}label:{Image(systemName:"chevron.left")}.buttonStyle(.plain)
                    }
                }
                Section("سبب النقل"){TextField("اكتب السبب (3 أحرف على الأقل)",text:$text)}
                if let issue{Section{Text(issue).foregroundStyle(.red)}}
            }
            .navigationTitle("نقل الحركة لشهر")
            .toolbar{
                ToolbarItem(placement:.cancellationAction){Button("إلغاء"){dismiss()}}
                ToolbarItem(placement:.confirmationAction){Button("نقل"){Task{await run()}}.disabled(working)}
            }
            .onAppear{if newPeriod.isEmpty{newPeriod=pr147Shift(target.period,-1)}}
        }
    }
    private func run()async{
        let value=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard value.count>=3 else{issue="اكتب السبب (3 أحرف على الأقل)";return}
        working=true;issue=nil;defer{working=false}
        do{
            _=try await model.api("/staff/payroll142/entries/\(target.entryID)/move",method:"POST",body:["period":newPeriod,"reason":value])
            onDone();dismiss()
        }catch{issue=pr147Message(error,"تعذّر النقل")}
    }
}

@MainActor private struct PayrollTools147:View{
    @ObservedObject var model:StationAppModel
    var body:some View{
        VStack(spacing:10){
            NavigationLink{PayrollAudit147(model:model)}label:{toolRow("سجل النشاط","كل اللي صار على الرواتب ومين سواه","clock.arrow.circlepath")}.buttonStyle(.plain)
            NavigationLink{PayrollCompare147(model:model)}label:{toolRow("مقارنة الشهور","الرواتب والمستحقات شهر بشهر","chart.bar")}.buttonStyle(.plain)
            NavigationLink{PayrollRecurring147(model:model)}label:{toolRow("الحركات المتكررة","خصم أو سحب ثابت كل شهر","repeat")}.buttonStyle(.plain)
            NavigationLink{PayrollSettings147(model:model)}label:{toolRow("السقف ونسب الضمان","سقف رصيد الموظف ونسب الضمان الاجتماعي","slider.horizontal.3")}.buttonStyle(.plain)
        }
    }
    private func toolRow(_ title:String,_ detail:String,_ icon:String)->some View{
        NativeCard{
            HStack(spacing:12){
                Image(systemName:icon).font(.title3).frame(width:32)
                VStack(alignment:.leading,spacing:2){
                    Text(title).font(.system(size:15,weight:.bold))
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName:"chevron.left").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

@MainActor private struct PayrollAudit147:View{
    @ObservedObject var model:StationAppModel
    @State private var items:[[String:Any]]=[]
    @State private var action=""
    @State private var offset=0
    @State private var hasMore=false
    @State private var loading=false
    @State private var issue:String?
    private var actionKeys:[String]{pr147ActionNames.keys.sorted()}
    var body:some View{
        ScreenBase("سجل نشاط الرواتب"){
            Picker("الإجراء",selection:$action){
                Text("كل الإجراءات").tag("")
                ForEach(actionKeys,id:\.self){key in Text(pr147ActionNames[key] ?? key).tag(key)}
            }
            if let issue{NativeCard{Text(issue).foregroundStyle(.red)}}
            if items.isEmpty && !loading{NativeCard{Text("ما في سجل بهالفلتر.").foregroundStyle(.secondary)}}
            ForEach(Array(items.enumerated()),id:\.offset){_,row in
                let key:String=textValue(row["action"],fallback:"")
                NativeCard{
                    HStack{
                        Text(pr147ActionNames[key] ?? key).font(.system(size:14,weight:.bold))
                        Spacer()
                        Text(textValue(row["at"],fallback:"")).font(.caption2).foregroundStyle(.secondary)
                    }
                    Text(textValue(row["actor_name"],fallback:textValue(row["actor"],fallback:""))).font(.caption).foregroundStyle(.secondary)
                    Text(pr147Detail(row["details"])).font(.caption)
                }
            }
            if loading{ProgressView()}
            if hasMore && !loading{Button("تحميل المزيد"){Task{await load(reset:false)}}.buttonStyle(StationSecondary120())}
        }
        .task(id:action){await load(reset:true)}
        .refreshable{await load(reset:true)}
    }
    private func load(reset:Bool)async{
        loading=true;defer{loading=false}
        if reset{offset=0}
        var path:String="/staff/payroll142/audit?offset=\(offset)"
        if !action.isEmpty{path+="&action="+action}
        do{
            let result:[String:Any]=try await model.api(path) as? [String:Any] ?? [:]
            let page:[[String:Any]]=list(result["items"])
            items=reset ? page:items+page
            offset+=page.count
            hasMore=page.count>=50
            issue=nil
        }catch{if let message=stationReadFailure(error){issue=(error as? StationAPIError)?.errorDescription ?? message}}
    }
}

@MainActor private struct PayrollCompare147:View{
    @ObservedObject var model:StationAppModel
    @State private var months=6
    @State private var data:[String:Any]=[:]
    @State private var loading=false
    @State private var issue:String?
    var body:some View{
        ScreenBase("مقارنة الشهور"){
            Picker("عدد الشهور",selection:$months){Text("3").tag(3);Text("6").tag(6);Text("12").tag(12)}.pickerStyle(.segmented)
            if let issue{NativeCard{Text(issue).foregroundStyle(.red)}}
            if loading{ProgressView()}
            let periods:[String]=(data["periods"] as? [Any] ?? []).map{textValue($0,fallback:"")}
            let totals:[Any]=data["totals"] as? [Any] ?? []
            if !periods.isEmpty{
                NativeCard{
                    Text("إجمالي كل الموظفين").font(.headline)
                    ForEach(Array(periods.enumerated()),id:\.offset){index,period in
                        ValueLine(title:period,value:index<totals.count ? pr147Money(totals[index]):"—")
                    }
                }
                ForEach(Array(list(data["employees"]).enumerated()),id:\.offset){_,emp in
                    let values:[Any]=emp["values"] as? [Any] ?? []
                    NativeCard{
                        Text(textValue(emp["name"])).font(.system(size:14,weight:.bold))
                        ForEach(Array(periods.enumerated()),id:\.offset){index,period in
                            ValueLine(title:period,value:index<values.count ? pr147Money(values[index]):"—")
                        }
                    }
                }
            }
        }
        .task(id:months){await load()}
        .refreshable{await load()}
    }
    private func load()async{
        loading=true;defer{loading=false}
        do{data=try await model.api("/staff/payroll142/compare?months=\(months)") as? [String:Any] ?? [:];issue=nil}
        catch{if let message=stationReadFailure(error){issue=(error as? StationAPIError)?.errorDescription ?? message}}
    }
}

private struct Pr147RecurringTarget:Identifiable{let id=UUID()}

@MainActor private struct PayrollRecurring147:View{
    @ObservedObject var model:StationAppModel
    @State private var items:[[String:Any]]=[]
    @State private var loading=false
    @State private var issue:String?
    @State private var add:Pr147RecurringTarget?
    @State private var reason:Pr147Reason?
    var body:some View{
        ScreenBase("الحركات المتكررة"){
            Button("+ حركة متكررة"){add=Pr147RecurringTarget()}.buttonStyle(StationPrimary120())
            Text("بتنزل تلقائيًا كل شهر من شهر البداية لين شهر النهاية أو لين توقفها.").font(.caption).foregroundStyle(.secondary)
            if let issue{NativeCard{Text(issue).foregroundStyle(.red)}}
            if loading{ProgressView()}
            if items.isEmpty && !loading{NativeCard{Text("ما في حركات متكررة.").foregroundStyle(.secondary)}}
            ForEach(Array(items.enumerated()),id:\.offset){_,row in
                let active:Bool=(row["active"] as? Bool) != false
                let id:String=textValue(row["id"],fallback:"0")
                NativeCard{
                    HStack{
                        Text(textValue(row["employee_name"])).font(.system(size:14,weight:.bold))
                        Spacer()
                        StatusPill(label:active ? "فعّالة":"موقوفة",color:active ? StationStyle.green:.gray)
                    }
                    ValueLine(title:"النوع",value:pr147Kind(row["kind"]))
                    ValueLine(title:"المبلغ",value:"\(pr147Money(row["amount_jod"])) د.أ")
                    ValueLine(title:"من شهر",value:textValue(row["start_period"]))
                    ValueLine(title:"إلى شهر",value:textValue(row["end_period"],fallback:"مستمر"))
                    if !textValue(row["label"],fallback:"").isEmpty{Text(textValue(row["label"])).font(.caption).foregroundStyle(.secondary)}
                    if active{
                        Button("إيقاف",role:.destructive){Task{await stop(id)}}.font(.caption.bold())
                    }
                }
            }
        }
        .task{await load()}
        .refreshable{await load()}
        .sheet(item:$add){_ in Pr147RecurringForm(model:model){Task{await load()}}}
    }
    private func load()async{
        loading=true;defer{loading=false}
        do{items=list((try await model.api("/staff/payroll142/recurring") as? [String:Any])?["items"]);issue=nil}
        catch{if let message=stationReadFailure(error){issue=(error as? StationAPIError)?.errorDescription ?? message}}
    }
    private func stop(_ id:String)async{
        do{_=try await model.api("/staff/payroll142/recurring/\(id)/stop",method:"POST",body:[:]);await load()}
        catch{issue=pr147Message(error,"تعذّر الإيقاف")}
    }
}

@MainActor private struct Pr147RecurringForm:View{
    @ObservedObject var model:StationAppModel
    let onDone:()->Void
    @Environment(\.dismiss) private var dismiss
    @State private var employees:[[String:Any]]=[]
    @State private var employeeID=0
    @State private var kind="withdraw"
    @State private var amount=""
    @State private var label=""
    @State private var start:String=pr147ThisMonth()
    @State private var hasEnd=false
    @State private var end:String=pr147ThisMonth()
    @State private var working=false
    @State private var issue:String?
    var body:some View{
        NavigationStack{
            Form{
                Section("الموظف"){
                    Picker("الموظف",selection:$employeeID){
                        ForEach(Array(employees.enumerated()),id:\.offset){_,row in
                            Text(textValue(row["full_name"])).tag(Int(textValue(row["id"],fallback:"0")) ?? 0)
                        }
                    }
                }
                Section("الحركة"){
                    Picker("النوع",selection:$kind){
                        ForEach(pr147Kinds.filter{$0.0 != "overtime"},id:\.0){item in Text(item.1).tag(item.0)}
                    }
                    TextField("المبلغ بالدينار",text:$amount).keyboardType(.decimalPad)
                    TextField("وصف (اختياري)",text:$label)
                }
                Section("المدة"){
                    Stepper("من شهر \(start)",onIncrement:{start=pr147Shift(start,1)},onDecrement:{start=pr147Shift(start,-1)})
                    Toggle("لها شهر نهاية",isOn:$hasEnd)
                    if hasEnd{Stepper("إلى شهر \(end)",onIncrement:{end=pr147Shift(end,1)},onDecrement:{end=pr147Shift(end,-1)})}
                }
                if let issue{Section{Text(issue).foregroundStyle(.red)}}
            }
            .navigationTitle("حركة متكررة")
            .toolbar{
                ToolbarItem(placement:.cancellationAction){Button("إلغاء"){dismiss()}}
                ToolbarItem(placement:.confirmationAction){Button("حفظ"){Task{await save()}}.disabled(working || employeeID==0)}
            }
            .task{await loadEmployees()}
        }
    }
    private func loadEmployees()async{
        do{
            employees=list((try await model.api("/staff/payroll142/employees") as? [String:Any])?["items"])
            if employeeID==0{employeeID=Int(textValue(employees.first?["id"],fallback:"0")) ?? 0}
        }catch{issue=pr147Message(error,"تعذّر تحميل الموظفين")}
    }
    private func save()async{
        guard !working else{return}
        let cleaned:String=amount.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !cleaned.isEmpty else{issue="اكتب المبلغ";return}
        working=true;issue=nil;defer{working=false}
        var body:[String:Any]=["employee_id":employeeID,"kind":kind,"amount_jod":cleaned,"start_period":start]
        let text:String=label.trimmingCharacters(in:.whitespacesAndNewlines)
        if !text.isEmpty{body["label"]=text}
        if hasEnd{body["end_period"]=end}
        do{_=try await model.api("/staff/payroll142/recurring",method:"POST",body:body);onDone();dismiss()}
        catch{issue=pr147Message(error,"تعذّر الحفظ")}
    }
}

@MainActor private struct PayrollSettings147:View{
    @ObservedObject var model:StationAppModel
    @State private var cap=""
    @State private var employeeRate=""
    @State private var employerRate=""
    @State private var message:String?
    @State private var issue:String?
    @State private var working=false
    var body:some View{
        ScreenBase("السقف ونسب الضمان"){
            if let issue{NativeCard{Text(issue).foregroundStyle(.red)}}
            if let message{NativeCard{Text(message).foregroundStyle(StationStyle.green)}}
            NativeCard{
                Text("سقف رصيد الموظف").font(.headline)
                Text("أعلى مبلغ بيصير على الموظف كرصيد مرحّل. اتركه فاضي لإلغاء السقف.").font(.caption).foregroundStyle(.secondary)
                TextField("السقف بالدينار",text:$cap).keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
                Button("حفظ السقف"){Task{await saveCap()}}.buttonStyle(StationPrimary120()).disabled(working)
            }
            NativeCard{
                Text("نسب الضمان الاجتماعي").font(.headline)
                Text("اكتبها كنسبة عشرية بين 0 و 0.5 (مثال: 0.075).").font(.caption).foregroundStyle(.secondary)
                TextField("نسبة الموظف",text:$employeeRate).keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
                TextField("نسبة المنشأة",text:$employerRate).keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
                Button("حفظ النسب"){Task{await saveRates()}}.buttonStyle(StationPrimary120()).disabled(working)
            }
        }
        .task{await load()}
    }
    private func load()async{
        do{
            let c:[String:Any]=try await model.api("/staff/payroll142/cap") as? [String:Any] ?? [:]
            cap=c["cap_jod"] is NSNull ? "":textValue(c["cap_jod"],fallback:"")
            let s:[String:Any]=try await model.api("/staff/payroll142/settings") as? [String:Any] ?? [:]
            employeeRate=textValue(s["employee_ss_rate"],fallback:"")
            employerRate=textValue(s["employer_ss_rate"],fallback:"")
            issue=nil
        }catch{if let text=stationReadFailure(error){issue=(error as? StationAPIError)?.errorDescription ?? text}}
    }
    private func saveCap()async{
        guard !working else{return};working=true;defer{working=false}
        let value:String=cap.trimmingCharacters(in:.whitespacesAndNewlines)
        let body:[String:Any]=["cap_jod":value.isEmpty ? NSNull():value as Any]
        do{_=try await model.api("/staff/payroll142/cap",method:"PUT",body:body);message="انحفظ السقف";issue=nil}
        catch{issue=pr147Message(error,"تعذّر الحفظ");message=nil}
    }
    private func saveRates()async{
        guard !working else{return};working=true;defer{working=false}
        let body:[String:Any]=["employee_ss_rate":employeeRate.trimmingCharacters(in:.whitespacesAndNewlines),"employer_ss_rate":employerRate.trimmingCharacters(in:.whitespacesAndNewlines)]
        do{_=try await model.api("/staff/payroll142/settings",method:"PUT",body:body);message="انحفظت النسب";issue=nil}
        catch{issue=pr147Message(error,"تعذّر الحفظ");message=nil}
    }
}

@MainActor private struct DeletionQueue147:View{
    @ObservedObject var model:StationAppModel
    @State private var status="pending"
    @State private var items:[[String:Any]]=[]
    @State private var issue:String?
    @State private var loading=false
    @State private var reason:Pr147Reason?
    @State private var approving:String?
    var body:some View{
        ScreenBase("طلبات حذف الحسابات"){
            Picker("الحالة",selection:$status){Text("بانتظار").tag("pending");Text("تم").tag("approved");Text("مرفوض").tag("rejected");Text("الكل").tag("all")}.pickerStyle(.segmented)
            Text("الزبون بيطلب والإدارة بتوافق. لازم يكون رصيده صفر ومافي جلسة جارية.").font(.caption).foregroundStyle(.secondary)
            if let issue{NativeCard{Text(issue).foregroundStyle(.red)}}
            if loading{ProgressView()}
            if items.isEmpty && !loading{NativeCard{Text("ما في طلبات.").foregroundStyle(.secondary)}}
            ForEach(Array(items.enumerated()),id:\.offset){_,row in
                let id:String=textValue(row["id"],fallback:"0")
                let state:String=textValue(row["status"],fallback:"")
                NativeCard{
                    HStack{
                        Text(textValue(row["full_name"])).font(.system(size:14,weight:.bold))
                        Spacer()
                        StatusPill(label:state=="pending" ? "بانتظار":state=="approved" ? "تم الحذف":state=="rejected" ? "مرفوض":"ألغاه الزبون",color:state=="pending" ? .orange:state=="approved" ? StationStyle.green:.gray)
                    }
                    ValueLine(title:"الهاتف",value:textValue(row["phone"]))
                    ValueLine(title:"اللوحة",value:textValue(row["plate_number"],fallback:"—"))
                    ValueLine(title:"الرصيد",value:pr147Money(row["balance_jod"])+" د.أ")
                    ValueLine(title:"وقت الطلب",value:String(textValue(row["requested_at"],fallback:"").prefix(16)))
                    if !textValue(row["decision_note"],fallback:"").isEmpty{Text("ملاحظة: "+textValue(row["decision_note"])).font(.caption).foregroundStyle(.secondary)}
                    if state=="pending"{
                        HStack(spacing:10){
                            Button("موافقة وحذف"){approving=id}.buttonStyle(StationPrimary120())
                            Button("رفض",role:.destructive){
                                reason=Pr147Reason(title:"رفض طلب الحذف",hint:"السبب بيظهر للزبون.",confirm:"رفض"){text in
                                    _=try await model.api("/staff/deletion147/\(id)/reject",method:"POST",body:["note":text]);await load()}
                            }.buttonStyle(StationSecondary120())
                        }
                    }
                }
            }
        }
        .task(id:status){await load()}
        .refreshable{await load()}
        .sheet(item:$reason){item in Pr147ReasonSheet(item:item)}
        .confirmationDialog("حذف الحساب نهائيًا؟",isPresented:Binding(get:{approving != nil},set:{if !$0{approving=nil}}),titleVisibility:.visible){
            Button("احذف الحساب",role:.destructive){if let id=approving{Task{await approve(id)}}}
            Button("إلغاء",role:.cancel){}
        }
    }
    private func load()async{
        loading=true;defer{loading=false}
        do{items=list((try await model.api("/staff/deletion147?status=\(status)") as? [String:Any])?["items"]);issue=nil}
        catch{if let message=stationReadFailure(error){issue=(error as? StationAPIError)?.errorDescription ?? message}}
    }
    private func approve(_ id:String)async{
        do{_=try await model.api("/staff/deletion147/\(id)/approve",method:"POST",body:[:]);approving=nil;await load()}
        catch{approving=nil;issue=pr147Message(error,"تعذّر الحذف")}
    }
}

private struct Pr147NoteTarget:Identifiable{let id=UUID();let entryID:Int?;let period:String}
@MainActor private struct Pr147NoteSheet:View{
    @ObservedObject var model:StationAppModel
    let target:Pr147NoteTarget
    let onDone:()->Void
    @Environment(\.dismiss) private var dismiss
    @State private var text=""
    @State private var working=false
    @State private var issue:String?
    var body:some View{
        NavigationStack{
            Form{
                Section("ملاحظتك على \(target.period)"){TextField("اكتب ملاحظتك (3 أحرف على الأقل)",text:$text,axis:.vertical).lineLimit(3...6)}
                if let issue{Section{Text(issue).foregroundStyle(.red)}}
            }
            .navigationTitle("ملاحظة للإدارة")
            .toolbar{
                ToolbarItem(placement:.cancellationAction){Button("إلغاء"){dismiss()}}
                ToolbarItem(placement:.confirmationAction){Button("إرسال"){Task{await send()}}.disabled(working)}
            }
        }
    }
    private func send()async{
        let value=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard value.count>=3 else{issue="اكتب ملاحظتك (3 أحرف على الأقل)";return}
        working=true;issue=nil;defer{working=false}
        var body:[String:Any]=["period":target.period,"message":value]
        if let id=target.entryID{body["entry_id"]=id}
        do{_=try await model.api("/customer/payroll142/me/notes",method:"POST",body:body);onDone();dismiss()}
        catch{issue=pr147Message(error,"تعذّر الإرسال")}
    }
}
// رابط «راتبي» بصفحة حسابي: بيظهر فقط إذا حسابك مربوط بكشف رواتب.
@MainActor private struct PayrollMeLink147:View{
    @ObservedObject var model:StationAppModel
    @State private var linked=false
    var body:some View{
        Group{
            if linked{NavigationLink{PayrollMe147(model:model)}label:{SportQuickLink(title:"حسابي · الراتب",detail:"رصيدك وحركاتك وملاحظاتك على الراتب",icon:"banknote")}.buttonStyle(.plain)}
        }
        .task{
            guard model.role=="customer" else{return}
            if let r=try? await model.api("/customer/payroll142/me") as? [String:Any]{linked=(r["linked"] as? Bool)==true}
        }
    }
}

// Navigation128 changes presentation only. All service contracts and authorization stay intact.
private enum NavigationArea128: String, CaseIterable, Identifiable {
    case operations, customers, finance, team, marketing, settings
    var id:String {rawValue}
    var title:String {
        switch self {
        case .operations:return "التشغيل والشواحن"
        case .customers:return "الزبائن والمركبات"
        case .finance:return "المالية والتحصيل"
        case .team:return "الفريق والصلاحيات"
        case .marketing:return "العروض والتواصل"
        case .settings:return "الإعدادات والسجلات"
        }
    }
    var detail:String {
        switch self {
        case .operations:return "الماكينات والأحمال والدور والحجوزات والصيانة"
        case .customers:return "الحسابات والمركبات والأساطيل والنقاط"
        case .finance:return "الجلسات والفواتير والأرصدة والشفتات والتعرفة"
        case .team:return "الموظفون وبطاقاتهم وحسابات الدخول والصلاحيات"
        case .marketing:return "العروض والمنتجات والكوبونات ورسائل الزبائن"
        case .settings:return "بيانات المحطة والحماية وسجل النشاط والتشخيص"
        }
    }
    var icon:String {
        switch self {
        case .operations:return "bolt.fill"
        case .customers:return "person.2.fill"
        case .finance:return "wallet.bifold.fill"
        case .team:return "person.badge.key.fill"
        case .marketing:return "gift.fill"
        case .settings:return "gearshape.fill"
        }
    }
}
private func navigationArea128(_ service:NativeService)->NavigationArea128 {
    let path=service.path
    if path.contains("password"){return .settings}
    if path=="/api/tariffs"{return .finance}
    if ["/api/chargers","/api/connectors","/api/live","/api/overview","/staff/dashboard"].contains(path){return .operations}
    if path.hasPrefix("/staff/accounts"){return .team}
    switch service.group {
    case "الماكينات والمنافذ","الأحمال والطوارئ","الصيانة والأعطال","الدور","الحجوزات":return .operations
    case "الحسابات وطلبات البيانات","السيارات والشواصي","الشركات والأساطيل":return .customers
    case "المحافظ والأرصدة","الجلسات والتقارير والفواتير":return .finance
    case "الموظفون والبطاقات والشفتات":
        if path.contains("shifts") || path.contains("handovers") || path.contains("statements") || path.contains("counter"){return .finance}
        if service.id=="staff19.start"{return .operations}
        return .team
    case "النقاط والعروض":return path.hasPrefix("/owner/points") || path=="/customer/points" || path.hasPrefix("/customer/points/") ? .customers : .marketing
    case "الإعلانات والخدمات":return .marketing
    default:return .settings
    }
}
@MainActor
private struct NavigationSection128:View {
    @ObservedObject var model:StationAppModel
    let section:NavigationArea128
    @State private var query=""
    @State private var expanded:Set<String>=[]
    private var services:[NativeService]{nativeServiceCatalog.filter{model.serviceVisible($0) && navigationArea128($0)==section}}
    private var visible:[NativeService]{services.filter{query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.group.localizedCaseInsensitiveContains(query)}}
    private var groups:[String]{serviceGroupOrder + Set(services.map(\.group)).subtracting(serviceGroupOrder).sorted()}
    var body:some View {
        ScreenBase(section.title){
            Text(section.detail).font(.caption).foregroundStyle(.secondary)
            TextField("بحث داخل القسم",text:$query).textFieldStyle(.roundedBorder)
            if query.isEmpty { shortcuts }
            ForEach(groups.filter{group in visible.contains{$0.group==group}},id:\.self){group in
                DisclosureGroup(group,isExpanded:Binding(get:{!query.isEmpty || expanded.contains(group)},set:{if $0 {expanded.insert(group)} else {expanded.remove(group)}})){
                    ForEach(visible.filter{$0.group==group && !$0.isWrite && !$0.file}){service in
                        NavigationLink{NativeServiceScreen(model:model,service:service)}label:{NativeServiceLink(service:service)}.buttonStyle(.plain)
                    }
                    let actions=visible.filter{$0.group==group && ($0.isWrite || $0.file)}
                    if !actions.isEmpty {
                        DisclosureGroup("الإضافة والتعديل والتصدير"){
                            ForEach(actions){service in NavigationLink{NativeServiceScreen(model:model,service:service)}label:{NativeServiceLink(service:service)}.buttonStyle(.plain)}
                        }
                    }
                }.padding(14).background(StationStyle.ink.opacity(0.035),in:RoundedRectangle(cornerRadius:16))
            }
            if !query.isEmpty && visible.isEmpty {Text("لا توجد نتيجة مطابقة").foregroundStyle(.secondary)}
        }
    }
    @ViewBuilder private var shortcuts:some View {
        if section == .operations {
            if ["owner","manager"].contains(model.role){
                NavigationLink{ChargerList(model:model)}label:{SportQuickLink(title:"مركز التشغيل",detail:"المنافذ والقراءات والتحكم بكل ماكينة",icon:"bolt.fill")}.buttonStyle(.plain)
                NavigationLink{ActiveCharging139(model:model)}label:{SportQuickLink(title:"متابعة السيارات",detail:"قراءات الشحن المباشر والإيقاف",icon:"bolt.car.fill")}.buttonStyle(.plain)
                NavigationLink{LoadControlView(model:model)}label:{SportQuickLink(title:"الأحمال",detail:"المراقبة وإعدادات توزيع الحمل",icon:"waveform.path.ecg")}.buttonStyle(.plain)
                NavigationLink{PolicyDashboard126(model:model)}label:{SportQuickLink(title:"حدود الجلسات والتنبيهات",detail:"الفئات والأمبير وسجل القرارات",icon:"slider.horizontal.3")}.buttonStyle(.plain)
                if model.isOwner {NavigationLink{OwnerMobileSettings113(model:model)}label:{SportQuickLink(title:"إعدادات الدور",detail:"مهلة تأكيد الحضور بعد النداء",icon:"timer")}.buttonStyle(.plain)}
            } else if model.role=="attendant" {
                NavigationLink{StaffQueue(model:model)}label:{SportQuickLink(title:"الدور",detail:"النداء والمتابعة",icon:"person.3.fill")}.buttonStyle(.plain)
            } else if model.isCustomer {
                NavigationLink{CustomerQueue(model:model)}label:{SportQuickLink(title:"دوري",detail:"السيارة والموصل وحالة الانتظار",icon:"person.3.fill")}.buttonStyle(.plain)
            }
        }
        if section == .customers {
            if ["owner","manager"].contains(model.role){
                NavigationLink{VehicleRegistry116(model:model)}label:{SportQuickLink(title:"المركبات",detail:"اللوحة والشصي وMAC والحساب المرتبط",icon:"car.2.fill")}.buttonStyle(.plain)
            }
            if model.role=="owner" {
                NavigationLink{PointsManager(model:model)}label:{SportQuickLink(title:"النقاط والمكافآت",detail:"أرصدة الزبائن وحركات النقاط",icon:"star.fill")}.buttonStyle(.plain)
            }
            if ["owner","manager"].contains(model.role) {
                NavigationLink{DeletionQueue147(model:model)}label:{SportQuickLink(title:"طلبات حذف الحسابات",detail:"موافقة أو رفض طلبات الزبائن",icon:"person.crop.circle.badge.minus")}.buttonStyle(.plain)
            }
            if model.isCustomer {
                NavigationLink{FleetInvoices120(model:model)}label:{SportQuickLink(title:"الشركة والأسطول",detail:"السيارات والجلسات والفواتير حسب صلاحيتك",icon:"building.2.fill")}.buttonStyle(.plain)
            }
        }
        if section == .finance {
            if ["owner","accountant"].contains(model.role){NavigationLink{PayrollHome147(model:model)}label:{SportQuickLink(title:"الرواتب",detail:"كشف الشهر والموظفين والحركات والطلبات",icon:"person.text.rectangle")}.buttonStyle(.plain)}
            if model.isOwner {NavigationLink{Cheques147(model:model)}label:{SportQuickLink(title:"الشيكات الصادرة",detail:"المستحق والمصروف والتالف حسب البنك · للمالك فقط",icon:"banknote")}.buttonStyle(.plain)}
            if ["owner","manager"].contains(model.role){
                NavigationLink{CreditDirectory135(model:model)}label:{SportQuickLink(title:"الشحن بالسالب",detail:"حد مستقل لكل زبون؛ التعديل للمالك فقط",icon:"creditcard")}.buttonStyle(.plain)
                NavigationLink{AccountantOverview135(model:model)}label:{SportQuickLink(title:"حسابات الموظفين والتسكيرات",detail:"آخر تسليم والمطلوب الحالي وتسكيرات الشفتات",icon:"person.text.rectangle")}.buttonStyle(.plain)
            }
            if ["owner","manager"].contains(model.role){NavigationLink{SessionList(model:model)}label:{SportQuickLink(title:"الجلسات والفواتير",detail:"بحث وتفاصيل الجلسات",icon:"doc.text.fill")}.buttonStyle(.plain)}
            if model.isCustomer {
                NavigationLink{CustomerWallet113(model:model)}label:{SportQuickLink(title:"المحفظة",detail:"الرصيد وشحناته وحركاته",icon:"wallet.bifold.fill")}.buttonStyle(.plain)
                NavigationLink{CustomerSessionHistory113(model:model)}label:{SportQuickLink(title:"كشف حسابي",detail:"الفواتير والفترة والتصدير",icon:"doc.text.fill")}.buttonStyle(.plain)
            } else if ["attendant","accountant"].contains(model.role){NavigationLink{StaffShift(model:model)}label:{SportQuickLink(title:"حسابي والشفتات",detail:"الذمة والتسليمات والشفتات",icon:"clock.fill")}.buttonStyle(.plain)}
        }
        if section == .team && ["owner","manager"].contains(model.role){NavigationLink{AccountsDirectory(model:model)}label:{SportQuickLink(title:"حسابات الدخول والصلاحيات",detail:"الأدوار وحالة تفعيل الحساب",icon:"person.badge.key.fill")}.buttonStyle(.plain)}
        if section == .marketing {
            if ["owner","manager","attendant"].contains(model.role){
                NavigationLink{StaffMobileRequests113(model:model)}label:{SportQuickLink(title:"طلبات الزبائن والدعم",detail:"المساعدة والتقييمات والردود",icon:"bubble.left.and.bubble.right")}.buttonStyle(.plain)
                NavigationLink{StaffCoupon113(model:model)}label:{SportQuickLink(title:"الكوبونات",detail:"الفحص والتسليم والسجل",icon:"qrcode.viewfinder")}.buttonStyle(.plain)
            } else if model.isCustomer {
                NavigationLink{CustomerServices113(model:model)}label:{SportQuickLink(title:"خدمات المحطة",detail:"العروض والكوبونات والمساعدة",icon:"gift.fill")}.buttonStyle(.plain)
            }
        }
        if section == .settings {
            NavigationLink{StationSecurity113(model:model)}label:{SportQuickLink(title:"حماية الحساب",detail:"بصمة الوجه وإعدادات الحماية",icon:"faceid")}.buttonStyle(.plain)
            NavigationLink{StationNoticeSettings(model:model)}label:{SportQuickLink(title:"إعدادات الإشعارات",detail:"تفضيلات التنبيهات",icon:"bell.badge")}.buttonStyle(.plain)
            NavigationLink{StationDiagnosticsView114()}label:{SportQuickLink(title:"سجل الأخطاء والتشخيص",detail:"مراجعة ومشاركة سجل التطبيق",icon:"stethoscope")}.buttonStyle(.plain)
            if ["owner","manager"].contains(model.role){NavigationLink{NativeAuditScreen(model:model)}label:{SportQuickLink(title:"سجل النشاط",detail:"الإجراءات المسجلة بالنظام",icon:"clock.arrow.circlepath")}.buttonStyle(.plain)}
        }
    }
}
@MainActor
private struct CustomerBenefits128:View {
    @ObservedObject var model:StationAppModel
    var body:some View {
        ScreenBase("النقاط والمكافآت"){
            let available=model.points["available"]
            HeroBanner(title:"نقاط المكافآت",value:decimal(available,digits:2),detail:"الرصيد حسب سياسة المكافآت",icon:"star.fill")
            NavigationLink{CustomerPoints(model:model)}label:{SportQuickLink(title:"النقاط وسجل الحركات",detail:"رصيدك وطلبات استبدال المكافآت",icon:"star.circle.fill")}.buttonStyle(.plain)
            NavigationLink{CustomerCoupons113(model:model)}label:{SportQuickLink(title:"كوبوناتي",detail:"الكوبونات المتاحة وسجل استخدامها",icon:"ticket.fill")}.buttonStyle(.plain)
            NavigationLink{NativeServiceGroup(model:model,group:"النقاط والعروض")}label:{SportQuickLink(title:"العروض",detail:"الشروط والعروض المتاحة لحسابك",icon:"gift.fill")}.buttonStyle(.plain)
        }
    }
}


