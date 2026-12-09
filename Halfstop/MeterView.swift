import SwiftUI

enum Priority: String, CaseIterable, Identifiable {
    case aperture, shutter
    var id: Self { self }
    var title: String { self == .aperture ? "Set aperture" : "Set shutter" }
}

enum MeterMode: String, CaseIterable, Identifiable {
    case film, cine
    var id: Self { self }
    var title: String { self == .film ? "Film / Stills" : "Cine / Video" }
}

enum CinePriority: String, CaseIterable, Identifiable {
    case tStop, nd
    var id: Self { self }
    var title: String { self == .tStop ? "Get T-stop" : "Get ND" }
}

struct ExposureResult {
    var primary: String
    var secondary: String
    var exact: String
    var warning: String?
    var reciprocity: String?
}

struct MeterView: View {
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
    @AppStorage("meterMode") private var mode: MeterMode = .film
    @AppStorage("cinePriority") private var cinePriority: CinePriority = .tStop
    @AppStorage("ei") private var ei: Double = 800
    @AppStorage("fps") private var fps: Double = 24
    @AppStorage("angle") private var angle: Double = 180
    @AppStorage("videoShutter") private var videoShutter: Double = 1.0 / 50
    @AppStorage("useAngle") private var useAngle = true
    @AppStorage("targetT") private var targetT: Double = 2.8

    @State private var heldEV: Double?
    @State private var spotPoint: CGPoint?
    @State private var showSettings = false
    @State private var showLadder = false
    @State private var isVisible = false
    @State private var pinchStartZoom: Double = 1

    private var apertureScale: StopScale { .aperture(thirds: thirdStops) }
    private var shutterScale: StopScale { .shutter(thirds: thirdStops) }
    private var tStopScale: StopScale { .aperture(thirds: thirdStops, prefix: "T") }

    /// Cine exposure time in seconds, from shutter angle or shutter speed.
    private var cineShutterTime: Double {
        useAngle
            ? StopScale.shutterAngle.nearest(angle) / 360 / StopScale.fps.nearest(fps)
            : StopScale.videoShutter.nearest(videoShutter)
    }

    /// Calibrated EV at ISO 100 (held value if HOLD is on).
    private var ev100: Double? {
        guard let raw = heldEV ?? meter.ev100 else { return nil }
        return raw + calibration
    }

    var body: some View {
        VStack(spacing: 0) {
            preview
                .containerRelativeFrame(.vertical) { height, _ in height * (mode == .cine ? 0.34 : 0.42) }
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
        .sheet(isPresented: $showLadder) {
            NavigationStack {
                StopLadderView(highlight: ladderHighlight, prefix: mode == .cine ? "T" : "f/")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { showLadder = false }
                        }
                    }
            }
            .presentationDetents([.medium, .large])
        }
        .sensoryFeedback(.impact, trigger: heldEV)
        .onAppear {
            isVisible = true
            meter.start()
            meter.setMetering(spot: spot, at: nil)
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            isVisible = false
            meter.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: scenePhase) { _, phase in
            guard isVisible else { return }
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
            meter.setMetering(spot: newValue, at: nil)
        })
    }

    private var preview: some View {
        GeometryReader { geo in
            ZStack {
                CameraPreview(session: meter.session,
                              onLayer: { meter.attach($0) },
                              onTap: { viewPoint in
                                  spot = true
                                  spotPoint = viewPoint
                                  meter.setMetering(spot: true, at: viewPoint)
                              },
                              onPinch: { scale, state in
                                  if state == .began { pinchStartZoom = meter.zoom }
                                  meter.setZoom(pinchStartZoom * Double(scale))
                              })

                if spot {
                    Circle()
                        .stroke(Color.yellow, lineWidth: 2)
                        .frame(width: CameraMeter.spotDiameter, height: CameraMeter.spotDiameter)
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
                        Button { showLadder = true } label: {
                            Image(systemName: "list.number")
                                .font(.title3)
                                .padding(10)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .tint(.white)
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
                        Text("Tap to meter a spot · pinch to zoom")
                            .font(.caption)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                            .allowsHitTesting(false)
                    }
                    zoomBar
                        .padding(.bottom, 10)
                }
            }
        }
    }

    private var zoomBar: some View {
        HStack(spacing: 8) {
            ForEach([1.0, 2.0, 5.0, 10.0], id: \.self) { z in
                let selected = abs(meter.zoom - z) < 0.05
                Button {
                    meter.setZoom(z)
                } label: {
                    Text(selected ? String(format: "%.0f×", z) : String(format: "%.0f", z))
                        .font(.caption.bold().monospacedDigit())
                        .frame(width: 34, height: 34)
                        .background(selected ? Color.orange.opacity(0.9) : Color.black.opacity(0.5),
                                    in: Circle())
                        .foregroundStyle(selected ? Color.black : Color.white)
                }
                .disabled(z > meter.maxZoom + 0.01)
            }
            if !([1.0, 2.0, 5.0, 10.0].contains { abs(meter.zoom - $0) < 0.05 }) {
                Text(String(format: "%.1f×", meter.zoom))
                    .font(.caption.bold().monospacedDigit())
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(Color.orange.opacity(0.9), in: Capsule())
                    .foregroundStyle(.black)
            }
            if spot {
                Text(String(format: "Spot %.1f°", meter.spotAngle))
                    .font(.caption.monospacedDigit())
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
            }
        }
    }

    /// The stop to highlight on the ladder sheet.
    private var ladderHighlight: Double? {
        guard let ev100 else { return mode == .film && priority == .aperture ? aperture : nil }
        if mode == .cine {
            let ev = ev100 + log2(ei / 100) - filterStops
            return ExposureMath.aperture(ev: ev, shutter: cineShutterTime)
        }
        if priority == .shutter {
            let ev = ev100 + log2(iso / 100) - filterStops
            return ExposureMath.aperture(ev: ev, shutter: shutterScale.nearest(shutter))
        }
        return apertureScale.nearest(aperture)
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

            if heldEV == nil, meter.spotClipped {
                Label("Spot is too bright or too dark compared with the rest of the frame, so the reading may be limited",
                      systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(.red)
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
        if mode == .cine { return cineResult(ev100: ev100) }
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

    private func cineResult(ev100: Double) -> ExposureResult {
        let ev = ev100 + log2(ei / 100) - filterStops
        let t = cineShutterTime
        let n = ExposureMath.aperture(ev: ev, shutter: t)
        let shutterText = useAngle
            ? "\(StopScale.shutterAngle.label(angle)) @ \(StopScale.fps.label(fps)) fps"
            : "\(Format.duration(t)) @ \(StopScale.fps.label(fps)) fps"

        switch cinePriority {
        case .tStop:
            var r = ExposureResult(primary: tStopScale.label(n), secondary: shutterText,
                                   exact: Format.cineStop(n) + "  ·  exact " + Format.fNumber(n, precise: true, prefix: "T")
                                       + "  ·  shutter " + Format.duration(t))
            if n < tStopScale.values.first! * pow(2, -1.0 / 12) {
                r.warning = "Too dark: raise EI, lower frame rate or open the shutter angle"
            } else if n > 16 {
                // Suggest the ND that brings the exposure back to a usable T-stop.
                let stops = 2 * log2(n / 5.6)
                r.warning = "Bright: about \(Format.ndDensity(stops)) (\(Format.stops(stops))) gets you to T5.6"
            }
            return r

        case .nd:
            let target = tStopScale.nearest(targetT)
            let stops = 2 * log2(n / target)   // light to remove
            let extra = filterStops > 0 ? " more" : ""
            var r = ExposureResult(primary: "", secondary: "for " + tStopScale.label(target),
                                   exact: "meter reads " + Format.fNumber(n, precise: true, prefix: "T")
                                       + "  ·  " + shutterText)
            if stops < 1.0 / 6 && stops > -1.0 / 6 {
                r.primary = "No ND"
            } else if stops > 0 {
                r.primary = Format.ndDensity(stops)
                r.exact = Format.stops(stops) + extra + " of ND  ·  " + r.exact
            } else {
                r.primary = "No ND"
                r.warning = "Under by \(Format.stops(-stops)): open up, raise EI or add light"
            }
            return r
        }
    }

    // MARK: - Controls

    private var controls: some View {
        VStack(spacing: 12) {
            Picker("Meter", selection: $mode) {
                ForEach(MeterMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            if mode == .film {
                filmControls
            } else {
                cineControls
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

    private var filmControls: some View {
        VStack(spacing: 10) {
            Picker("Solve for", selection: $priority) {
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
        }
    }

    private var cineControls: some View {
        VStack(spacing: 10) {
            Picker("Solve for", selection: $cinePriority) {
                ForEach(CinePriority.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            HStack(spacing: 0) {
                StopControl(title: "EI", scale: .iso, value: $ei)
                Divider().frame(height: 44)
                StopControl(title: "FPS", scale: .fps, value: $fps)
            }
            HStack(spacing: 0) {
                if useAngle {
                    StopControl(title: "Shutter angle", scale: .shutterAngle, value: $angle)
                } else {
                    StopControl(title: "Shutter", scale: .videoShutter, value: $videoShutter)
                }
                if cinePriority == .nd {
                    Divider().frame(height: 44)
                    StopControl(title: "Target", scale: tStopScale, value: $targetT)
                }
            }
        }
    }

    private var activeExtras: String {
        var parts: [String] = []
        if filterStops > 0 {
            parts.append(mode == .cine ? "ND on lens " + Format.ndDensity(filterStops)
                                       : "Filter +" + Format.stops(filterStops))
        }
        if mode == .film, film != .none { parts.append(film.name + " reciprocity") }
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
