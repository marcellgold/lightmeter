import Foundation

/// One recording mode of a camera: the active sensor area in millimetres.
struct SensorMode: Hashable {
    let name: String
    let width: Double
    let height: Double
}

struct CameraBody: Identifiable, Hashable {
    let id: String
    let brand: String
    let name: String
    let modes: [SensorMode]
    var fullName: String { brand.isEmpty ? name : "\(brand) \(name)" }
}

/// Sensor sizes from manufacturer specs (pixel count × pixel pitch where known).
/// Double-check exotic modes against the manufacturer's frame line / sensor mode tables.
enum SensorDatabase {
    static let customID = "custom"

    static let cameras: [CameraBody] = [
        CameraBody(id: "alexa35", brand: "ARRI", name: "ALEXA 35", modes: [
            SensorMode(name: "4.6K 3:2 Open Gate", width: 27.99, height: 19.22),
            SensorMode(name: "4K 16:9", width: 24.88, height: 14.00),
        ]),
        CameraBody(id: "alexaminilf", brand: "ARRI", name: "ALEXA Mini LF", modes: [
            SensorMode(name: "4.5K LF Open Gate", width: 36.70, height: 25.54),
            SensorMode(name: "4.5K LF 2.39:1", width: 36.70, height: 15.31),
            SensorMode(name: "UHD 16:9", width: 31.68, height: 17.82),
        ]),
        CameraBody(id: "alexamini", brand: "ARRI", name: "ALEXA Mini", modes: [
            SensorMode(name: "3.4K Open Gate", width: 28.25, height: 18.17),
            SensorMode(name: "3.2K 16:9", width: 26.40, height: 14.85),
            SensorMode(name: "2.8K 4:3", width: 23.76, height: 17.82),
            SensorMode(name: "HD / 2.8K 16:9", width: 23.76, height: 13.37),
        ]),
        CameraBody(id: "venice2", brand: "Sony", name: "VENICE 2 8K", modes: [
            SensorMode(name: "8.6K 3:2 Full Frame", width: 36.2, height: 24.1),
        ]),
        CameraBody(id: "sonyff", brand: "Sony", name: "FX3 / FX6 / FX9", modes: [
            SensorMode(name: "Full frame 16:9", width: 35.6, height: 20.0),
            SensorMode(name: "Super 35 crop 16:9", width: 23.5, height: 13.2),
        ]),
        CameraBody(id: "vraptor", brand: "RED", name: "V-RAPTOR 8K VV", modes: [
            SensorMode(name: "8K 17:9", width: 40.96, height: 21.60),
        ]),
        CameraBody(id: "komodo", brand: "RED", name: "KOMODO 6K", modes: [
            SensorMode(name: "6K 17:9", width: 27.03, height: 14.26),
        ]),
        CameraBody(id: "bmpcc6k", brand: "Blackmagic", name: "Pocket 6K / 6K Pro", modes: [
            SensorMode(name: "6K 16:9", width: 23.10, height: 12.99),
        ]),
        CameraBody(id: "bmpcc4k", brand: "Blackmagic", name: "Pocket 4K", modes: [
            SensorMode(name: "4K DCI", width: 18.96, height: 10.00),
        ]),
        CameraBody(id: "fullframe", brand: "", name: "Full frame (stills / 35mm film)", modes: [
            SensorMode(name: "36 × 24 mm", width: 36, height: 24),
        ]),
        CameraBody(id: "s35film", brand: "", name: "Super 35 film", modes: [
            SensorMode(name: "4-perf full aperture", width: 24.89, height: 18.66),
            SensorMode(name: "3-perf", width: 24.89, height: 13.87),
        ]),
        CameraBody(id: "s16", brand: "", name: "Super 16 film", modes: [
            SensorMode(name: "Super 16", width: 12.52, height: 7.41),
        ]),
        CameraBody(id: "apsc", brand: "", name: "APS-C", modes: [
            SensorMode(name: "Sony / Nikon / Fuji", width: 23.5, height: 15.6),
            SensorMode(name: "Canon", width: 22.3, height: 14.9),
        ]),
        CameraBody(id: "mft", brand: "", name: "Micro Four Thirds", modes: [
            SensorMode(name: "4:3", width: 17.3, height: 13.0),
        ]),
        CameraBody(id: "medium", brand: "", name: "Medium format film (120)", modes: [
            SensorMode(name: "6×4.5", width: 56, height: 41.5),
            SensorMode(name: "6×6", width: 56, height: 56),
            SensorMode(name: "6×7", width: 69, height: 56),
        ]),
    ]

    static func camera(id: String) -> CameraBody? {
        cameras.first { $0.id == id }
    }

    static let aspectRatios: [(name: String, value: Double)] = [
        ("Full sensor", 0), ("2.39 : 1", 2.39), ("2 : 1", 2.0), ("1.90 : 1", 1.90),
        ("1.85 : 1", 1.85), ("16 : 9", 16.0 / 9.0), ("3 : 2", 1.5), ("4 : 3", 4.0 / 3.0),
        ("1 : 1", 1.0), ("4 : 5", 0.8), ("9 : 16", 9.0 / 16.0),
    ]

    static let squeezes: [Double] = [1, 1.25, 1.33, 1.5, 1.65, 1.8, 2]

    static let focalLengths: [Double] = [8, 10, 12, 14, 16, 18, 21, 24, 25, 27, 28, 29, 32, 35, 40,
                                         45, 50, 55, 65, 75, 85, 100, 105, 125, 135, 150, 180, 200,
                                         300, 400]
}

/// Angle-of-view math for the framing tool.
enum Framing {
    struct Frame {
        let horizontal: Double  // radians
        let vertical: Double    // radians
        let width: Double       // mm, desqueezed
        let height: Double      // mm
    }

    /// The recorded frame's angle of view. Anamorphic lenses squeeze the scene horizontally,
    /// so the sensor sees `squeeze` times more width than a spherical lens would.
    static func frame(sensorW: Double, sensorH: Double, focal: Double,
                      squeeze: Double, aspect: Double) -> Frame {
        let fullW = sensorW * squeeze
        var w = fullW, h = sensorH
        if aspect > 0 {
            if aspect >= fullW / sensorH { h = fullW / aspect } else { w = sensorH * aspect }
        }
        let f = max(focal, 0.1)
        return Frame(horizontal: 2 * atan(w / (2 * f)), vertical: 2 * atan(h / (2 * f)),
                     width: w, height: h)
    }

    struct Solution {
        let zoom: Double
        /// Frame size as a fraction of the phone image (1 = edge to edge).
        let widthFraction: Double
        let heightFraction: Double
        var tooWide: Bool { widthFraction > 1.001 || heightFraction > 1.001 }
    }

    /// Zoom that makes the target frame as big as possible (with a small margin) inside the
    /// phone's image, and where the frame sits.
    static func solve(phoneHorizontal: Double, phoneAspect: Double,
                      targetHorizontal: Double, targetVertical: Double,
                      minZoom: Double, maxZoom: Double) -> Solution {
        let tanPH = tan(phoneHorizontal / 2)
        let tanPV = tanPH / phoneAspect
        let tanTH = tan(targetHorizontal / 2)
        let tanTV = tan(targetVertical / 2)
        let ideal = min(tanPH / tanTH, tanPV / tanTV) * 0.9
        let zoom = min(max(ideal, minZoom), maxZoom)
        return Solution(zoom: zoom,
                        widthFraction: tanTH * zoom / tanPH,
                        heightFraction: tanTV * zoom / tanPV)
    }

    static func degrees(_ radians: Double) -> String {
        String(format: "%.1f°", radians * 180 / .pi)
    }

    /// Full-frame equivalent focal length (matched by horizontal angle of view).
    static func fullFrameEquivalent(_ frame: Frame) -> Double {
        36 / (2 * tan(frame.horizontal / 2))
    }
}
