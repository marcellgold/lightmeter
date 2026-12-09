import SwiftUI

struct ContentView: View {
    @AppStorage("selectedTab") private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            MeterView()
                .tabItem { Label("Meter", systemImage: "camera.metering.spot") }
                .tag(0)
            FramingView()
                .tabItem { Label("Frame", systemImage: "viewfinder") }
                .tag(1)
            GelView()
                .tabItem { Label("Gels", systemImage: "lightbulb") }
                .tag(2)
            ReferenceView()
                .tabItem { Label("Reference", systemImage: "book") }
                .tag(3)
        }
        .tint(.orange)
    }
}
