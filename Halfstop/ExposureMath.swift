import Foundation

/// Pure exposure arithmetic. All EV values are "EV at ISO 100" unless noted.
enum ExposureMath {
    /// Scene brightness from the camera's own auto-exposure state.
    ///
    /// - `targetOffset` is `AVCaptureDevice.exposureTargetOffset`: how far (in EV) the current
    ///   exposure is from the camera's target. Positive = image currently too bright, so the
    ///   scene needs a *higher* EV than the current settings imply. Adding it lets the meter read
    ///   correctly even while auto-exposure is still converging or has hit its limits.
    static func ev100(aperture n: Double, shutter t: Double, iso: Double, targetOffset: Double) -> Double {
        log2(n * n / t) + log2(100 / iso) + targetOffset
    }

    /// Shutter time (s) that gives correct exposure at the given EV (already adjusted for ISO).
    static func shutter(ev: Double, aperture n: Double) -> Double {
        n * n / pow(2, ev)
    }

    /// f-number that gives correct exposure at the given EV (already adjusted for ISO).
    static func aperture(ev: Double, shutter t: Double) -> Double {
        (t * pow(2, ev)).squareRoot()
    }

    /// Schwarzschild reciprocity correction (Ilford's published form): Tc = Tm ^ p, for Tm > 1 s.
    static func reciprocity(_ metered: Double, p: Double) -> Double {
        metered > 1 ? pow(metered, p) : metered
    }
}

/// A list of standard settings (ISO, apertures, shutter speeds) that readings snap to.
struct StopScale {
    let values: [Double]          // ascending
    let format: (Double) -> String

    func nearestIndex(_ v: Double) -> Int {
        guard v > 0, v.isFinite else { return 0 }
        var best = 0
        var bestDistance = Double.infinity
        for (i, x) in values.enumerated() {
            let d = abs(log2(x / v))
            if d < bestDistance { bestDistance = d; best = i }
        }
        return best
    }

    func nearest(_ v: Double) -> Double { values[nearestIndex(v)] }
    func label(_ v: Double) -> String { format(nearest(v)) }
    func stepped(_ v: Double, by delta: Int) -> Double {
        values[min(max(nearestIndex(v) + delta, 0), values.count - 1)]
    }

    static var iso: StopScale { StopScale(
        values: [6, 8, 10, 12, 16, 20, 25, 32, 40, 50, 64, 80, 100, 125, 160, 200, 250, 320, 400,
                 500, 640, 800, 1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400, 8000,
                 10000, 12800, 16000, 20000, 25600],
        format: { "\(Int($0))" }) }

    static func aperture(thirds: Bool, prefix: String = "f/") -> StopScale {
        let full: [Double] = [1, 1.4, 2, 2.8, 4, 5.6, 8, 11, 16, 22, 32, 45, 64]
        let third: [Double] = [1, 1.1, 1.2, 1.4, 1.6, 1.8, 2, 2.2, 2.5, 2.8, 3.2, 3.5, 4, 4.5, 5, 5.6,
                               6.3, 7.1, 8, 9, 10, 11, 13, 14, 16, 18, 20, 22, 25, 29, 32, 36, 40,
                               45, 51, 57, 64]
        return StopScale(values: thirds ? third : full, format: { Format.fNumber($0, prefix: prefix) })
    }

    static func shutter(thirds: Bool) -> StopScale {
        let fullFractions: [Double] = [8000, 4000, 2000, 1000, 500, 250, 125, 60, 30, 15, 8, 4]
        let fullSeconds: [Double] = [0.5, 1, 2, 4, 8, 15, 30, 60]
        let thirdFractions: [Double] = [8000, 6400, 5000, 4000, 3200, 2500, 2000, 1600, 1250, 1000,
                                        800, 640, 500, 400, 320, 250, 200, 160, 125, 100, 80, 60,
                                        50, 40, 30, 25, 20, 15, 13, 10, 8, 6, 5, 4]
        let thirdSeconds: [Double] = [0.3, 0.4, 0.5, 0.6, 0.8, 1, 1.3, 1.6, 2, 2.5, 3.2, 4, 5, 6,
                                      8, 10, 13, 15, 20, 25, 30, 40, 50, 60]
        let values = thirds
            ? thirdFractions.map { 1 / $0 } + thirdSeconds
            : fullFractions.map { 1 / $0 } + fullSeconds
        return StopScale(values: values, format: { Format.duration($0) })
    }

    /// Frame rates used by cinema and video cameras.
    static var fps: StopScale {
        StopScale(values: [12, 15, 23.976, 24, 25, 29.97, 30, 48, 50, 59.94, 60, 96, 100,
                           119.88, 120, 240],
                  format: { String(format: "%g", $0) })
    }

    /// Shutter angles in degrees.
    static var shutterAngle: StopScale {
        StopScale(values: [11.25, 22.5, 45, 90, 144, 172.8, 180, 216, 270, 360],
                  format: { String(format: "%g°", $0) })
    }

    /// Shutter speeds found on video cameras.
    static var videoShutter: StopScale {
        let denominators: [Double] = [8000, 4000, 2000, 1000, 500, 250, 200, 125, 120, 100, 96, 60,
                                      50, 48, 30, 25, 24]
        return StopScale(values: denominators.map { 1 / $0 }, format: { Format.duration($0) })
    }
}

enum Format {
    static func fNumber(_ n: Double, precise: Bool = false, prefix: String = "f/") -> String {
        if precise { return prefix + String(format: "%.1f", n) }
        if n >= 10 || abs(n - n.rounded()) < 0.01 { return prefix + String(format: "%.0f", n) }
        return prefix + String(format: "%.1f", n)
    }

    /// ND filter strength as optical density (0.3 per stop), e.g. "ND 0.9".
    static func ndDensity(_ stops: Double) -> String {
        String(format: "ND %.1f", (stops * 3).rounded() / 3 * 0.3)
    }

    static func duration(_ t: Double) -> String {
        guard t.isFinite, t > 0 else { return "--" }
        if t < 0.3 { return "1/\(Int((1 / t).rounded()))" }
        if t < 10 {
            if abs(t - t.rounded()) < 0.05 { return "\(Int(t.rounded())) s" }
            return String(format: "%.1f s", t)
        }
        if t < 60 { return "\(Int(t.rounded())) s" }
        let total = Int(t.rounded())
        if total < 3600 { return String(format: "%d m %02d s", total / 60, total % 60) }
        return String(format: "%d h %02d m", total / 3600, (total % 3600) / 60)
    }

    static func ev(_ ev: Double) -> String { String(format: "%.1f", ev) }

    /// Cinema-style stop: the full stop below plus tenths of a stop, e.g. "T2.8 +4/10".
    static func cineStop(_ n: Double, prefix: String = "T") -> String {
        guard n > 0, n.isFinite else { return "--" }
        let stopsAboveOne = 2 * log2(n)
        var base = Int((stopsAboveOne + 0.05).rounded(.down))
        var tenths = Int(((stopsAboveOne - Double(base)) * 10).rounded())
        if tenths >= 10 { base += 1; tenths = 0 }
        guard base >= 0, base < StopLadder.full.count else { return fNumber(n, precise: true, prefix: prefix) }
        let label = fNumber(StopLadder.full[base], prefix: prefix)
        return tenths <= 0 ? label : "\(label) +\(tenths)/10"
    }

    static func stops(_ s: Double) -> String {
        let thirds = Int((s * 3).rounded())
        let whole = thirds / 3
        let fraction = ["", "⅓", "⅔"][thirds % 3]
        if thirds == 0 { return "0 stops" }
        let text = whole == 0 ? fraction : "\(whole)\(fraction)"
        return text + (thirds == 3 ? " stop" : " stops")
    }

    static func signed(_ x: Double) -> String { String(format: "%+.1f", x) }
}

/// Reciprocity-failure profiles. Exponents are from Ilford's published datasheets
/// (Tc = Tm^p for metered times over 1 s). Always double-check your film's datasheet.
enum ReciprocityProfile: String, CaseIterable, Identifiable {
    case none, panF, fp4, hp5, delta100, delta400, delta3200, sfx, xp2, custom
    var id: Self { self }

    var name: String {
        switch self {
        case .none: return "None"
        case .panF: return "Ilford Pan F+ 50"
        case .fp4: return "Ilford FP4+ 125"
        case .hp5: return "Ilford HP5+ 400"
        case .delta100: return "Ilford Delta 100"
        case .delta400: return "Ilford Delta 400"
        case .delta3200: return "Ilford Delta 3200"
        case .sfx: return "Ilford SFX 200"
        case .xp2: return "Ilford XP2 Super"
        case .custom: return "Custom exponent"
        }
    }

    func exponent(custom: Double) -> Double {
        switch self {
        case .none: return 1
        case .panF: return 1.33
        case .fp4: return 1.26
        case .hp5: return 1.31
        case .delta100: return 1.26
        case .delta400: return 1.41
        case .delta3200: return 1.33
        case .sfx: return 1.43
        case .xp2: return 1.31
        case .custom: return custom
        }
    }
}


/// Standard marked aperture / T-stop values.
enum StopLadder {
    /// Full stops: each one lets in half the light of the one before.
    static let full: [Double] = [1, 1.4, 2, 2.8, 4, 5.6, 8, 11, 16, 22, 32, 45, 64]
    /// The two ⅓ stops after each full stop.
    static let thirds: [[Double]] = [[1.1, 1.2], [1.6, 1.8], [2.2, 2.5], [3.2, 3.5], [4.5, 5],
                                     [6.3, 7.1], [9, 10], [13, 14], [18, 20], [25, 29], [36, 40],
                                     [51, 57], []]
    /// The ½ stop after each full stop.
    static let halves: [Double] = [1.2, 1.7, 2.4, 3.3, 4.8, 6.7, 9.5, 13, 19, 27, 38, 54, 0]
}
