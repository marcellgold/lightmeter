import AVFoundation
import SwiftUI

struct FramingView: View {
    @AppStorage("frameCamera") private var cameraID = "alexaminilf"
    @AppStorage("frameMode") private var modeIndex = 0
    @AppStorage("frameCustomW") private var customW: Double = 36
    @AppStorage("frameCustomH") private var customH: Double = 24
    @AppStorage("frameAspect") private var aspect: Double = 0
    @AppStorage("frameSqueeze") private var squeeze: Double = 1
    @AppStorage("frameFocal") private var focal: Double = 35
    @AppStorage("frameKit") private var kit = "18,25,35,50,85"

    @State private var showViewfinder = false

    private var camera: CameraBody? { SensorDatabase.camera(id: cameraID) }

    private var mode: SensorMode {
        if let c = camera { return c.modes[min(max(modeIndex, 0), c.modes.count - 1)] }
        return SensorMode(name: String(format: "%.2f × %.2f mm", customW, customH),
                          width: max(customW, 1), height: max(customH, 1))
    }

    private var cameraName: String { camera?.fullName ?? "Custom sensor" }

    private var aspectName: String {
        SensorDatabase.aspectRatios.first { abs($0.value - aspect) < 0.001 }?.name ?? "Full sensor"
    }

    private var kitLenses: [Double] {
        kit.split(separator: ",").compactMap { Double($0) }.sorted()
    }

    private func frame(focal f: Double) -> Framing.Frame {
        Framing.frame(sensorW: mode.width, sensorH: mode.height, focal: f, squeeze: squeeze, aspect: aspect)
    }

    private func toggleKit(_ f: Double) {
        var lenses = kitLenses
        if let i = lenses.firstIndex(of: f) { lenses.remove(at: i) } else { lenses.append(f) }
        kit = lenses.sorted().map { String(format: "%g", $0) }.joined(separator: ",")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Camera") {
                    Picker("Camera", selection: $cameraID) {
                        ForEach(SensorDatabase.cameras) { Text($0.fullName).tag($0.id) }
                        Text("Custom sensor size").tag(SensorDatabase.customID)
                    }
                    .onChange(of: cameraID) { _, _ in modeIndex = 0 }

                    if let c = camera, c.modes.count > 1 {
                        Picker("Sensor mode", selection: $modeIndex) {
                            ForEach(c.modes.indices, id: \.self) { Text(c.modes[$0].name).tag($0) }
                        }
                    }
                    if camera == nil {
                        LabeledContent("Width (mm)") {
                            TextField("Width", value: $customW, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                        }
                        LabeledContent("Height (mm)") {
                            TextField("Height", value: $customH, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    LabeledContent("Sensor area", value: String(format: "%.2f × %.2f mm", mode.width, mode.height))
                }

                Section("Lens & frame") {
                    Picker("Focal length", selection: $focal) {
                        ForEach(SensorDatabase.focalLengths, id: \.self) {
                            Text(String(format: "%g mm", $0)).tag($0)
                        }
                    }
                    Picker("Anamorphic squeeze", selection: $squeeze) {
                        ForEach(SensorDatabase.squeezes, id: \.self) {
                            Text($0 == 1 ? "None (spherical)" : String(format: "%g×", $0)).tag($0)
                        }
                    }
                    Picker("Frame lines", selection: $aspect) {
                        ForEach(SensorDatabase.aspectRatios.indices, id: \.self) { i in
                            Text(SensorDatabase.aspectRatios[i].name).tag(SensorDatabase.aspectRatios[i].value)
                        }
                    }
                }

                Section {
                    let f = frame(focal: focal)
                    LabeledContent("Horizontal", value: Framing.degrees(f.horizontal))
                    LabeledContent("Vertical", value: Framing.degrees(f.vertical))
                    LabeledContent("Like on full frame", value: String(format: "≈ %.0f mm", Framing.fullFrameEquivalent(f)))
                    LabeledContent("Recorded area", value: String(format: "%.2f × %.2f mm", f.width / squeeze, f.height))
                } header: {
                    Text("Angle of view")
                } footer: {
                    Text("\"Like on full frame\" is the focal length that gives the same horizontal view on a 36 × 24 mm sensor.")
                }

                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 52))], spacing: 8) {
                        ForEach(SensorDatabase.focalLengths, id: \.self) { f in
                            let on = kitLenses.contains(f)
                            Button { toggleKit(f) } label: {
                                Text(String(format: "%g", f))
                                    .font(.callout.monospacedDigit())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 6)
                                    .background(on ? Color.orange : Color.secondary.opacity(0.2),
                                                in: RoundedRectangle(cornerRadius: 8))
                                    .foregroundStyle(on ? Color.black : Color.primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Lens kit")
                } footer: {
                    Text("Your lenses show as quick buttons in the viewfinder.")
                }

                Section {
                    Button {
                        showViewfinder = true
                    } label: {
                        Label("Open viewfinder", systemImage: "viewfinder")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                } footer: {
                    Text("Turn the phone sideways. Frame lines show what the camera will record. Very wide lenses use the phone's ultra-wide camera.")
                }
            }
            .navigationTitle("Framing")
        }
        .fullScreenCover(isPresented: $showViewfinder) {
            ViewfinderView(cameraName: cameraName, modeName: mode.name,
                           sensorW: mode.width, sensorH: mode.height,
                           squeeze: squeeze, aspect: aspect, aspectName: aspectName,
                           lenses: kitLenses.isEmpty ? [focal] : kitLenses,
                           focal: $focal)
        }
    }
}

struct ViewfinderView: View {
    let cameraName: String
    let modeName: String
    let sensorW: Double
    let sensorH: Double
    let squeeze: Double
    let aspect: Double
    let aspectName: String
    let lenses: [Double]
    @Binding var focal: Double

    @Environment(\.dismiss) private var dismiss
    @StateObject private var camera = FrameCamera()

    private func target(_ f: Double) -> Framing.Frame {
        Framing.frame(sensorW: sensorW, sensorH: sensorH, focal: f, squeeze: squeeze, aspect: aspect)
    }

    /// Size of a frame on screen as fractions of the phone image, at the current zoom.
    private func fractions(of frame: Framing.Frame, zoom: Double) -> CGSize {
        let tanPH = tan(camera.phoneFOV.horizontal / 2)
        let tanPV = tanPH / camera.phoneFOV.aspect
        return CGSize(width: tan(frame.horizontal / 2) * zoom / tanPH,
                      height: tan(frame.vertical / 2) * zoom / tanPV)
    }

    /// A frame given as fractions of the landscape image, placed on the portrait screen.
    /// The landscape horizontal axis runs along the screen's vertical axis.
    private func screenRect(_ fraction: CGSize, in image: CGRect) -> CGRect {
        let w = image.width * fraction.height, h = image.height * fraction.width
        return CGRect(x: image.midX - w / 2, y: image.midY - h / 2, width: w, height: h)
    }

    /// True when the phone is turned with the home indicator / charging port on the right.
    @State private var portOnRight = true

    /// The camera preview stays in the phone's normal (portrait) orientation, which shows the
    /// scene correctly however the phone is held. Frame lines are drawn to match it, and only
    /// the text and buttons are turned sideways.
    var body: some View {
        GeometryReader { geo in
            let screen = CGRect(origin: .zero, size: geo.size)
            let image = AVMakeRect(aspectRatio: CGSize(width: 1, height: camera.phoneFOV.aspect),
                                   insideRect: screen)
            let sideways = CGSize(width: geo.size.height, height: geo.size.width)

            ZStack {
                Color.black
                CameraPreview(session: camera.session, gravity: .resizeAspect)

                if let sol = camera.solution, camera.ready {
                    frameLines(sol, image: image, screen: screen)
                }
                if !camera.ready {
                    ProgressView().tint(.white).scaleEffect(1.5)
                }

                overlayControls(tooWide: camera.ready && (camera.solution?.tooWide ?? false))
                    .frame(width: sideways.width, height: sideways.height)
                    .rotationEffect(.degrees(portOnRight ? 90 : -90))
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
        }
        .background(Color.black)
        .ignoresSafeArea()
        .statusBarHidden()
        .onAppear {
            UIDevice.current.beginGeneratingDeviceOrientationNotifications()
            updateOrientation()
            camera.start()
            camera.show(target(focal))
        }
        .onDisappear {
            camera.stop()
            UIDevice.current.endGeneratingDeviceOrientationNotifications()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.orientationDidChangeNotification)) { _ in
            updateOrientation()
        }
        .onChange(of: focal) { _, f in camera.show(target(f)) }
    }

    private func updateOrientation() {
        switch UIDevice.current.orientation {
        case .landscapeLeft: portOnRight = true     // device turned anticlockwise
        case .landscapeRight: portOnRight = false   // device turned clockwise
        default: break                              // keep the last sideways orientation
        }
    }

    @ViewBuilder
    private func frameLines(_ sol: Framing.Solution, image: CGRect, screen: CGRect) -> some View {
        let frameRect = screenRect(CGSize(width: sol.widthFraction, height: sol.heightFraction), in: image)

        Path { p in
            p.addRect(screen)
            p.addRect(frameRect)
        }
        .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
        .allowsHitTesting(false)

        if aspect > 0 {
            let sensorFrame = Framing.frame(sensorW: sensorW, sensorH: sensorH, focal: focal,
                                            squeeze: squeeze, aspect: 0)
            let sensorRect = screenRect(fractions(of: sensorFrame, zoom: sol.zoom), in: image)
            Rectangle()
                .stroke(Color.white.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
                .frame(width: sensorRect.width, height: sensorRect.height)
                .position(x: sensorRect.midX, y: sensorRect.midY)
                .allowsHitTesting(false)
        }

        Rectangle()
            .stroke(Color.white, lineWidth: 1.5)
            .frame(width: frameRect.width, height: frameRect.height)
            .position(x: frameRect.midX, y: frameRect.midY)
            .allowsHitTesting(false)

        Image(systemName: "plus")
            .font(.system(size: 18, weight: .ultraLight))
            .foregroundStyle(.white.opacity(0.8))
            .position(x: frameRect.midX, y: frameRect.midY)
            .allowsHitTesting(false)
    }

    private func overlayControls(tooWide: Bool) -> some View {
        VStack {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(cameraName) · \(modeName)")
                        .font(.caption.bold())
                    let t = target(focal)
                    Text(String(format: "%g mm", focal)
                         + (squeeze > 1 ? String(format: " · %g× anamorphic", squeeze) : "")
                         + " · " + aspectName
                         + " · H " + Framing.degrees(t.horizontal) + "  V " + Framing.degrees(t.vertical))
                        .font(.caption2.monospacedDigit())
                    if camera.phoneLens == .ultraWide {
                        Text("Using the phone's ultra-wide camera")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(8)
                .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.headline)
                        .padding(12)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .tint(.white)
            }
            Spacer()
            if tooWide {
                Text("Wider than the phone camera can see. The frame lines go past the edge of the image.")
                    .font(.caption)
                    .padding(8)
                    .background(.red.opacity(0.8), in: RoundedRectangle(cornerRadius: 8))
            }
            Spacer()
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(lenses, id: \.self) { f in
                        let selected = abs(f - focal) < 0.01
                        Button { focal = f } label: {
                            Text(String(format: "%g", f))
                                .font(.callout.bold().monospacedDigit())
                                .frame(minWidth: 44, minHeight: 36)
                                .padding(.horizontal, 6)
                                .background(selected ? Color.orange : Color.black.opacity(0.55),
                                            in: RoundedRectangle(cornerRadius: 10))
                                .foregroundStyle(selected ? Color.black : Color.white)
                        }
                    }
                }
            }
            .frame(maxWidth: 520)
        }
        .padding(.horizontal, 56)
        .padding(.vertical, 20)
    }
}
