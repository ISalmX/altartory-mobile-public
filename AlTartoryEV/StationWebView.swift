#if LEGACY_WEB_WRAPPER
// Archived web wrapper. The native application does not compile or initialize this implementation.
import SwiftUI
import WebKit
import Combine

@MainActor
final class StationWebModel: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    @Published var loading = false
    @Published var progress = 0.0
    @Published var canGoBack = false
    @Published var error: String?
    @Published var downloadURL: URL?
    private(set) var webView: WKWebView!
    private var progressObservation: NSKeyValueObservation?
    private var destinations: [ObjectIdentifier: URL] = [:]
    private var started = false

    override init() {
        super.init()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default() // HttpOnly cookies stay inside WebKit.
        config.limitsNavigationsToAppBoundDomains = true
        config.allowsInlineMediaPlayback = true
        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.keyboardDismissMode = .interactive
        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
            let value = view.estimatedProgress
            DispatchQueue.main.async { self?.progress = value }
        }
    }

    func startIfNeeded() { if !started { started = true; load(AppLinks.home) } }
    func load(_ url: URL) {
        guard AppLinks.isInternal(url) else { return }
        error = nil
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        // Keep the website in the same language as the app (the site reads this cookie).
        if let host = url.host, let cookie = HTTPCookie(properties: [.domain: host, .path: "/", .name: "lang147", .value: StationLang.isEn ? "en" : "ar", .secure: "TRUE", .expires: Date().addingTimeInterval(31_536_000)]) {
            webView.configuration.websiteDataStore.httpCookieStore.setCookie(cookie) { [weak self] in self?.webView.load(request) }
        } else {
            webView.load(request)
        }
    }
    func reload() {
        error = nil
        // A reload can resubmit POST documents. The station uses GET pages + fetch writes;
        // load the current GET URL explicitly, never repeat a charging fetch.
        load(webView.url.flatMap { AppLinks.isInternal($0) ? $0 : nil } ?? AppLinks.home)
    }
    func goBack() { if webView.canGoBack { webView.goBack() } }
    func stopCapture() {
        guard let url = webView.url, AppLinks.isInternal(url) else { return }
        webView.evaluateJavaScript("document.querySelectorAll('video').forEach(v => { if(v.srcObject) v.srcObject.getTracks().forEach(t => t.stop()); });", completionHandler: nil)
    }

    enum ScanError: LocalizedError {
        case invalid, login, server(String)
        var errorDescription: String? {
            switch self {
            case .invalid: return "الرمز ليس رمز منفذ صالحًا لمحطة الترتوري."
            case .login: return "سجّل الدخول إلى حساب الزبون أولًا، ثم امسح الرمز من جديد."
            case .server(let text): return text
            }
        }
    }

    func resolveCode(_ code: String, completion: @escaping (Result<Void, Error>) -> Void) {
        guard AppLinks.isStationCode(code) else { completion(.failure(ScanError.invalid)); return }
        guard let current = webView.url, AppLinks.isInternal(current), !loading else { completion(.failure(ScanError.login)); return }
        // JSON serialization prevents scanned text from becoming executable JavaScript.
        guard let data = try? JSONSerialization.data(withJSONObject: ["code": code.trimmingCharacters(in: .whitespacesAndNewlines)]),
              let body = String(data: data, encoding: .utf8) else { completion(.failure(ScanError.invalid)); return }
        let script = """
        return await (async () => {
          const r = await fetch('/customer/qr-scan', {method:'POST', credentials:'same-origin',
            headers:{'Content-Type':'application/json','X-EV-Request':'dashboard'}, body:JSON.stringify(\(body))});
          const data = await r.json();
          if(!r.ok) return {ok:false, status:r.status, message:typeof data.detail==='string'?data.detail:'تعذّر التحقق من الرمز'};
          return {ok:true, token:data.token};
        })();
        """
        webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .failure: completion(.failure(ScanError.server("تعذّر قراءة المنفذ؛ تحقق من الإنترنت وحاول بعد تسجيل الدخول.")))
                case .success(let raw):
                    guard let value = raw as? [String: Any], value["ok"] as? Bool == true,
                          let token = value["token"] as? String, UUID(uuidString: token) != nil else {
                        let value = raw as? [String: Any]
                        if value?["status"] as? Int == 401 { completion(.failure(ScanError.login)) }
                        else { completion(.failure(ScanError.server(value?["message"] as? String ?? "تعذّر قراءة المنفذ"))) }
                        return
                    }
                    // Select only; the existing portal asks for the vehicle + explicit start consent.
                    self?.load(URL(string: "https://manage.altartoryev.com/#charge=\(token)")!)
                    completion(.success(()))
                }
            }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else { decisionHandler(.cancel); return }
        if navigationAction.shouldPerformDownload, AppLinks.isTrustedDownload(url) {
            decisionHandler(.download); return
        }
        if AppLinks.isInternal(url) {
            if navigationAction.targetFrame == nil { load(url); decisionHandler(.cancel) }
            else { decisionHandler(navigationAction.shouldPerformDownload ? .download : .allow) }
            return
        }
        if navigationAction.navigationType == .linkActivated, AppLinks.isExternalLink(url) {
            UIApplication.shared.open(url) // No automatic external redirects and no credential forwarding.
        }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        guard let url = navigationResponse.response.url, AppLinks.isTrustedDownload(url) else { decisionHandler(.cancel); return }
        if let http = navigationResponse.response as? HTTPURLResponse, http.statusCode >= 500 {
            error = "الخدمة غير متاحة مؤقتًا. انتظر قليلًا ثم أعد المحاولة."
        }
        decisionHandler(navigationResponse.canShowMIMEType ? .allow : .download)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loading = true; progress = 0; error = nil
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loading = false; canGoBack = webView.canGoBack }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { fail(error) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { fail(error) }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loading = false; error = "توقف عرض الصفحة. حدّثها ثم تحقق من حالة جلسة الشحن؛ لا تعِد إرسال أمر تشغيل تلقائيًا."
    }
    private func fail(_ underlying: Error) {
        if (underlying as NSError).code == NSURLErrorCancelled { return }
        loading = false
        error = "تعذّر الاتصال بالمحطة. تحقق من الإنترنت ثم أعد تحميل الصفحة."
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(origin.protocol == "https" && origin.host == AppLinks.host && frame.isMainFrame && type == .camera ? .prompt : .deny)
    }

    private func presenter() -> UIViewController? {
        var controller = webView.window?.rootViewController
        while let presented = controller?.presentedViewController { controller = presented }
        return controller
    }
    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        guard let controller = presenter() else { completionHandler(); return }
        let alert = UIAlertController(title: "الترتوري", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "حسنًا", style: .default) { _ in completionHandler() })
        controller.present(alert, animated: true)
    }
    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        guard let controller = presenter() else { completionHandler(false); return }
        let alert = UIAlertController(title: "تأكيد الإجراء", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "إلغاء", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "تأكيد", style: .default) { _ in completionHandler(true) })
        controller.present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self; loading = false }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self; loading = false }
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        guard let url = response.url, AppLinks.isTrustedDownload(url) else { completionHandler(nil); return }
        let name = String((suggestedFilename as NSString).lastPathComponent.prefix(100))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "-" + (name.isEmpty ? "export" : name))
        destinations[ObjectIdentifier(download)] = file
        completionHandler(file)
    }
    func downloadDidFinish(_ download: WKDownload) {
        downloadURL = destinations.removeValue(forKey: ObjectIdentifier(download))
    }
    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        if let file = destinations.removeValue(forKey: ObjectIdentifier(download)) { try? FileManager.default.removeItem(at: file) }
        self.error = "تعذّر تنزيل الملف. يمكنك إعادة طلب التصدير من حسابك."
    }
    func clearDownload() {
        if let file = downloadURL { try? FileManager.default.removeItem(at: file) }
        downloadURL = nil
    }
}

struct StationWebView: UIViewRepresentable {
    @ObservedObject var model: StationWebModel
    func makeUIView(context: Context) -> WKWebView { model.webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct FileShareView: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [file], applicationActivities: nil) }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

#endif
