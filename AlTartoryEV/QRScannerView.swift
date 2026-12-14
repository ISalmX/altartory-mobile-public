import SwiftUI
import AVFoundation
import UIKit

struct QRScannerView: View {
    let onCode: (String) -> Void
    let onCancel: () -> Void
    @State private var error: String?
    @Environment(\.scenePhase) private var phase
    var body: some View {
        NavigationStack {
            ZStack {
                ScannerCamera(onCode: onCode, onError: { error = $0 })
                    .ignoresSafeArea(edges: .bottom)
                VStack {
                    Text("وجّه الكاميرا إلى QR الموجود على فرد الشحن")
                        .font(.headline).multilineTextAlignment(.center).padding(16)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    Spacer()
                    if let error = error {
                        VStack(spacing: 12) {
                            Text(error).multilineTextAlignment(.center)
                            Button("فتح إعدادات الكاميرا") {
                                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                            }.buttonStyle(.borderedProminent)
                        }.padding(20).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                    }
                    Text("المسح لا يبدأ الشحن. اختر السيارة ووافق على التشغيل داخل حسابك.")
                        .font(.footnote).multilineTextAlignment(.center).padding(15)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                }.padding(20)
            }.navigationTitle("مسح رمز الشاحن")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("إغلاق", action: onCancel) } }
        }.environment(\.layoutDirection, StationLang.direction)
            .onChange(of: phase) { value in if value != .active { onCancel() } }
    }
}

struct ScannerCamera: UIViewControllerRepresentable {
    let onCode: (String) -> Void
    let onError: (String) -> Void
    func makeUIViewController(context: Context) -> ScannerController {
        ScannerController(onCode: onCode, onError: onError)
    }
    func updateUIViewController(_ uiViewController: ScannerController, context: Context) {}
    static func dismantleUIViewController(_ uiViewController: ScannerController, coordinator: ()) {
        uiViewController.stop()
    }
}

final class ScannerController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.altartoryev.camera")
    private let onCode: (String) -> Void
    private let onError: (String) -> Void
    private var preview: AVCaptureVideoPreviewLayer?
    private var scanned = false
    private var visible = false
    private var configured = false

    init(onCode: @escaping (String) -> Void, onError: @escaping (String) -> Void) {
        self.onCode = onCode; self.onError = onError
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("Use the programmatic scanner initializer") }
    override func viewDidLoad() {
        super.viewDidLoad(); view.backgroundColor = .black
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(preview); self.preview = preview
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated); visible = true
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self = self, self.visible else { return }
                    if granted { self.configureAndStart() } else { self.onError("اسمح باستخدام الكاميرا لمسح QR، أو استخدم المسح داخل صفحة حسابك.") }
                }
            }
        default: onError("صلاحية الكاميرا غير متاحة. افتح إعدادات التطبيق واسمح بالكاميرا.")
        }
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews(); preview?.frame = view.bounds
        if let connection = preview?.connection, connection.isVideoOrientationSupported {
            switch view.window?.windowScene?.interfaceOrientation {
            case .landscapeLeft: connection.videoOrientation = .landscapeLeft
            case .landscapeRight: connection.videoOrientation = .landscapeRight
            case .portraitUpsideDown: connection.videoOrientation = .portraitUpsideDown
            default: connection.videoOrientation = .portrait
            }
        }
    }
    override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); stop() }
    func stop() {
        visible = false
        sessionQueue.async { [weak self] in if let self = self, self.session.isRunning { self.session.stopRunning() } }
    }
    private func configureAndStart() {
        // Session configuration and startRunning must not block the main UI thread.
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            do {
                if !self.configured {
                    guard let device = AVCaptureDevice.default(for: .video) else { throw CameraError.unavailable }
                    let input = try AVCaptureDeviceInput(device: device)
                    let output = AVCaptureMetadataOutput()
                    self.session.beginConfiguration()
                    guard self.session.canAddInput(input), self.session.canAddOutput(output) else {
                        self.session.commitConfiguration(); throw CameraError.unavailable
                    }
                    self.session.addInput(input); self.session.addOutput(output)
                    output.setMetadataObjectsDelegate(self, queue: .main)
                    output.metadataObjectTypes = [.qr]
                    self.session.commitConfiguration(); self.configured = true
                }
                if !self.session.isRunning { self.session.startRunning() }
            } catch {
                DispatchQueue.main.async { self.onError("تعذّر تشغيل الكاميرا. جرّب على آيفون حقيقي وراجع صلاحية الكاميرا.") }
            }
        }
    }
    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard visible, !scanned,
              let code = (metadataObjects.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
        scanned = true; stop(); onCode(code)
    }
    private enum CameraError: Error { case unavailable }
}
