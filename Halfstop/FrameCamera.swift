@preconcurrency import AVFoundation
import Combine

/// Camera for the framing viewfinder: chooses the phone lens and zoom that best show a
/// target camera + lens frame.
@MainActor
final class FrameCamera: ObservableObject {
    enum PhoneLens { case wide, ultraWide }

    @Published private(set) var phoneLens: PhoneLens = .wide
    @Published private(set) var solution: Framing.Solution?
    /// Horizontal angle of view (radians) and image aspect of the current phone lens at zoom 1.
    @Published private(set) var phoneFOV: (horizontal: Double, aspect: Double) = (1.2, 16.0 / 9.0)
    @Published private(set) var denied = false

    let session = AVCaptureSession()
    private var input: AVCaptureDeviceInput?
    private var fovCache: [PhoneLens: (horizontal: Double, aspect: Double)] = [:]
    private let wideDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    private let ultraWideDevice = AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back)
    private static let queue = DispatchQueue(label: "framing.session")

    var hasUltraWide: Bool { ultraWideDevice != nil }
    private var device: AVCaptureDevice? { input?.device }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            run()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    if granted { self?.run() } else { self?.denied = true }
                }
            }
        default:
            denied = true
        }
    }

    func stop() {
        let session = self.session
        Self.queue.async {
            if session.isRunning { session.stopRunning() }
        }
    }

    private func run() {
        if input == nil { use(.wide) }
        let session = self.session
        Self.queue.async {
            if !session.isRunning { session.startRunning() }
        }
    }

    private func use(_ lens: PhoneLens) {
        guard let dev = (lens == .wide ? wideDevice : ultraWideDevice) else { return }
        if input?.device == dev { return }
        session.beginConfiguration()
        if let input { session.removeInput(input) }
        session.sessionPreset = .high
        if let newInput = try? AVCaptureDeviceInput(device: dev), session.canAddInput(newInput) {
            session.addInput(newInput)
            input = newInput
        }
        session.commitConfiguration()
        phoneLens = lens

        let dims = CMVideoFormatDescriptionGetDimensions(dev.activeFormat.formatDescription)
        let aspect = dims.height > 0 ? Double(dims.width) / Double(dims.height) : 16.0 / 9.0
        let fov = (horizontal: Double(dev.activeFormat.videoFieldOfView) * .pi / 180, aspect: aspect)
        fovCache[lens] = fov
        phoneFOV = fov
    }

    /// Shows the given frame: picks the phone lens, sets the zoom and publishes where the frame
    /// lines go.
    func show(_ target: Framing.Frame) {
        if input == nil { use(.wide) }
        guard let wide = fovCache[.wide] ?? fovCache[phoneLens] else { return }

        // The ultra-wide is only used when the main camera can't see the whole frame.
        let onWide = Framing.solve(phoneHorizontal: wide.horizontal, phoneAspect: wide.aspect,
                                   targetHorizontal: target.horizontal, targetVertical: target.vertical,
                                   minZoom: 1, maxZoom: 100)
        use(onWide.tooWide && hasUltraWide ? .ultraWide : .wide)

        guard let d = device, let fov = fovCache[phoneLens] else { return }
        let result = Framing.solve(phoneHorizontal: fov.horizontal, phoneAspect: fov.aspect,
                                   targetHorizontal: target.horizontal, targetVertical: target.vertical,
                                   minZoom: Double(d.minAvailableVideoZoomFactor),
                                   maxZoom: min(Double(d.maxAvailableVideoZoomFactor), 30))
        do {
            try d.lockForConfiguration()
            d.videoZoomFactor = CGFloat(result.zoom)
            d.unlockForConfiguration()
        } catch {}
        solution = result
    }
}
