import SwiftUI

enum Priority: String, CaseIterable, Identifiable {
    case aperture, shutter
    var id: Self { self }
    var title: String { self == .aperture ? "Set aperture" : "Set shutter" }
}

struct ExposureResult {
    var primary: String
    var secondary: String
    var exact: String
    var warning: String?
    var reciprocity: String?
}

struct ContentView: View {
    @StateObject private var meter = CameraMeter()
    @Environment(\.scenePhase) private var scenePhase

    @AppStorage("iso") private var iso: Double = 400
    @AppStorage("priority") private var priority: Priority = .aperture
    @AppStorage("aperture") private var aperture: Double = 8
    @AppStorage("shutter") private var shutter: Double = 1.0 / 125
    @AppStorage("thirdStops") private var thirdStops = true
    @AppStorage("filterStops") private var filterStops: Double = 0
    @AppStorage("calibration") private var calibration: Double = 0
    @AppStorage("film") private var film: ReciprocityProfile = .none
    @AppStorage("customP") private var customP: Double = 1.3
    @AppStorage("spot") private var spot = false

    @State private var heldEV: Double?
    @State private var spotPoint: CGPoint?
    @State private var showSettings = false

    private var apertureScale: StopScale { .aperture(thirds: thirdStops) }
    private var shutterScale: StopScale { .shutter(thirds: thirdStops) }

    /// Calibrated EV at ISO 100 (held value if HOLD is on).
    private var ev100: Double? {
        guard let raw = heldEV ?? meter.ev100 else { return nil }
        return raw + calibration
    }

    var body: some View {
        VStack(spacing: 0) {
            preview
                .containerRelativeFrame(.vertical) { height, _ in height * 0.42 }
                .clipped()
            readout
                .padding(.horizontal, 20)
                .padding(.top, 14)
            Spacer(minLength: 8)
            controls
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
        }
        .background(Color.black.ignoresSafeArea())
        .sheet(isPresented: $showSettings) {
            SettingsView(meter: meter)
        }
        .sensoryFeedback(.impact, trigger: heldEV)
        .onAppear {
            meter.start()
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                meter.resume()
                UIApplication.shared.isIdleTimerDisabled = true
            case .background:
                meter.stop()
                UIApplication.shared.isIdleTimerDisabled = false
            default:
                break
            }
        }
    }

    // MARK: - Preview

    private var meteringModeBinding: Binding<Bool> {
        Binding(get: { spot }, set: { newValue in
            spot = newValue
            spotPoint = nil
            meter.setMeteringPoint(nil)
        })
    }

    private var preview: some View {
        GeometryReader { geo in
            ZStack {
                CameraPreview(session: meter.session) { viewPoint, devicePoint in
                    spot = true
                    spotPoint = viewPoint
                    meter.setMeteringPoint(devicePoint)
                }

                if spot {
                    Circle()
                        .stroke(Color.yellow, lineWidth: 2)
                        .frame(width: 64, height: 64)
                        .position(spotPoint ?? CGPoint(x: geo.size.width / 2, y: geo.size.height / 2))
                        .allowsHitTesting(false)
                } else {
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.white.opacity(0.45), lineWidth: 1)
                        .frame(width: geo.size.width * 0.55, height: geo.size.height * 0.55)
                        .allowsHitTesting(false)
                }

                statusOverlay

                VStack {
                    HStack {
                        Picker("Metering", selection: meteringModeBinding) {
                            Text("Center").tag(false)
                            Text("Spot").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 170)
                        Spacer()
                        Button { showSettings = true } label: {
                            Image(systemName: "gearshape.fill")
                                .font(.title3)
                                .padding(10)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .tint(.white)
                    }
                    .padding(12)
                    Spacer()
                    if spot && spotPoint == nil {
                        Text("Tap to meter a spot")
                            .font(.caption)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.bottom, 10)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var statusOverlay: some View {
        switch meter.status {
        case .starting:
            ProgressView().tint(.white)
        case .denied:
            VStack(spacing: 10) {
                Text("Camera access is needed to measure light.")
                    .multilineTextAlignment(.center)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        case .unavailable:
            Text("No back camera available.")
        case .running:
            EmptyView()
        }
    }

    // MARK: - Readout

    private var readout: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("EV")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                Text(ev100.map(Format.ev) ?? "--")
                    .font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
                    .foregroundStyle(heldEV != nil ? Color.orange : Color.white)
                Text("@ ISO 100")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                if heldEV != nil {
                    Label("HELD", systemImage: "lock.fill")
                        .font(.caption.bold())
                        .foregroundStyle(.orange)
                } else if meter.isAdjusting {
                    Text("adjusting…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if let r = result {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(r.primary)
                        .font(.system(size: 64, weight: .bold, design: .rounded).monospacedDigit())
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(r.secondary)
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                Text(r.exact)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                if let w = r.warning {
                    Label(w, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                if let rec = r.reciprocity {
                    Label(rec, systemImage: "film")
                        .font(.footnote)
                        .foregroundStyle(.yellow)
                }
            } else {
                Text("Metering…")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            if heldEV == nil, meter.rangeWarning != .none {
                Label(meter.rangeWarning == .tooDark
                      ? "Beyond the phone's low-light range, so the reading may be inaccurate"
                      : "Beyond the phone's bright-light range, so the reading may be inaccurate",
                      systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var result: ExposureResult? {
        guard let ev100 else { return nil }
        // EV for the chosen film speed, minus light lost to filters.
        let ev = ev100 + log2(iso / 100) - filterStops
        let p = film.exponent(custom: customP)

        switch priority {
        case .aperture:
            let n = apertureScale.nearest(aperture)
            let t = ExposureMath.shutter(ev: ev, aperture: n)
            var r = ExposureResult(primary: "", secondary: "at " + Format.fNumber(n),
                                   exact: "exact " + Format.duration(t))
            let fastest = shutterScale.values.first!
            if t < fastest * pow(2, -1.0 / 6) {
                r.primary = Format.duration(fastest)
                r.warning = "Too bright: stop down or add ND"
            } else if t > shutterScale.values.last! {
                r.primary = Format.duration(t)
            } else {
                r.primary = shutterScale.label(t)
            }
            if p > 1, t > 1 {
                r.reciprocity = "Reciprocity corrected: expose \(Format.duration(ExposureMath.reciprocity(t, p: p)))"
            }
            return r

        case .shutter:
            let t = shutterScale.nearest(shutter)
            let n = ExposureMath.aperture(ev: ev, shutter: t)
            var r = ExposureResult(primary: apertureScale.label(n),
                                   secondary: "at " + Format.duration(t),
                                   exact: "exact " + Format.fNumber(n, precise: true))
            if n < apertureScale.values.first! * pow(2, -1.0 / 12) {
                r.warning = "Too dark: use a slower shutter speed"
            } else if n > apertureScale.values.last! * pow(2, 1.0 / 12) {
                r.warning = "Too bright: faster shutter or add ND"
            }
            if p > 1, t > 1 {
                r.reciprocity = "Reciprocity corrected: expose \(Format.duration(ExposureMath.reciprocity(t, p: p))) instead of \(Format.duration(t))"
            }
            return r
        }
    }

    // MARK: - Controls

    private var controls: some View {
        VStack(spacing: 14) {
            Picker("Mode", selection: $priority) {
                ForEach(Priority.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 0) {
                StopControl(title: "ISO", scale: .iso, value: $iso)
                Divider().frame(height: 44)
                if priority == .aperture {
                    StopControl(title: "Aperture", scale: apertureScale, value: $aperture)
                } else {
                    StopControl(title: "Shutter", scale: shutterScale, value: $shutter)
                }
            }

            if !activeExtras.isEmpty {
                Text(activeExtras)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button {
                heldEV = heldEV == nil ? meter.ev100 : nil
            } label: {
                Text(heldEV == nil ? "HOLD" : "RELEASE")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(heldEV == nil ? .orange : .gray)
            .disabled(meter.ev100 == nil)
        }
    }

    private var activeExtras: String {
        var parts: [String] = []
        if filterStops > 0 { parts.append("Filter +" + Format.stops(filterStops)) }
        if film != .none { parts.append(film.name + " reciprocity") }
        if abs(calibration) >= 0.05 { parts.append("Cal " + Format.signed(calibration) + " EV") }
        return parts.joined(separator: " · ")
    }
}

/// "‹ value ›" control: step with the chevrons or tap the value for a full list.
struct StopControl: View {
    let title: String
    let scale: StopScale
    @Binding var value: Double

    private var index: Binding<Int> {
        Binding(get: { scale.nearestIndex(value) }, set: { value = scale.values[$0] })
    }

    var body: some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 4) {
                Button { value = scale.stepped(value, by: -1) } label: {
                    Image(systemName: "chevron.left").frame(width: 36, height: 40)
                }
                Menu {
                    Picker(title, selection: index) {
                        ForEach(scale.values.indices, id: \.self) { i in
                            Text(scale.format(scale.values[i])).tag(i)
                        }
                    }
                } label: {
                    Text(scale.label(value))
                        .font(.title2.bold().monospacedDigit())
                        .foregroundStyle(.white)
                        .frame(minWidth: 84)
                }
                Button { value = scale.stepped(value, by: 1) } label: {
                    Image(systemName: "chevron.right").frame(width: 36, height: 40)
                }
            }
            .tint(.orange)
        }
        .frame(maxWidth: .infinity)
    }
}
