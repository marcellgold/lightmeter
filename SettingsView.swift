import SwiftUI

struct SettingsView: View {
    @ObservedObject var meter: CameraMeter
    @Environment(\.dismiss) private var dismiss

    @AppStorage("thirdStops") private var thirdStops = true
    @AppStorage("filterStops") private var filterStops: Double = 0
    @AppStorage("calibration") private var calibration: Double = 0
    @AppStorage("film") private var film: ReciprocityProfile = .none
    @AppStorage("customP") private var customP: Double = 1.3

    @AppStorage("useAngle") private var useAngle = true

    @State private var referenceEV: Double = 12
    @State private var useCameraSettings = true
    @State private var refISO: Double = 100
    @State private var refAperture: Double = 8
    @State private var refShutter: Double = 1.0 / 125

    /// EV at ISO 100 implied by a camera's correctly-exposed settings.
    private var cameraReferenceEV: Double {
        log2(refAperture * refAperture / refShutter) - log2(refISO / 100)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Scale") {
                    Toggle("⅓-stop increments", isOn: $thirdStops)
                }

                Section {
                    Picker("Shutter", selection: $useAngle) {
                        Text("Angle (°)").tag(true)
                        Text("Speed (1/x)").tag(false)
                    }
                } header: {
                    Text("Cine / Video")
                } footer: {
                    Text("Cinema cameras usually use shutter angle (180° = half the frame time). Many video cameras use shutter speed instead.")
                }

                Section {
                    Stepper(value: $filterStops, in: 0...20, step: 1.0 / 3) {
                        HStack {
                            Text("Filter factor")
                            Spacer()
                            Text(Format.stops(filterStops) + (filterStops > 0 ? " · " + Format.ndDensity(filterStops) : ""))
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Filter compensation")
                } footer: {
                    Text("Filters already on the lens or set in the camera (e.g. internal ND). ND 0.3 = 1 stop, ND 0.9 = 3 stops, ND8 = 3 stops, ND1000 = 10 stops. B&W filters: yellow ≈ 1, orange ≈ 2, red ≈ 3 stops.")
                }

                Section {
                    Picker("Film", selection: $film) {
                        ForEach(ReciprocityProfile.allCases) { Text($0.name).tag($0) }
                    }
                    if film == .custom {
                        Stepper(value: $customP, in: 1.0...2.0, step: 0.01) {
                            Text("Exponent p = \(customP, specifier: "%.2f")")
                        }
                    }
                } header: {
                    Text("Film reciprocity")
                } footer: {
                    Text("Film mode only. For metered times longer than 1 s, the corrected time is metered time raised to the power p (Ilford's formula). Check your film's datasheet.")
                }

                Section {
                    Stepper(value: $calibration, in: -5...5, step: 0.1) {
                        HStack {
                            Text("Offset")
                            Spacer()
                            Text(Format.signed(calibration) + " EV").foregroundStyle(.secondary)
                        }
                    }
                    if let raw = meter.ev100 {
                        HStack {
                            Text("Phone reads now")
                            Spacer()
                            Text("EV " + Format.ev(raw + calibration))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Picker("Reference", selection: $useCameraSettings) {
                            Text("Camera settings").tag(true)
                            Text("EV value").tag(false)
                        }
                        .pickerStyle(.segmented)
                        if useCameraSettings {
                            Picker("ISO / EI", selection: $refISO) {
                                ForEach(StopScale.iso.values, id: \.self) { Text(StopScale.iso.format($0)).tag($0) }
                            }
                            Picker("Aperture", selection: $refAperture) {
                                let scale = StopScale.aperture(thirds: true)
                                ForEach(scale.values, id: \.self) { Text(scale.format($0)).tag($0) }
                            }
                            Picker("Shutter", selection: $refShutter) {
                                let scale = StopScale.shutter(thirds: true)
                                ForEach(scale.values, id: \.self) { Text(scale.format($0)).tag($0) }
                            }
                            HStack {
                                Text("Camera says")
                                Spacer()
                                Text("EV " + Format.ev(cameraReferenceEV)).monospacedDigit()
                            }
                        } else {
                            Stepper(value: $referenceEV, in: -6...22, step: 0.1) {
                                HStack {
                                    Text("Reference meter")
                                    Spacer()
                                    Text("EV " + Format.ev(referenceEV)).monospacedDigit()
                                }
                            }
                        }
                        Button("Match reference") {
                            let reference = useCameraSettings ? cameraReferenceEV : referenceEV
                            calibration = ((reference - raw) * 10).rounded() / 10
                        }
                    }
                    Button("Reset offset", role: .destructive) { calibration = 0 }
                } header: {
                    Text("Calibration")
                } footer: {
                    Text("Fill the phone's view and the reference with the same evenly lit grey card. Enter the settings that give a correct exposure of the card on your camera (meter at zero, or 18% grey on false colour / waveform), or a handheld meter's EV at ISO 100, then tap Match reference.")
                }

                Section("Camera values (diagnostics)") {
                    LabeledContent("Lens", value: Format.fNumber(meter.cameraAperture, precise: true))
                    LabeledContent("Shutter", value: Format.duration(meter.cameraShutter))
                    LabeledContent("ISO", value: String(format: "%.0f", meter.cameraISO))
                    LabeledContent("Target offset", value: Format.signed(meter.cameraOffset) + " EV")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear {
                if let raw = meter.ev100 {
                    referenceEV = ((raw + calibration) * 10).rounded() / 10
                }
            }
        }
    }
}
