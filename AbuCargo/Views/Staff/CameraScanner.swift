import AudioToolbox
import AVFoundation
import SwiftUI

/// Line shown over the camera after each scan.
struct ScanFeedback {
    let text: String
    let color: Color
}

/// Phone camera barcode / QR scanner (full screen).
///
/// * `onCode` returns feedback → the camera stays open for the next parcel.
/// * `onCode` returns nil → the camera closes after the first code.
struct CameraScannerView: View {
    let title: String
    let onCode: @MainActor (String) async -> ScanFeedback?

    @Environment(\.dismiss) private var dismiss
    @StateObject private var camera = CameraModel()
    @State private var last: ScanFeedback?
    @State private var count = 0
    @State private var busy = false
    @State private var recent: [String: Date] = [:]

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if camera.failed {
                VStack(spacing: 16) {
                    Image(systemName: "camera.fill").font(.system(size: 44))
                    Text(tr("cam_error")).multilineTextAlignment(.center)
                    Button(tr("s_settings")) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .foregroundStyle(.white)
                .padding(24)
            } else {
                CameraPreview(session: camera.session).ignoresSafeArea()
                RoundedRectangle(cornerRadius: 16).stroke(Color.white, lineWidth: 3).frame(width: 280, height: 180)
            }
            VStack {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.title2).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(tr("cancel"))
                    Spacer()
                    Text(count > 0 ? "\(title) · \(count)" : title).font(.headline)
                    Spacer()
                    Button { camera.toggleTorch() } label: {
                        Image(systemName: "flashlight.on.fill").font(.title2).frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(tr("cam_torch"))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 8)
                .background(Color.black.opacity(0.45))
                Spacer()
                if busy { ProgressView().tint(.white).padding(8) }
                if let last {
                    Text(last.text)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(last.color, in: RoundedRectangle(cornerRadius: 14))
                        .padding(16)
                } else if !camera.failed {
                    Text(tr("cam_hint")).foregroundStyle(.white).multilineTextAlignment(.center).padding(24)
                }
            }
        }
        .onAppear {
            camera.onCode = { code in found(code) }
            camera.start()
        }
        .onDisappear { camera.stop() }
    }

    @MainActor private func found(_ raw: String) {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !code.isEmpty else { return }
        // the camera sees the same label many times per second: ignore repeats for 4 s
        let now = Date()
        if let seen = recent[code], now.timeIntervalSince(seen) < 4 { return }
        recent[code] = now
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        AudioServicesPlaySystemSound(1057)
        busy = true
        Task { @MainActor in
            let feedback = await onCode(code)
            busy = false
            if let feedback {
                last = feedback
                count += 1
            } else {
                dismiss()
            }
        }
    }
}

/// Camera session that reports barcodes and QR codes.
final class CameraModel: NSObject, ObservableObject, AVCaptureMetadataOutputObjectsDelegate {
    @Published private(set) var failed = false
    let session = AVCaptureSession()
    var onCode: (@MainActor (String) -> Void)?

    private let queue = DispatchQueue(label: "kz.abucargo.camera")
    private var device: AVCaptureDevice?

    private static let codeTypes: [AVMetadataObject.ObjectType] = [
        .qr, .code128, .code39, .code93, .ean13, .ean8, .upce, .interleaved2of5, .itf14, .dataMatrix, .pdf417,
    ]

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            guard let self else { return }
            self.queue.async {
                let ok = granted && self.configure()
                if ok && !self.session.isRunning { self.session.startRunning() }
                DispatchQueue.main.async { self.failed = !ok }
            }
        }
    }

    func stop() {
        queue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
    }

    private func configure() -> Bool {
        if !session.inputs.isEmpty { return true }
        guard let camera = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: camera) else { return false }
        let output = AVCaptureMetadataOutput()
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input), session.canAddOutput(output) else { return false }
        session.addInput(input)
        session.addOutput(output)
        if session.canSetSessionPreset(.hd1920x1080) { session.sessionPreset = .hd1920x1080 }
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = CameraModel.codeTypes.filter { output.availableMetadataObjectTypes.contains($0) }
        device = camera
        return true
    }

    func toggleTorch() {
        queue.async { [weak self] in
            guard let d = self?.device, d.hasTorch, (try? d.lockForConfiguration()) != nil else { return }
            d.torchMode = d.torchMode == .on ? .off : .on
            d.unlockForConfiguration()
        }
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        let codes = metadataObjects.compactMap { ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }
        guard let code = codes.first(where: { !$0.isEmpty }), let onCode else { return }
        Task { @MainActor in onCode(code) }
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {}
}
