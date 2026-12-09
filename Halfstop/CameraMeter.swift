@preconcurrency import AVFoundation
import Combine
import UIKit

enum RangeWarning { case none, tooDark, tooBright }

/// Measures, on every video frame, the linear-light brightness inside the spot circle and of
/// the whole frame. Runs on its own queue.
final class FrameAnalyzer: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    struct Sample {
        var spot: Double          // mean linear luminance inside the spot (0...1)
        var frame: Double         // mean linear luminance of the whole frame
        var clippedHigh: Bool     // spot has too many blown-out pixels
        var clippedLow: Bool      // spot has too many black pixels
    }

    /// Spot region in normalized camera coordinates (same space as exposurePointOfInterest).
    static let defaultRegion = CGRect(x: 0.4685, y: 0.4435, width: 0.063, height: 0.113)

    private let lock = NSLock()
    private var region = FrameAnalyzer.defaultRegion
    private var latest: Sample?

    /// Undo the BT.709 video tone curve so pixel values are proportional to light.
    private static let toLinear: [Double] = (0..<256).map { i in
        let v = Double(i) / 255
        return v < 0.081 ? v / 4.5 : pow((v + 0.099) / 1.099, 1 / 0.45)
    }

    func setRegion(_ r: CGRect) {
        lock.lock(); region = r; latest = nil; lock.unlock()
    }

    func latestSample() -> Sample? {
        lock.lock(); defer { lock.unlock() }
        return latest
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lock.lock(); let r = region; lock.unlock()

        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard CVPixelBufferGetPlaneCount(pb) >= 1,
              let base = CVPixelBufferGetBaseAddressOfPlane(pb, 0) else { return }
        let w = CVPixelBufferGetWidthOfPlane(pb, 0)
        let h = CVPixelBufferGetHeightOfPlane(pb, 0)
        let bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(pb, 0)
        let luma = base.assumingMemoryBound(to: UInt8.self)
        let lut = Self.toLinear

        // Spot: every pixel inside the ellipse that the on-screen circle covers.
        let cx = Double(r.midX) * Double(w), cy = Double(r.midY) * Double(h)
        let rx = max(1.0, Double(r.width) * Double(w) / 2)
        let ry = max(1.0, Double(r.height) * Double(h) / 2)
        let x0 = max(0, Int(cx - rx)), x1 = min(w, Int(cx + rx) + 1)
        let y0 = max(0, Int(cy - ry)), y1 = min(h, Int(cy + ry) + 1)
        var spotSum = 0.0, spotCount = 0, high = 0, low = 0
        if x0 < x1, y0 < y1 {
            for y in y0..<y1 {
                let dy = (Double(y) + 0.5 - cy) / ry
                for x in x0..<x1 {
                    let dx = (Double(x) + 0.5 - cx) / rx
                    if dx * dx + dy * dy > 1 { continue }
                    let v = Int(luma[y * bytesPerRow + x])
                    spotSum += lut[v]
                    spotCount += 1
                    if v >= 250 { high += 1 }
                    if v <= 4 { low += 1 }
                }
            }
        }
        guard spotCount > 0 else { return }

        // Whole frame, subsampled.
        var frameSum = 0.0, frameCount = 0
        for y in stride(from: 0, to: h, by: 16) {
            for x in stride(from: 0, to: w, by: 16) {
                frameSum += lut[Int(luma[y * bytesPerRow + x])]
                frameCount += 1
            }
        }

        let sample = Sample(spot: spotSum / Double(spotCount),
                            frame: frameSum / Double(max(frameCount, 1)),
                            clippedHigh: high * 10 > spotCount,
                            clippedLow: low * 10 > spotCount)
        lock.lock(); latest = sample; lock.unlock()
    }
}

/// Runs the back wide-angle camera and turns its exposure state into an EV reading.
///
/// - Center mode: the camera's own auto-exposure solution (aperture, shutter, ISO and how far
///   it is from its target) gives the EV.
/// - Spot mode: auto-exposure is pointed at the spot so it stays well exposed, and the EV comes
///   from the camera settings plus the measured brightness of just the pixels in the circle.
@MainActor
final class CameraMeter: ObservableObject {
    enum Status { case starting, running, denied, unavailable }

    /// Diameter of the spot circle on screen, in points.
    static let spotDiameter: CGFloat = 28

    @Published private(set) var status: Status = .starting
    /// Smoothed, uncalibrated EV at ISO 100.
    @Published private(set) var ev100: Double?
    @Published private(set) var isAdjusting = false
    @Published private(set) var rangeWarning: RangeWarning = .none
    @Published private(set) var spotClipped = false
    @Published private(set) var zoom: Double = 1
    /// Angle of view covered by the spot circle, in degrees.
    @Published private(set) var spotAngle: Double = 0
    /// Raw camera values, shown in Settings for transparency.
    @Published private(set) var cameraISO: Double = 0
    @Published private(set) var cameraShutter: Double = 0
    @Published private(set) var cameraAperture: Double = 0
    @Published private(set) var cameraOffset: Double = 0

    let session = AVCaptureSession()
    private let analyzer = FrameAnalyzer()
    private let videoOutput = AVCaptureVideoDataOutput()
    private weak var previewLayer: AVCaptureVideoPreviewLayer?
    private var device: AVCaptureDevice?
    private var configured = false
    private var smoothed: Double?
    private var poller: AnyCancellable?
    private var spotMode = false
    private var exposurePoint = CGPoint(x: 0.5, y: 0.5)
    private var spotRegion = FrameAnalyzer.defaultRegion
    /// Exposure compensation used in spot mode to keep the spot itself correctly exposed.
    private var spotBias: Float = 0
    private var biasTick = 0

    /// Linear brightness that a correctly exposed mid-grey produces in the video frames.
    /// Learned from the camera's auto-exposure on even scenes, and set exactly by calibration.
    private var midGrey: Double = UserDefaults.standard.object(forKey: "midGreyLinear") as? Double ?? 0.2
    private var midGreyCalibrated = UserDefaults.standard.bool(forKey: "midGreyCalibrated")

    private static let sessionQueue = DispatchQueue(label: "halfstop.session")
    private static let frameQueue = DispatchQueue(label: "halfstop.frames")

    func attach(_ layer: AVCaptureVideoPreviewLayer) {
        previewLayer = layer
    }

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
        UserDefaults.standard.set(midGrey, forKey: "midGreyLinear")
        let session = self.session
        Self.sessionQueue.async {
            if session.isRunning { session.stopRunning() }
        }
    }

    func resume() {
        guard configured else { return }
        configureAndRun()
    }

    /// Center-weighted (spot = false) or spot metering at a point in the preview (nil = middle).
    func setMetering(spot: Bool, at viewPoint: CGPoint?) {
        spotMode = spot
        var region = FrameAnalyzer.defaultRegion
        if let layer = previewLayer, layer.bounds.width > 0 {
            let p = viewPoint ?? CGPoint(x: layer.bounds.midX, y: layer.bounds.midY)
            region = frameRegion(around: p, in: layer.bounds)
        }
        spotRegion = region
        exposurePoint = spot ? CGPoint(x: region.midX, y: region.midY) : CGPoint(x: 0.5, y: 0.5)
        analyzer.setRegion(region)
        applyExposurePoint()
        if !spot, let d = device { setBias(0, on: d) }
        smoothed = nil
    }

    var maxZoom: Double {
        min(Double(device?.maxAvailableVideoZoomFactor ?? 1), 15)
    }

    /// Digital zoom. Preview and analysed frames are zoomed alike, so the spot gets smaller
    /// in angle while staying the same size on screen.
    func setZoom(_ factor: Double) {
        guard let d = device else { return }
        let z = min(max(factor, Double(d.minAvailableVideoZoomFactor)), maxZoom)
        do {
            try d.lockForConfiguration()
            d.videoZoomFactor = CGFloat(z)
            d.unlockForConfiguration()
            zoom = z
        } catch {}
    }

    /// Maps a spot circle in the portrait, aspect-fill preview to normalized coordinates of the
    /// landscape video frames (x along the frame's long side).
    private func frameRegion(around p: CGPoint, in bounds: CGRect) -> CGRect {
        var aspect: CGFloat = 16.0 / 9.0
        if let d = device {
            let dims = CMVideoFormatDescriptionGetDimensions(d.activeFormat.formatDescription)
            if dims.height > 0 { aspect = CGFloat(dims.width) / CGFloat(dims.height) }
        }
        // In portrait the image is shown rotated: its width on screen is the frame's short side.
        let scale = max(bounds.width / 1, bounds.height / aspect)
        let shownW = 1 * scale, shownH = aspect * scale
        let originX = (bounds.width - shownW) / 2, originY = (bounds.height - shownH) / 2
        let u = (p.x - originX) / shownW            // 0...1 across the screen
        let v = (p.y - originY) / shownH            // 0...1 down the screen
        let du = Self.spotDiameter / shownW, dv = Self.spotDiameter / shownH
        // Back camera in portrait: frame x runs down the screen, frame y runs right to left.
        return CGRect(x: v - dv / 2, y: (1 - u) - du / 2, width: dv, height: du)
    }

    /// Call while the phone sees an evenly lit grey card. Aligns spot metering with the camera's
    /// auto-exposure and returns the uncalibrated EV to compare against the reference.
    func calibrateToCurrentView() -> Double? {
        guard let d = device, let raw = autoExposureEV(d) else { return ev100 }
        // In spot mode the camera runs with exposure compensation, so only the plain
        // correction is calibrated there; Center mode calibrates both modes.
        if spotMode {
            return ev100
        }
        if let s = analyzer.latestSample(), s.spot > 0, !s.clippedHigh, !s.clippedLow {
            midGrey = s.spot * pow(2, -Double(d.exposureTargetOffset))
            midGreyCalibrated = true
            UserDefaults.standard.set(midGrey, forKey: "midGreyLinear")
            UserDefaults.standard.set(true, forKey: "midGreyCalibrated")
        }
        smoothed = nil
        return raw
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
            videoOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange
            ]
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.setSampleBufferDelegate(analyzer, queue: Self.frameQueue)
            if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }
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
            device.activeMaxExposureDuration = device.activeFormat.maxExposureDuration
            // One tone curve for the whole image: stops the phone brightening dark areas and
            // darkening bright ones locally, which would leak the surroundings into the spot.
            if device.activeFormat.isGlobalToneMappingSupported {
                device.isGlobalToneMappingEnabled = true
            }
            device.unlockForConfiguration()
            spotBias = 0
        } catch {}
        applyExposurePoint()
    }

    private func applyExposurePoint() {
        guard let device else { return }
        do {
            try device.lockForConfiguration()
            if device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = exposurePoint
            }
            // Re-setting the mode is what makes the new point of interest take effect.
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }
            device.unlockForConfiguration()
        } catch {}
    }

    // MARK: - Reading

    private func startPolling() {
        poller = Timer.publish(every: 1.0 / 15.0, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.poll() }
    }

    /// EV at ISO 100 from the camera's auto-exposure state.
    private func autoExposureEV(_ d: AVCaptureDevice) -> Double? {
        let iso = Double(d.iso)
        let shutter = d.exposureDuration.seconds
        let aperture = Double(d.lensAperture)
        let offset = Double(d.exposureTargetOffset)
        guard iso > 0, aperture > 0, shutter > 0, shutter.isFinite, offset.isFinite else { return nil }
        return ExposureMath.ev100(aperture: aperture, shutter: shutter, iso: iso, targetOffset: offset)
    }

    /// In spot mode, nudge the camera's exposure until the spot itself sits at mid-grey, where
    /// the measurement is most accurate (never crushed to black or blown to white). The reading
    /// comes from the real shutter/ISO, so this changes accuracy, not the result.
    private func steerExposure(toward s: FrameAnalyzer.Sample, device d: AVCaptureDevice) {
        biasTick += 1
        guard biasTick % 3 == 0, !d.isAdjustingExposure else { return }
        let error = log2(s.spot / midGrey)          // + means the spot is too bright in the image
        guard error.isFinite, abs(error) > 0.2 else { return }
        let low = max(d.minExposureTargetBias, -6), high = min(d.maxExposureTargetBias, 6)
        let target = min(max(spotBias - Float(error) * 0.6, low), high)
        if abs(target - spotBias) > 0.05 { setBias(target, on: d) }
    }

    private func setBias(_ bias: Float, on d: AVCaptureDevice) {
        do {
            try d.lockForConfiguration()
            d.setExposureTargetBias(bias, completionHandler: nil)
            d.unlockForConfiguration()
            spotBias = bias
        } catch {}
    }

    private func poll() {
        guard let d = device, let aeEV = autoExposureEV(d) else { return }
        let offset = Double(d.exposureTargetOffset)
        var reading = aeEV
        var clipped = false

        if let s = analyzer.latestSample(), s.spot > 0 {
            if spotMode {
                // Camera settings alone (no target offset) plus the spot's measured brightness.
                let settingsEV = aeEV - offset
                reading = settingsEV + log2(s.spot / midGrey)
                clipped = s.clippedHigh || s.clippedLow
                steerExposure(toward: s, device: d)
            } else if !midGreyCalibrated, abs(offset) < 0.15, !d.isAdjustingExposure,
                      !s.clippedHigh, !s.clippedLow, s.frame > 0,
                      abs(log2(s.spot / s.frame)) < 0.25 {
                // Until calibrated, learn the mid-grey level slowly from even scenes.
                let estimate = s.spot * pow(2, -offset)
                midGrey = exp(0.97 * log(midGrey) + 0.03 * log(estimate))
            }
        }

        // Smooth out frame-to-frame noise, but jump straight to big changes.
        if let s = smoothed, abs(reading - s) < 1.5 {
            smoothed = s + 0.2 * (reading - s)
        } else {
            smoothed = reading
        }

        ev100 = smoothed
        spotClipped = clipped
        zoom = Double(d.videoZoomFactor)
        let fov = Double(d.activeFormat.videoFieldOfView) * .pi / 180
        let zoomedFov = 2 * atan(tan(fov / 2) / max(zoom, 1)) * 180 / .pi
        spotAngle = zoomedFov * Double(spotRegion.width)
        isAdjusting = d.isAdjustingExposure
        cameraISO = Double(d.iso)
        cameraShutter = d.exposureDuration.seconds
        cameraAperture = Double(d.lensAperture)
        cameraOffset = offset

        let format = d.activeFormat
        let shutter = d.exposureDuration.seconds
        if d.iso >= format.maxISO * 0.98,
           shutter >= d.activeMaxExposureDuration.seconds * 0.98,
           offset < -1 {
            rangeWarning = .tooDark
        } else if d.iso <= format.minISO * 1.02,
                  shutter <= format.minExposureDuration.seconds * 1.02,
                  offset > 1 {
            rangeWarning = .tooBright
        } else {
            rangeWarning = .none
        }
    }
}
