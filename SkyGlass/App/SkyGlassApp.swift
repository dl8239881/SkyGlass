import SwiftUI
import os

@main
struct SkyGlassApp: App {
    @State private var settings = SettingsStore()
    @State private var location = LocationManager()
    @State private var library = LibraryStore()
    @State private var network = NetworkMonitor()
    @State private var aircraft: AircraftStore
    @State private var weather = WeatherStore()

    init() {
        let s = SettingsStore()
        let lib = LibraryStore()
        _settings = State(initialValue: s)
        _library = State(initialValue: lib)
        _aircraft = State(initialValue: AircraftStore(settings: s, library: lib))
        Log.app.info("SkyGlass launching")
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(location)
                .environment(library)
                .environment(network)
                .environment(aircraft)
                .environment(weather)
                .preferredColorScheme(settings.appearance.colorScheme)
                .task { await NotificationManager.shared.requestAuthorizationIfNeeded() }
        }
    }
}
