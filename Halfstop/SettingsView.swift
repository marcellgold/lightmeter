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
                Section {
                    Toggle("⅓-stop steps", isOn: $thirdStops)
                } header: {
                    Text("Steps")
                } footer: {
                    Text("On: settings move in ⅓ stops (f/5.6, 6.3, 7.1, 8…), like most modern cameras and cine lenses. Off: full stops only (f/5.6, 8, 11…).")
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
                    Text("Filters on the lens")
                } footer: {
                    Text("Light lost to filters already on the lens or in the camera (internal ND). The meter adds this back for you. ND 0.3 = 1 stop, ND 0.6 = 2, ND 0.9 = 3. Black & white filters: yellow ≈ 1, orange ≈ 2, red ≈ 3 stops.")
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
                    Text("Long exposures on film (reciprocity)")
                } footer: {
                    Text("Film gets less sensitive in exposures longer than about 1 second, so it needs extra time. Pick your film and the meter shows the corrected time. Film mode only; digital cameras don't need this.")
                }

                Section {
                    Stepper(value: $calibration, in: -5...5, step: 0.1) {
                        HStack {
                            Text("Correction")
                            Spacer()
                            Text(Format.signed(calibration) + " EV").foregroundStyle(.secondary)
                        }
                    }
                    if let raw = meter.ev100 {
                        HStack {
                            Text("This phone reads")
                            Spacer()
                            Text("EV " + Format.ev(raw + calibration))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Picker("Compare with", selection: $useCameraSettings) {
                            Text("A camera").tag(true)
                            Text("A light meter (EV)").tag(false)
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
                                Text("Camera's correct exposure")
                                Spacer()
                                Text("EV " + Format.ev(cameraReferenceEV)).monospacedDigit()
                            }
                        } else {
                            Stepper(value: $referenceEV, in: -6...22, step: 0.1) {
                                HStack {
                                    Text("Light meter says")
                                    Spacer()
                                    Text("EV " + Format.ev(referenceEV)).monospacedDigit()
                                }
                            }
                        }
                        Button("Match the phone to this") {
                            let reference = useCameraSettings ? cameraReferenceEV : referenceEV
                            let base = meter.calibrateToCurrentView() ?? raw
                            calibration = ((reference - base) * 10).rounded() / 10
                        }
                    }
                    Button("Reset correction", role: .destructive) { calibration = 0 }
                } header: {
                    Text("Calibration")
                } footer: {
                    Text("Makes this phone agree with a camera or meter you trust. 1) Point the phone (Center mode) and your camera at the same evenly lit grey card. 2) Set the camera so the card is correctly exposed (exposure meter at 0, or 18% grey on false colour). 3) Enter those camera settings above. 4) While the phone still sees the card, tap Match.")
                }

                Section {
                    DisclosureGroup("What the phone camera is doing") {
                        LabeledContent("Phone lens", value: Format.fNumber(meter.cameraAperture, precise: true))
                        LabeledContent("Phone shutter", value: Format.duration(meter.cameraShutter))
                        LabeledContent("Phone ISO", value: String(format: "%.0f", meter.cameraISO))
                        LabeledContent("Exposure error", value: Format.signed(meter.cameraOffset) + " EV")
                    }
                } header: {
                    Text("Advanced")
                } footer: {
                    Text("The phone's own camera settings that the reading is calculated from. Only useful for troubleshooting.")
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
