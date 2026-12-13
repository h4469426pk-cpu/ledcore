import AVFoundation
import SwiftUI

/// Couleur visée au centre de l'image de la caméra arrière, en une ou plusieurs mesures.
/// Après la première, la balance des blancs est figée : les mesures suivantes se comparent à elle.
struct CameraColorPicker: View {
    let title: String
    /// Une consigne par mesure.
    let steps: [String]
    let done: ([RGBColor]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var sampler = CameraSampler()
    @State private var taken: [RGBColor] = []
    var theme = ThemeManager()

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                CameraPreview(session: sampler.session).ignoresSafeArea()
                Circle().strokeBorder(.white, lineWidth: 3).frame(width: 48, height: 48).shadow(radius: 4)
                    .accessibilityHidden(true)
                if let problem = sampler.problem {
                    ContentUnavailableView("Caméra indisponible", systemImage: "camera.fill", description: Text(problem))
                        .foregroundStyle(.white)
                }
            }
            .safeAreaBar(edge: .bottom) { controls }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler", systemImage: "xmark") { dismiss() } } }
        }
        .task { await sampler.start() }
        .onDisappear { sampler.stop() }
    }

    private var controls: some View {
        let last = taken.count == steps.count - 1
        return VStack(spacing: 12) {
            if steps.count > 1 { Text("Mesure \(taken.count + 1) sur \(steps.count)").font(.caption).foregroundStyle(.secondary) }
            Text(steps[min(taken.count, steps.count - 1)]).font(.subheadline).multilineTextAlignment(.center)
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 10).fill(sampler.color?.color ?? .gray.opacity(0.3)).frame(width: 52, height: 52)
                    .accessibilityLabel(sampler.color.map { "Couleur visée \($0.hex)" } ?? "Aucune couleur")
                Button(last ? (steps.count > 1 ? "Mesurer et appliquer" : "Utiliser cette couleur") : "Mesurer", systemImage: "scope") { take() }
                    .prominent()
                    .disabled(sampler.color == nil)
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .glassEffect(theme.chrome, in: .rect(cornerRadius: 24))
        .padding(.horizontal)
    }

    private func take() {
        guard let color = sampler.color else { return }
        taken.append(color)
        if taken.count == 1, steps.count > 1 { sampler.lockWhiteBalance() }
        if taken.count == steps.count {
            done(taken)
            dismiss()
        }
    }
}

extension RGBColor {
    /// Même teinte, canal le plus fort à fond : la luminosité des LED se règle à part.
    var vivid: RGBColor {
        let top = max(r, g, b)
        guard top > 0 else { return .white }
        return RGBColor(r: r * 255 / top, g: g * 255 / top, b: b * 255 / top).rounded
    }
}

/// Session de la caméra arrière et couleur moyenne d'un petit carré au centre de l'image.
@Observable
final class CameraSampler {
    private(set) var color: RGBColor?
    private(set) var problem: String?
    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored private let reader = FrameReader()
    @ObservationIgnored private var camera: AVCaptureDevice?

    func start() async {
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            problem = "Autorisez l'accès à la caméra pour LEDCore dans l'app Réglages."
            return
        }
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else {
            problem = "Aucune caméra arrière sur cet appareil."
            return
        }
        self.camera = camera
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        reader.onColor = { [weak self] color in Task { @MainActor in self?.color = color } }
        output.setSampleBufferDelegate(reader, queue: reader.queue)
        session.beginConfiguration()
        session.sessionPreset = .medium
        session.addInput(input)
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        // startRunning bloque : jamais sur le fil principal.
        nonisolated(unsafe) let session = session
        await Task.detached { session.startRunning() }.value
    }

    func stop() {
        nonisolated(unsafe) let session = session
        Task.detached { session.stopRunning() }
    }

    func lockWhiteBalance() {
        guard let camera, camera.isWhiteBalanceModeSupported(.locked), (try? camera.lockForConfiguration()) != nil else { return }
        camera.whiteBalanceMode = .locked
        camera.unlockForConfiguration()
    }
}

private final class FrameReader: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    nonisolated let queue = DispatchQueue(label: "camera-color")
    /// Lu et écrit sur `queue` seulement, sauf l'affectation unique avant le démarrage.
    nonisolated(unsafe) var onColor: (@Sendable (RGBColor) -> Void)?
    nonisolated(unsafe) private var last = Date.distantPast

    nonisolated func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        // Une dizaine de mesures par seconde suffisent à l'œil.
        guard Date.now.timeIntervalSince(last) > 0.1, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        last = .now
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer), row = CVPixelBufferGetBytesPerRow(buffer)
        let pixels = base.assumingMemoryBound(to: UInt8.self)
        let half = max(1, min(width, height) / 40)
        var sum = (r: 0, g: 0, b: 0), count = 0
        for y in (height / 2 - half)..<(height / 2 + half) {
            for x in (width / 2 - half)..<(width / 2 + half) {
                let p = y * row + x * 4  // BGRA
                sum.b += Int(pixels[p]); sum.g += Int(pixels[p + 1]); sum.r += Int(pixels[p + 2])
                count += 1
            }
        }
        let n = Double(count)
        onColor?(RGBColor(r: Double(sum.r) / n, g: Double(sum.g) / n, b: Double(sum.b) / n).rounded)
    }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    }

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        let layer = view.layer as! AVCaptureVideoPreviewLayer
        layer.session = session
        layer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: Preview, context: Context) {}
}
