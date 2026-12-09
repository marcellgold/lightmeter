@preconcurrency import AVFoundation
import Combine

/// Camera for the framing viewfinder: chooses the phone lens and zoom that best show a
/// target camera + lens frame. All session work happens on a background queue, so the screen
/// never waits for the camera.
@MainActor
final class FrameCamera: ObservableObject {
    enum PhoneLens { case wide, ultraWide }

    @Published private(set) var phoneLens: PhoneLens = .wide
    @Published private(set) var solution: Framing.Solution?
    /// Horizontal angle of view (radians, along the image's long side) and image aspect of the
    /// current phone lens at zoom 1.
    @Published private(set) var phoneFOV: (horizontal: Double, aspect: Double) = (1.2, 16.0 / 9.0)
    @Published private(set) var denied = false
    /// False while the camera is starting or switching lenses.
    @Published private(set) var ready = false

    let session = AVCaptureSession()
    private var fovCache: [PhoneLens: (horizontal: Double, aspect: Double)] = [:]
    private var activeLens: PhoneLens?
    private var pendingTarget: Framing.Frame?
    private let wideDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    private let ultraWideDevice = AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back)
    private static let queue = DispatchQueue(label: "halfstop.framing")

    var hasUltraWide: Bool { ultraWideDevice != nil }

    private func device(for lens: PhoneLens) -> AVCaptureDevice? {
        lens == .wide ? wideDevice : ultraWideDevice
    }

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            switchTo(.wide)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    if granted { self?.switchTo(.wide) } else { self?.denied = true }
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

    /// Puts a phone lens into the session (in the background), then applies the latest frame.
    private func switchTo(_ lens: PhoneLens) {
        guard let dev = device(for: lens) else { return }
        activeLens = lens
        ready = false
        let session = self.session
        Self.queue.async { [weak self] in
            session.beginConfiguration()
            for input in session.inputs { session.removeInput(input) }
            session.sessionPreset = .high
            if let input = try? AVCaptureDeviceInput(device: dev), session.canAddInput(input) {
                session.addInput(input)
            }
            session.commitConfiguration()
            if !session.isRunning { session.startRunning() }

            let dims = CMVideoFormatDescriptionGetDimensions(dev.activeFormat.formatDescription)
            let aspect = dims.height > 0 ? Double(dims.width) / Double(dims.height) : 16.0 / 9.0
            let fov = Double(dev.activeFormat.videoFieldOfView) * .pi / 180
            Task { @MainActor in
                guard let self, self.activeLens == lens else { return }
                self.fovCache[lens] = (fov, aspect)
                self.phoneFOV = (fov, aspect)
                self.phoneLens = lens
                self.ready = true
                if let target = self.pendingTarget { self.show(target) }
            }
        }
    }

    /// Shows the given frame: picks the phone lens, sets the zoom and publishes where the frame
    /// lines go. Safe to call while the camera is still starting; it is applied once ready.
    func show(_ target: Framing.Frame) {
        pendingTarget = target
        guard let wide = fovCache[.wide] else { return }

        // The ultra-wide is only used when the main camera can't see the whole frame.
        let onWide = Framing.solve(phoneHorizontal: wide.horizontal, phoneAspect: wide.aspect,
                                   targetHorizontal: target.horizontal, targetVertical: target.vertical,
                                   minZoom: 1, maxZoom: 100)
        let wanted: PhoneLens = onWide.tooWide && hasUltraWide ? .ultraWide : .wide
        if wanted != activeLens {
            switchTo(wanted)
            return
        }
        guard ready, let fov = fovCache[wanted], let d = device(for: wanted) else { return }

        let lo = Double(d.minAvailableVideoZoomFactor)
        let hi = min(Double(d.maxAvailableVideoZoomFactor), 30)
        let result = Framing.solve(phoneHorizontal: fov.horizontal, phoneAspect: fov.aspect,
                                   targetHorizontal: target.horizontal, targetVertical: target.vertical,
                                   minZoom: lo, maxZoom: hi)
        guard result.zoom.isFinite, result.widthFraction.isFinite, result.heightFraction.isFinite else { return }
        do {
            try d.lockForConfiguration()
            d.videoZoomFactor = CGFloat(min(max(result.zoom, lo), hi))
            d.unlockForConfiguration()
        } catch {}
        solution = result
    }
}
