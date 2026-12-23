import AVFoundation
import SwiftUI
import UIKit

struct PairScanView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var onClose: (() -> Void)? = nil
    var onPaired: (() -> Void)? = nil
    var showsClose: Bool = true

    @State private var started = false
    @State private var locked = false
    @State private var pairing = false
    @State private var rescan = 0
    @State private var message = "Point the camera at the code in OpenPointer Companion."
    @State private var denied = false

    var body: some View {
        ZStack {
            if denied {
                VStack(spacing: 16) {
                    Text("Allow camera access to scan the pairing code.")
                        .font(ThemeFont.body(16))
                        .foregroundStyle(Theme.text)
                        .multilineTextAlignment(.center)
                    Button("Open Settings") {
                        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                        UIApplication.shared.open(url)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                }
                .padding(28)
            } else {
                PairScanner(active: started, rescan: rescan) { value in
                    guard !locked else { return }
                    guard let ticket = PairingTicket.parse(value) else {
                        message = "That is not an OpenPointer pairing code."
                        return
                    }
                    locked = true
                    pairing = true
                    message = "Connecting…"
                    Haptics.tick()
                    model.connection.connect(ticket: ticket)
                }
                .ignoresSafeArea()
            }

            if !denied {
                VStack {
                    Spacer()
                    VStack(alignment: .leading, spacing: 8) {
                        Text(message)
                            .font(ThemeFont.body(15))
                            .foregroundStyle(Theme.text)
                        if let error = model.connection.lastError, !error.isEmpty {
                            Text(error)
                                .font(ThemeFont.body(13))
                                .foregroundStyle(Theme.mic)
                        }
                        if !locked, model.connection.lastError != nil {
                            Button("Scan again") {
                                model.connection.clearError()
                                rescan += 1
                                message = "Point the camera at the code in OpenPointer Companion."
                            }
                            .font(ThemeFont.body(15))
                            .foregroundStyle(Theme.accent)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassPlate(radius: 18)
                    .padding(16)
                }
            }
        }
        .background(Theme.background)
        .navigationTitle("Scan to pair")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            if showsClose {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { close() }
                }
            }
        }
        .onAppear {
            if model.connection.pairConnectCompleted {
                finishPairing()
                return
            }
            model.connection.beginPairScan()
            model.connection.clearError()
            let status = AVCaptureDevice.authorizationStatus(for: .video)
            denied = status == .denied || status == .restricted
            if status == .notDetermined {
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    DispatchQueue.main.async {
                        denied = !granted
                        started = granted
                    }
                }
            } else {
                started = !denied
            }
        }
        .onDisappear {
            model.refreshInput()
        }
        .onChange(of: model.connection.pairConnectCompleted) { _, completed in
            guard completed else { return }
            finishPairing()
        }
        .onChange(of: model.connection.state) { _, state in
            switch state {
            case .connected:
                guard pairing || model.connection.pairConnectCompleted else { return }
                finishPairing()
            case .disconnected, .reconnecting:
                guard locked else { return }
                locked = false
                pairing = false
                message = "Point the camera at the code in OpenPointer Companion."
            default:
                break
            }
        }
    }

    private func finishPairing() {
        if let onPaired {
            onPaired()
        } else {
            close()
        }
    }

    private func close() {
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
    }
}

private struct PairScanner: UIViewRepresentable {
    var active: Bool
    var rescan: Int
    var onCode: (String) -> Void

    func makeUIView(context: Context) -> PairPreview {
        let view = PairPreview()
        view.onCode = onCode
        return view
    }

    func updateUIView(_ uiView: PairPreview, context: Context) {
        uiView.onCode = onCode
        if uiView.acceptedRescan != rescan {
            uiView.acceptedRescan = rescan
            uiView.allowSameCodeAgain()
        }
        if active {
            uiView.start()
        } else {
            uiView.stop()
        }
    }

    static func dismantleUIView(_ uiView: PairPreview, coordinator: ()) {
        uiView.stop()
    }
}

private final class PairPreview: UIView, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: (String) -> Void = { _ in }
    var acceptedRescan = 0

    private let session = AVCaptureSession()
    private let preview = AVCaptureVideoPreviewLayer()
    private let queue = DispatchQueue(label: "openpointer.pair.scan")
    private var seen: String?
    private var running = false
    private var starting = false
    private var startCycles = 0
    private var generation = 0
    private var coordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        preview.videoGravity = .resizeAspectFill
        layer.addSublayer(preview)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        preview.frame = bounds
        applyRotation()
    }

    deinit {
        let session = session
        queue.async {
            if session.isRunning {
                session.stopRunning()
            }
            session.beginConfiguration()
            for input in session.inputs { session.removeInput(input) }
            for output in session.outputs { session.removeOutput(output) }
            session.commitConfiguration()
        }
    }

    func start() {
        queue.async { [weak self] in
            guard let self, !self.running, !self.starting else { return }
            self.starting = true
            self.configure(attempt: 0, token: self.generation)
        }
    }

    func allowSameCodeAgain() {
        queue.async { [weak self] in
            self?.seen = nil
        }
    }

    func stop() {
        let session = session
        queue.async { [weak self] in
            guard let self else {
                if session.isRunning {
                    session.stopRunning()
                }
                return
            }
            self.generation += 1
            self.starting = false
            self.running = false
            self.releaseSession()
        }
    }

    private func releaseSession() {
        if session.isRunning {
            session.stopRunning()
        }
        session.beginConfiguration()
        for input in session.inputs { session.removeInput(input) }
        for output in session.outputs { session.removeOutput(output) }
        session.commitConfiguration()
        DispatchQueue.main.async { [weak self] in
            self?.preview.session = nil
            self?.coordinator = nil
            self?.rotationObservation = nil
        }
    }

    private func configure(attempt: Int, token: Int) {
        guard starting, !running, token == generation else { return }
        session.beginConfiguration()
        session.sessionPreset = .high
        for input in session.inputs { session.removeInput(input) }
        for output in session.outputs { session.removeOutput(output) }

        guard starting,
              token == generation,
              let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input)
        else {
            session.commitConfiguration()
            retry(attempt: attempt, token: token)
            return
        }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            starting = false
            return
        }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: queue)
        session.commitConfiguration()
        guard starting, token == generation else {
            releaseSession()
            return
        }
        if !enableQR(output) {
            session.startRunning()
            if !enableQR(output) {
                session.stopRunning()
                retry(attempt: attempt, token: token)
                return
            }
        }
        if !session.isRunning {
            session.startRunning()
        }
        guard starting, token == generation else {
            releaseSession()
            starting = false
            running = false
            return
        }
        running = true
        startCycles = 0
        let camera = device
        DispatchQueue.main.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.preview.session = self.session
            self.installCoordinator(camera)
        }
    }

    private func retry(attempt: Int, token: Int) {
        guard starting, token == generation else { return }
        if attempt < 8 {
            queue.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.configure(attempt: attempt + 1, token: token)
            }
            return
        }
        starting = false
        guard startCycles < 4 else { return }
        startCycles += 1
        queue.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.start()
        }
    }

    private func enableQR(_ output: AVCaptureMetadataOutput) -> Bool {
        guard output.availableMetadataObjectTypes.contains(.qr) else { return false }
        output.metadataObjectTypes = [.qr]
        return true
    }

    private func installCoordinator(_ device: AVCaptureDevice) {
        if coordinator == nil {
            let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview)
            self.coordinator = coordinator
            rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async {
                    self?.applyRotation()
                }
            }
        }
        applyRotation()
    }

    private func applyRotation() {
        guard window != nil, let coordinator, let connection = preview.connection else { return }
        let angle = coordinator.videoRotationAngleForHorizonLevelPreview
        guard connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard let code = metadataObjects.compactMap({ $0 as? AVMetadataMachineReadableCodeObject }).first?.stringValue,
              code != seen
        else { return }
        seen = code
        DispatchQueue.main.async { [weak self] in
            self?.onCode(code)
        }
    }
}
