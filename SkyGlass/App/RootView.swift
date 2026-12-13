import SwiftUI

struct RootView: View {
    enum TabID: Hashable { case map, overhead, tracked, weather, settings }
    @State private var tab: TabID = .map
    @Environment(AircraftStore.self) private var store
    @Environment(NetworkMonitor.self) private var network
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $tab) {
            LiveMapView()
                .tabItem { Label("Live", systemImage: "airplane") }
                .tag(TabID.map)
            OverheadView()
                .tabItem { Label("Overhead", systemImage: "scope") }
                .tag(TabID.overhead)
            TrackedView()
                .tabItem { Label("Tracked", systemImage: "star.fill") }
                .tag(TabID.tracked)
            WeatherView()
                .tabItem { Label("Weather", systemImage: "cloud.sun.fill") }
                .tag(TabID.weather)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(TabID.settings)
        }
        .tint(.cyan)
        .overlay(alignment: .top) {
            if !network.isOnline {
                OfflineBanner().padding(.top, 4).transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring, value: network.isOnline)
        .onChange(of: scenePhase) { _, phase in
            store.setActive(phase == .active)
        }
    }
}

struct OfflineBanner: View {
    var body: some View {
        Label("Offline — showing last known data", systemImage: "wifi.slash")
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .glassCapsule(tint: .orange)
    }
}
