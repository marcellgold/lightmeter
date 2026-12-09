import SwiftUI

/// A colour-correction gel. `mired` is its colour shift (+ warms, − cools); `stops` the light it
/// costs. Values are LEE Filters' published conversions; Rosco and others differ slightly.
struct Gel: Identifiable, Hashable {
    let id: String
    let name: String
    let code: String
    let mired: Double
    let stops: Double
}

enum GelMath {
    static let gels: [Gel] = [
        Gel(id: "ctb1", name: "Full CTB", code: "LEE 201", mired: -137, stops: 1.6),
        Gel(id: "ctb34", name: "¾ CTB", code: "LEE 281", mired: -112, stops: 1.2),
        Gel(id: "ctb12", name: "½ CTB", code: "LEE 202", mired: -80, stops: 0.9),
        Gel(id: "ctb14", name: "¼ CTB", code: "LEE 203", mired: -35, stops: 0.5),
        Gel(id: "ctb18", name: "⅛ CTB", code: "LEE 218", mired: -18, stops: 0.3),
        Gel(id: "cto1", name: "Full CTO", code: "LEE 204", mired: 159, stops: 0.7),
        Gel(id: "cto34", name: "¾ CTO", code: "LEE 285", mired: 124, stops: 0.6),
        Gel(id: "cto12", name: "½ CTO", code: "LEE 205", mired: 109, stops: 0.5),
        Gel(id: "cto14", name: "¼ CTO", code: "LEE 206", mired: 64, stops: 0.3),
        Gel(id: "cto18", name: "⅛ CTO", code: "LEE 223", mired: 26, stops: 0.2),
    ]

    static func mired(_ kelvin: Double) -> Double { 1_000_000 / kelvin }
    static func kelvin(_ mired: Double) -> Double { 1_000_000 / mired }

    struct Combo: Identifiable {
        let gels: [Gel]
        let shift: Double
        let stops: Double
        var id: String { gels.map(\.id).joined(separator: "+") }
        var name: String { gels.isEmpty ? "No gel" : gels.map(\.name).joined(separator: " + ") }
        var codes: String { gels.map(\.code).joined(separator: " + ") }
    }

    /// Best single gels and stacks of two that move `source` towards `target`.
    static func suggestions(source: Double, target: Double) -> [Combo] {
        let needed = mired(target) - mired(source)
        guard abs(needed) >= 5 else { return [] }
        let useful = gels.filter { ($0.mired > 0) == (needed > 0) }
        var combos: [Combo] = useful.map { Combo(gels: [$0], shift: $0.mired, stops: $0.stops) }
        for (i, a) in useful.enumerated() {
            for b in useful[i...] {
                combos.append(Combo(gels: [a, b], shift: a.mired + b.mired, stops: a.stops + b.stops))
            }
        }
        // Closest first; among near-equals, fewer gels and less light loss win.
        return combos
            .sorted {
                let ea = abs($0.shift - needed) + Double($0.gels.count - 1) * 4 + $0.stops
                let eb = abs($1.shift - needed) + Double($1.gels.count - 1) * 4 + $1.stops
                return ea < eb
            }
            .prefix(4)
            .map { $0 }
    }

    /// Approximate colour of a light source, for the swatches.
    static func color(kelvin k: Double) -> Color {
        let t = min(max(k, 1000), 40000) / 100
        var r, g, b: Double
        if t <= 66 {
            r = 255
            g = 99.4708025861 * log(t) - 161.1195681661
            b = t <= 19 ? 0 : 138.5177312231 * log(t - 10) - 305.0447927307
        } else {
            r = 329.698727446 * pow(t - 60, -0.1332047592)
            g = 288.1221695283 * pow(t - 60, -0.0755148492)
            b = 255
        }
        func c(_ v: Double) -> Double { min(max(v, 0), 255) / 255 }
        return Color(red: c(r), green: c(g), blue: c(b))
    }
}

struct KelvinPicker: View {
    let title: String
    @Binding var kelvin: Double

    private let presets: [(String, Double)] = [
        ("Candle", 1900), ("Household", 2700), ("Tungsten", 3200), ("Fluoro", 4000),
        ("Daylight", 5600), ("Overcast", 6500), ("Shade", 7500),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Circle()
                    .fill(GelMath.color(kelvin: kelvin))
                    .frame(width: 18, height: 18)
                Text(String(format: "%.0f K", kelvin))
                    .font(.title3.bold().monospacedDigit())
            }
            Slider(value: $kelvin, in: 1800...10000, step: 50)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(presets.indices, id: \.self) { i in
                        let name = presets[i].0
                        let k = presets[i].1
                        Button { kelvin = k } label: {
                            Text("\(name) \(Int(k))")
                                .font(.caption)
                                .padding(.horizontal, 8).padding(.vertical, 5)
                                .background(abs(kelvin - k) < 1 ? Color.orange : Color.secondary.opacity(0.2),
                                            in: Capsule())
                                .foregroundStyle(abs(kelvin - k) < 1 ? Color.black : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct GelView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case find, apply
        var id: Self { self }
        var title: String { self == .find ? "Which gel do I need?" : "What does this gel do?" }
    }

    @AppStorage("gelMode") private var mode: Mode = .find
    @AppStorage("gelSource") private var source: Double = 3200
    @AppStorage("gelTarget") private var target: Double = 5600
    @State private var counts: [String: Int] = [:]

    private var applied: [Gel] {
        GelMath.gels.flatMap { gel in Array(repeating: gel, count: counts[gel.id, default: 0]) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Mode", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section("Your light") {
                    KelvinPicker(title: "Lamp colour temperature", kelvin: $source)
                }

                if mode == .find {
                    findSection
                } else {
                    applySection
                }

                Section {
                    EmptyView()
                } footer: {
                    Text("CTO (orange) makes light warmer and lower in Kelvin. CTB (blue) makes it cooler and higher. Gel values are LEE's; Rosco and other brands differ slightly. Light loss is approximate.")
                }
            }
            .navigationTitle("Gels")
        }
    }

    @ViewBuilder
    private var findSection: some View {
        Section("You want") {
            KelvinPicker(title: "Target colour temperature", kelvin: $target)
        }

        let needed = GelMath.mired(target) - GelMath.mired(source)
        Section {
            LabeledContent("Shift needed", value: String(format: "%+.0f mired", needed))
            let suggestions = GelMath.suggestions(source: source, target: target)
            if suggestions.isEmpty {
                Text("No gel needed: the lamp is already within a few Kelvin of the target.")
            }
            ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, combo in
                let result = GelMath.kelvin(GelMath.mired(source) + combo.shift)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(combo.name)
                            .font(index == 0 ? .headline : .body)
                        if index == 0 {
                            Text("BEST")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.orange, in: Capsule())
                                .foregroundStyle(.black)
                        }
                        Spacer()
                        Circle()
                            .fill(GelMath.color(kelvin: result))
                            .frame(width: 14, height: 14)
                        Text(String(format: "%.0f K", result))
                            .monospacedDigit()
                    }
                    Text(combo.codes + String(format: " · loses ≈ %.1f stops", combo.stops))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Gel it with")
        } footer: {
            Text("Mired is the unit gels are rated in. Gel shifts add up when you stack them. The Kelvin shown is what you get with that gel.")
        }
    }

    @ViewBuilder
    private var applySection: some View {
        Section("Gels on the lamp") {
            ForEach(GelMath.gels) { gel in
                Stepper(value: Binding(get: { counts[gel.id, default: 0] },
                                       set: { counts[gel.id] = $0 }),
                        in: 0...3) {
                    HStack {
                        Text(gel.name)
                        Text(gel.code).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        let n = counts[gel.id, default: 0]
                        if n > 0 { Text("×\(n)").bold().foregroundStyle(.orange) }
                    }
                }
            }
        }

        let shift = applied.reduce(0) { $0 + $1.mired }
        let stops = applied.reduce(0) { $0 + $1.stops }
        let result = GelMath.kelvin(GelMath.mired(source) + shift)
        Section("Result") {
            HStack {
                Circle().fill(GelMath.color(kelvin: result)).frame(width: 22, height: 22)
                Text(String(format: "%.0f K", result))
                    .font(.title.bold().monospacedDigit())
            }
            LabeledContent("Shift", value: String(format: "%+.0f mired", shift))
            LabeledContent("Light lost", value: String(format: "≈ %.1f stops", stops))
            if !applied.isEmpty {
                Button("Remove all gels", role: .destructive) { counts = [:] }
            }
        }
    }
}
