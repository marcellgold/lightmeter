import SwiftUI

struct SettingsView: View {
    @ObservedObject var meter: CameraMeter
    @Environment(\.dismiss) private var dismiss

    @AppStorage("thirdStops") private var thirdStops = true
    @AppStorage("filterStops") private var filterStops: Double = 0
    @AppStorage("calibration") private var calibration: Double = 0
    @AppStorage("film") private var film: ReciprocityProfile = .none
    @AppStorage("customP") private var customP: Double = 1.3

    @State private var referenceEV: Double = 12

    var body: some View {
        NavigationStack {
            Form {
                Section("Scale") {
                    Toggle("⅓-stop increments", isOn: $thirdStops)
                }

                Section {
                    Stepper(value: $filterStops, in: 0...20, step: 1.0 / 3) {
                        HStack {
                            Text("Filter factor")
                            Spacer()
                            Text(Format.stops(filterStops)).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Filter compensation")
                } footer: {
                    Text("For ND filters (ND8 = 3 stops, ND1000 = 10 stops) and B&W contrast filters (yellow ≈ 1, orange ≈ 2, red ≈ 3 stops).")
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
                    Text("For metered times longer than 1 s, the corrected time is metered time raised to the power p (Ilford's formula). Check your film's datasheet.")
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
                        Stepper(value: $referenceEV, in: -6...22, step: 0.1) {
                            HStack {
                                Text("Reference meter")
                                Spacer()
                                Text("EV " + Format.ev(referenceEV)).monospacedDigit()
                            }
                        }
                        Button("Match reference") {
                            calibration = ((referenceEV - raw) * 10).rounded() / 10
                        }
                    }
                    Button("Reset offset", role: .destructive) { calibration = 0 }
                } header: {
                    Text("Calibration")
                } footer: {
                    Text("Point the phone and a meter you trust at the same evenly lit, mid-tone subject. Set the reference meter's reading as EV at ISO 100, then tap Match reference. Repeat in bright and dim light to check it holds.")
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
