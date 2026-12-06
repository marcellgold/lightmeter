import AVFoundation
import Combine

enum RangeWarning { case none, tooDark, tooBright }

/// Runs the back wide-angle camera in continuous auto-exposure and turns the camera's own
/// exposure state (aperture, shutter, ISO, target offset) into an EV reading.
@MainActor
final class CameraMeter: ObservableObject {
    enum Status { case starting, running, denied, unavailable }

    @Published private(set) var status: Status = .starting
    /// Smoothed, uncalibrated EV at ISO 100.
    @Published private(set) var ev100: Double?
    @Published private(set) var isAdjusting = false
    @Published private(set) var rangeWarning: RangeWarning = .none
    /// Raw camera values, shown in Settings for transparency.
    @Published private(set) var cameraISO: Double = 0
    @Published private(set) var cameraShutter: Double = 0
    @Published private(set) var cameraAperture: Double = 0
    @Published private(set) var cameraOffset: Double = 0

    let session = AVCaptureSession()
    private var device: AVCaptureDevice?
    private var configured = false
    private var smoothed: Double?
    private var poller: AnyCancellable?
    /// startRunning/stopRunning block for a while, so they run off the main thread.
    private static let sessionQueue = DispatchQueue(label: "lightmeter.session")

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureAndRun()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor in
                    if granted { self?.configureAndRun() } else { self?.status = .denied }
                }
            }
        default:
            status = .denied
        }
    }

    func stop() {
        poller = nil
        let session = self.session
        Self.sessionQueue.async {
            if session.isRunning { session.stopRunning() }
        }
    }

    func resume() {
        guard configured else { return }
        configureAndRun()
    }

    /// Meter around a point in device coordinates (0...1), or the frame centre if nil.
    func setMeteringPoint(_ point: CGPoint?) {
        guard let device else { return }
        do {
            try device.lockForConfiguration()
            if device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = point ?? CGPoint(x: 0.5, y: 0.5)
            }
            // Re-setting the mode is what makes the new point of interest take effect.
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }
            device.unlockForConfiguration()
        } catch {}
        smoothed = nil
    }

    // MARK: - Setup

    private func configureAndRun() {
        if !configured {
            // Use the plain wide camera, never a virtual multi-camera device, so the lens
            // (and therefore its fixed aperture) never switches underneath us.
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let input = try? AVCaptureDeviceInput(device: device) else {
                status = .unavailable
                return
            }
            session.beginConfiguration()
            session.sessionPreset = .high
            if session.canAddInput(input) { session.addInput(input) }
            session.commitConfiguration()
            self.device = device
            configured = true
        }

        let session = self.session
        Self.sessionQueue.async { [weak self] in
            if !session.isRunning { session.startRunning() }
            Task { @MainActor in
                guard let self else { return }
                self.applyMeteringDefaults()
                self.status = .running
                self.startPolling()
            }
        }
    }

    private func applyMeteringDefaults() {
        guard let device else { return }
        do {
            try device.lockForConfiguration()
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }
            // No exposure compensation: we want the camera aiming at plain mid-grey.
            device.setExposureTargetBias(0, completionHandler: nil)
            if device.isLowLightBoostSupported {
                device.automaticallyEnablesLowLightBoostWhenAvailable = false
            }
            if device.activeFormat.isVideoHDRSupported {
                device.automaticallyAdjustsVideoHDREnabled = false
                device.isVideoHDREnabled = false
            }
            // Let auto-exposure use the longest shutter the sensor allows, which extends the
            // range where a reading doesn't depend only on the target offset.
            device.activeMaxExposureDuration = device.activeFormat.maxExposureDuration
            device.unlockForConfiguration()
        } catch {}
    }

    // MARK: - Reading

    private func startPolling() {
        poller = Timer.publish(every: 1.0 / 15.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.poll() }
    }

    private func poll() {
        guard let d = device else { return }
        let iso = Double(d.iso)
        let shutter = d.exposureDuration.seconds
        let aperture = Double(d.lensAperture)
        let offset = Double(d.exposureTargetOffset)
        guard iso > 0, aperture > 0, shutter > 0, shutter.isFinite, offset.isFinite else { return }

        let raw = ExposureMath.ev100(aperture: aperture, shutter: shutter, iso: iso, targetOffset: offset)

        // Smooth out frame-to-frame noise, but jump straight to big changes.
        if let s = smoothed, abs(raw - s) < 1.5 {
            smoothed = s + 0.2 * (raw - s)
        } else {
            smoothed = raw
        }

        ev100 = smoothed
        isAdjusting = d.isAdjustingExposure
        cameraISO = iso
        cameraShutter = shutter
        cameraAperture = aperture
        cameraOffset = offset

        let format = d.activeFormat
        if Float(iso) >= format.maxISO * 0.98,
           shutter >= d.activeMaxExposureDuration.seconds * 0.98,
           offset < -1 {
            rangeWarning = .tooDark
        } else if Float(iso) <= format.minISO * 1.02,
                  shutter <= format.minExposureDuration.seconds * 1.02,
                  offset > 1 {
            rangeWarning = .tooBright
        } else {
            rangeWarning = .none
        }
    }
}
