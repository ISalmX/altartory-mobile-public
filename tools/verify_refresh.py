"""Exercise production refresh/error code with an in-memory transport only."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[1]
s=(root/'AlTartoryEV/MainView.swift').read_text()
code=s[s.index('private enum StationAPIError:'):s.index('private enum StationStyle')]
start=code.index('    func api(');end=code.index('    func resume()',start)
code=code[:start]+'''    func api(_ path:String, method:String="GET", body:[String:Any]?=nil) async throws -> Any {
        try await TestTransport.shared.request(path,method:method)
    }
'''+code[end:]
a=code.index('    func serviceVisible(');b=code.index('    @Published var restoringSession',a)
code=code[:a]+'''    var privacyLocked=false
    var unlockIssue:String?
    var biometricEnabled:Bool { false }
    func unlockAccount() async { privacyLocked=false }
    func syncLiveActivities113() async { await TestTransport.shared.liveSync() }
    func endLiveActivities113() async {}
'''+code[b:]
code=code.replace('        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()','').replace('        UNUserNotificationCenter.current().removeAllDeliveredNotifications()','')
code=code.replace('    private let base =', '    func processNoticeSignals(_ value:[Int]) {}\n    func collectNoticeSignals() -> [Int] { [] }\n    private let base =')
code='struct StationNotice {}\n'+code
code=code.replace('private ','').replace(': ObservableObject','').replace('@Published ','')
helpers=s[s.index('private let machineNames'):s.index('private func statusLabel(')].replace('private ','')
fixture='''
@MainActor
final class TestTransport {
    static let shared=TestTransport()
    var failurePath:String?
    var failure:Error=URLError(.cancelled)
    var calls:[String:Int]=[:]
    var marker="fresh"
    var pauseLive=false
    var pendingLive:CheckedContinuation<Void,Never>?
    func liveSync() async {if pauseLive {await withCheckedContinuation {pendingLive=$0}}}
    func releaseLive(){let c=pendingLive;pendingLive=nil;c?.resume()}
    var pause=false
    var pending:CheckedContinuation<Void,Never>?
    func reset() { failurePath=nil; failure=URLError(.cancelled); calls=[:]; marker="fresh"; pause=false; pending=nil;pauseLive=false;pendingLive=nil }
    func request(_ path:String,method:String) async throws -> Any {
        if method != "GET" { precondition(path == "/auth/logout"); return [String:Any]() }
        try Task.checkCancellation()
        calls[path,default:0] += 1
        if pause && path == "/customer/portal" { await withCheckedContinuation { pending=$0 } }
        if path == failurePath { throw failure }
        try Task.checkCancellation()
        return ["marker":marker]
    }
    func release() { pending?.resume(); pending=nil }
}
@main
struct Checks {
    @MainActor static func main() async throws {
        assert(stationReadFailure(URLError(.cancelled)) == nil)
        assert(stationReadFailure(CancellationError()) == nil)
        assert(stationReadFailure(NSError(domain:NSURLErrorDomain,code:NSURLErrorCancelled)) == nil)
        assert(stationReadFailure(URLError(.notConnectedToInternet)) != nil)
        assert(stationReadFailure(StationAPIError.http(403,"ممنوع")) == "ممنوع")
        assert(stationWriteFailure(URLError(.cancelled)).contains("قد يكون الطلب وصل"))
        let transport=TestTransport.shared
        let model=StationAppModel()
        model.person=["role":"customer"]
        model.portal=["marker":"old"];model.points=["marker":"old-points"]
        let errors:[Error]=[URLError(.cancelled),CancellationError()]
        for error in errors {
            transport.reset();transport.failurePath="/customer/mobile/queue";transport.failure=error
            await model.refresh()
            assert(model.portal["marker"] as? String == "old", "A cancelled snapshot cannot partially publish")
            assert(model.message == nil && model.refreshIssue == nil && !model.isRefreshing)
        }
        transport.reset();model.message="تم إرسال الأمر"
        await model.refresh()
        assert(model.portal["marker"] as? String == "fresh")
        assert(model.message == "تم إرسال الأمر", "A read must not erase an action confirmation")
        assert(model.lastRefreshed != nil)
        let timestamp=model.lastRefreshed
        model.message=nil
        transport.reset();transport.marker="unpublished";transport.failurePath="/customer/portal";transport.failure=URLError(.notConnectedToInternet)
        await model.refresh()
        assert(model.portal["marker"] as? String == "fresh")
        assert(model.refreshIssue != nil && model.message == nil)
        assert(model.lastRefreshed == timestamp)
        transport.reset();transport.marker="partial";transport.failurePath="/customer/points";transport.failure=URLError(.timedOut)
        await model.refresh()
        assert(model.portal["marker"] as? String == "partial")
        assert(model.points["marker"] as? String == "fresh", "Optional failures retain the last successful section")
        assert(model.refreshIssue != nil && model.lastRefreshed == timestamp)
        transport.reset();transport.pause=true
        let first=Task { await model.refresh() }
        while transport.pending == nil { await Task.yield() }
        let second=Task { await model.refresh() }
        for _ in 0..<20 { await Task.yield() }
        first.cancel() // Simulate SwiftUI cancelling the disappearing view task.
        transport.release()
        await first.value;await second.value
        assert(transport.calls["/customer/portal"] == 1, "Overlapping readers share one refresh")
        assert(model.portal["marker"] as? String == "fresh")
        assert(model.refreshIssue == nil && model.message == nil && !model.isRefreshing)
        transport.reset();transport.pause=true
        let beforeWrite=Task { await model.refresh() }
        while transport.pending == nil { await Task.yield() }
        transport.pause=false;transport.marker="after-write"
        await model.refreshAfterWrite()
        assert(model.portal["marker"] as? String == "after-write")
        transport.release();await beforeWrite.value
        assert(model.portal["marker"] as? String == "after-write", "A superseded pre-write read cannot overwrite fresh balances")
        assert(transport.calls["/customer/portal"] == 2)
        transport.reset();transport.pause=true
        let beforeLogout=Task { await model.refresh() }
        while transport.pending == nil { await Task.yield() }
        await model.signOut()
        transport.release();await beforeLogout.value
        assert(model.person == nil && model.portal.isEmpty && model.points.isEmpty)
        assert(model.lastRefreshed == nil && model.message == nil && !model.isRefreshing)
        model.person=["id":53,"role":"customer"];transport.reset();transport.pauseLive=true
        let liveLogout=Task{await model.refresh()}
        while transport.pendingLive == nil {await Task.yield()}
        let cookie=HTTPCookie(properties:[.domain:"manage.altartoryev.com",.path:"/",.name:"ev_customer",.value:"isolated-test-cookie"])!
        HTTPCookieStorage.shared.setCookie(cookie)
        await model.signOut();transport.releaseLive();await liveLogout.value
        assert(!(HTTPCookieStorage.shared.cookies(for:URL(string:"https://manage.altartoryev.com")!) ?? []).contains(where:{$0.name=="ev_customer"}),"Local sign-out must clear the account cookie")
        assert(model.person == nil && model.portal.isEmpty && model.lastRefreshed == nil,"A late activity update cannot republish logout state")
        print("PASS: typed cancellation, preserved snapshots, inline offline errors, optional reads, shared refresh, cancelled caller and sign-out race")
    }
}
'''
with tempfile.TemporaryDirectory() as tmp:
 p=Path(tmp)/'refresh.swift';binary=Path(tmp)/'refresh-tests'
 p.write_text('import Foundation\n'+code+helpers+fixture)
 subprocess.run(['xcrun','swiftc','-parse-as-library',str(p),'-o',str(binary)],check=True)
 subprocess.run([str(binary)],check=True,timeout=20)
