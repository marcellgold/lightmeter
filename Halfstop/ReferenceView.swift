import SwiftUI

struct ReferenceView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("Cheat sheets") {
                    NavigationLink { StopLadderView(highlight: nil, prefix: "T") } label: {
                        Label("T-stop / f-stop ladder", systemImage: "list.number")
                    }
                    NavigationLink { NDTableView() } label: {
                        Label("ND filters", systemImage: "circle.lefthalf.filled")
                    }
                    NavigationLink { ShutterAngleView() } label: {
                        Label("Shutter angle ↔ speed", systemImage: "circle.dashed")
                    }
                    NavigationLink { EVGuideView() } label: {
                        Label("EV: how bright is it?", systemImage: "sun.max")
                    }
                }
                Section("Learn") {
                    NavigationLink { GlossaryView() } label: {
                        Label("Glossary: what do these words mean?", systemImage: "questionmark.circle")
                    }
                }
            }
            .navigationTitle("Reference")
        }
    }
}

// MARK: - Stop ladder

struct StopLadderView: View {
    /// A reading to mark on the ladder (aperture / T-stop), if any.
    let highlight: Double?
    let prefix: String

    private var highlightRow: Int? {
        guard let h = highlight, h > 0, h.isFinite else { return nil }
        let row = Int((2 * log2(h) + 0.05).rounded(.down))
        return (0..<StopLadder.full.count).contains(row) ? row : nil
    }

    var body: some View {
        List {
            Section {
                if let h = highlight {
                    HStack {
                        Text("Your reading")
                        Spacer()
                        Text(Format.cineStop(h, prefix: prefix))
                            .font(.headline.monospacedDigit())
                            .foregroundStyle(.orange)
                    }
                }
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
                    GridRow {
                        Text("Full stop").font(.caption.bold())
                        Text("+⅓").font(.caption.bold())
                        Text("+⅔").font(.caption.bold())
                        Text("+½").font(.caption.bold())
                    }
                    .foregroundStyle(.secondary)
                    Divider()
                    ForEach(StopLadder.full.indices, id: \.self) { i in
                        let marked = i == highlightRow
                        GridRow {
                            Text(Format.fNumber(StopLadder.full[i], prefix: prefix))
                                .font(.title3.bold().monospacedDigit())
                                .foregroundStyle(marked ? Color.orange : Color.primary)
                            ForEach(0..<2, id: \.self) { j in
                                let thirds = StopLadder.thirds[i]
                                Text(j < thirds.count ? Format.fNumber(thirds[j], prefix: prefix) : "")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            Text(StopLadder.halves[i] > 0 ? Format.fNumber(StopLadder.halves[i], prefix: prefix) : "")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                        .background(marked ? Color.orange.opacity(0.15) : Color.clear)
                    }
                }
                .padding(.vertical, 6)
            } footer: {
                Text("Going down the list, each full stop lets in half as much light as the one above it, and the number gets about 1.4× bigger. Lenses and cameras usually step in ⅓ stops. On set, a reading like \"T2.8 +4/10\" means 4 tenths of a stop past T2.8 towards T4.")
            }
        }
        .navigationTitle("Stop ladder")
    }
}

// MARK: - ND filters

struct NDTableView: View {
    private let rows: [(density: String, stops: String, factor: String, light: String)] = [
        ("0.3", "1", "ND2", "50%"), ("0.6", "2", "ND4", "25%"), ("0.9", "3", "ND8", "12.5%"),
        ("1.2", "4", "ND16", "6%"), ("1.5", "5", "ND32", "3%"), ("1.8", "6", "ND64", "1.6%"),
        ("2.1", "7", "ND128", "0.8%"), ("2.4", "8", "ND256", "0.4%"), ("3.0", "10", "ND1000", "0.1%"),
    ]

    var body: some View {
        List {
            Section {
                Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 10) {
                    GridRow {
                        Text("Cine (ND)")
                        Text("Stops")
                        Text("Photo")
                        Text("Light let through")
                    }
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    Divider()
                    ForEach(rows.indices, id: \.self) { i in
                        GridRow {
                            Text("ND " + rows[i].density).bold()
                            Text(rows[i].stops)
                            Text(rows[i].factor)
                            Text(rows[i].light).foregroundStyle(.secondary)
                        }
                        .monospacedDigit()
                    }
                }
                .padding(.vertical, 6)
            } footer: {
                Text("Cinema NDs are marked in density (0.3 per stop); photo NDs by how much they divide the light (ND8 = ÷8 = 3 stops). They're the same filters with different labels. Stacked filters add up: ND 0.6 + ND 0.9 = ND 1.5 = 5 stops.")
            }
        }
        .navigationTitle("ND filters")
    }
}

// MARK: - Shutter angle

struct ShutterAngleView: View {
    private let angles: [Double] = [360, 270, 180, 172.8, 144, 90, 45]
    private let rates: [Double] = [24, 25, 30, 50, 60]

    var body: some View {
        List {
            Section {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                    GridRow {
                        Text("Angle")
                        ForEach(rates, id: \.self) { Text(String(format: "%g fps", $0)) }
                    }
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
                    Divider()
                    ForEach(angles, id: \.self) { a in
                        GridRow {
                            Text(String(format: "%g°", a)).bold()
                            ForEach(rates, id: \.self) { r in
                                Text("1/\(Int((360 / a * r).rounded()))")
                                    .foregroundStyle(a == 180 ? Color.orange : Color.primary)
                            }
                        }
                        .monospacedDigit()
                        .font(.callout)
                    }
                }
                .padding(.vertical, 6)
            } footer: {
                Text("Shutter speed = angle ÷ 360 ÷ frame rate. 180° (orange) is the standard look: motion blur that feels natural. Smaller angles look sharper and choppier; 172.8° or 144° avoid flicker from 50 Hz lights when shooting at 24 fps.")
            }
        }
        .navigationTitle("Shutter angle")
    }
}

// MARK: - EV guide

struct EVGuideView: View {
    private let rows: [(ev: Int, scene: String)] = [
        (16, "Bright sun on snow or sand"),
        (15, "Bright sun, clear sky (\"Sunny 16\")"),
        (14, "Hazy sun, soft shadows"),
        (13, "Bright overcast"),
        (12, "Overcast, no shadows"),
        (11, "Open shade / sunset"),
        (10, "Just after sunset"),
        (9, "Bright stage, neon signs"),
        (8, "Bright interior, shop windows"),
        (7, "Office, school"),
        (6, "Home interior, daytime"),
        (5, "Home at night"),
        (3, "Floodlit building, candlelight close up"),
        (1, "Lit street at night"),
        (-2, "Full moon landscape"),
    ]

    var body: some View {
        List {
            Section {
                ForEach(rows.indices, id: \.self) { i in
                    HStack {
                        Text("EV \(rows[i].ev)")
                            .font(.headline.monospacedDigit())
                            .frame(width: 70, alignment: .leading)
                        Text(rows[i].scene)
                    }
                }
            } footer: {
                Text("Typical readings at ISO 100. Each step of 1 EV is twice (or half) as much light. Useful for checking the meter makes sense.")
            }
        }
        .navigationTitle("EV guide")
    }
}

// MARK: - Glossary

struct GlossaryView: View {
    private let entries: [(term: String, text: String)] = [
        ("Stop",
         "The basic unit of light. One stop more = twice as much light; one stop less = half. Aperture, shutter, ISO and ND are all counted in stops, so they trade against each other: open up 1 stop and use a 1 stop faster shutter, and the exposure stays the same."),
        ("EV (Exposure Value)",
         "A single number for how bright the scene is. The meter measures EV and turns it into settings for you. Higher EV = brighter: sunny day ≈ EV 15, living room at night ≈ EV 5. 1 EV = 1 stop. The app always shows EV at ISO 100 so the numbers are comparable."),
        ("f-stop",
         "The lens opening (aperture). Small number = big opening = more light and blurrier background. f/2.8 lets in twice as much light as f/4."),
        ("T-stop",
         "Like an f-stop, but measured by how much light really gets through the lens, which is why cine lenses use it. For metering you use them the same way; T-stops are just more exact between different lenses."),
        ("ISO / EI",
         "How sensitive the film or sensor is. Double the ISO = needs one stop less light. On cinema cameras it's called EI (Exposure Index)."),
        ("Shutter angle",
         "How cinema cameras describe shutter speed: the part of each frame's time the shutter is open. 180° at 24 fps = 1/48 s."),
        ("ND filter",
         "Neutral density: grey glass that cuts light without changing colour. Lets you keep a wide aperture or the right shutter in bright light."),
        ("Reflected vs. spot metering",
         "This app measures the light bouncing off the subject (reflected). It assumes what it sees is mid-grey, so a white wall will be shown darker and a black coat lighter than real. Spot metering measures only a small area, so you choose exactly what to measure."),
        ("Reciprocity failure (film)",
         "Normally, double the time = double the light. Film stops following that rule in long exposures (over about 1 second): it gets less sensitive, so it needs extra time. A metered 10 s on HP5+ really needs about 20 s. Digital sensors don't have this problem, so it's only used in Film mode."),
        ("Calibration",
         "Every phone camera is slightly different. Calibrating means measuring the same grey card with the phone and a camera or meter you trust, and letting the app store the small difference so its readings match."),
        ("Colour temperature (Kelvin)",
         "How orange or blue light is. Candle ≈ 1900 K, tungsten lamp 3200 K, daylight 5600 K, shade 7500 K. Lower = warmer/orange, higher = cooler/blue."),
        ("CTO / CTB gels",
         "Colour Temperature Orange / Blue. Sheets of coloured plastic in front of a lamp. CTB turns tungsten towards daylight, CTO turns daylight towards tungsten. Fractions (½, ¼, ⅛) are weaker versions."),
        ("Mired",
         "The unit gels are rated in: 1,000,000 ÷ Kelvin. Gels shift by a fixed number of mireds whatever the lamp, and stacked gels simply add up, which is why the calculator works in mireds."),
        ("Anamorphic squeeze",
         "Anamorphic lenses squeeze a wider view onto the sensor; it is stretched back out in post. A 2× squeeze sees twice as wide as a normal lens of the same focal length."),
        ("Crop factor / full-frame equivalent",
         "Smaller sensors see a narrower view with the same lens. \"Like on full frame\" tells you which lens would give the same view on a 36 × 24 mm sensor."),
    ]

    var body: some View {
        List {
            ForEach(entries.indices, id: \.self) { i in
                DisclosureGroup {
                    Text(entries[i].text)
                        .font(.callout)
                        .padding(.vertical, 4)
                } label: {
                    Text(entries[i].term).font(.headline)
                }
            }
        }
        .navigationTitle("Glossary")
    }
}
