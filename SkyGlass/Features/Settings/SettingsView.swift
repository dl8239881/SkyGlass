import SwiftUI

struct SettingsView: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(AircraftStore.self) private var store

    var body: some View {
        @Bindable var s = settings
        NavigationStack {
            Form {
                Section("Units") {
                    Picker("Speed", selection: $s.speedUnit) { ForEach(SpeedUnit.allCases) { Text($0.label).tag($0) } }
                    Picker("Altitude", selection: $s.altitudeUnit) { ForEach(AltitudeUnit.allCases) { Text($0.label).tag($0) } }
                    Picker("Distance", selection: $s.distanceUnit) { ForEach(DistanceUnit.allCases) { Text($0.label).tag($0) } }
                    Picker("Temperature", selection: $s.temperatureUnit) { ForEach(TemperatureUnit.allCases) { Text($0.label).tag($0) } }
                }
                Section("Map") {
                    Picker("Map style", selection: $s.mapStyle) { ForEach(MapStyleChoice.allCases) { Text($0.label).tag($0) } }
                    Picker("Appearance", selection: $s.appearance) { ForEach(AppearanceChoice.allCases) { Text($0.label).tag($0) } }
                    Toggle("Smooth motion (interpolate)", isOn: $s.smoothMotion)
                    Toggle("Show track trail", isOn: $s.showTrails)
                    Toggle("Show callsign labels", isOn: $s.showLabels)
                    Stepper("Max aircraft on map: \(s.maxAircraftOnMap)", value: $s.maxAircraftOnMap, in: 50...1000, step: 50)
                }
                Section {
                    Picker("Data source", selection: $s.dataSource) {
                        ForEach(DataSourceKind.allCases) { k in
                            Text(k.displayName + (k.isKeyless ? "" : " (key)")).tag(k)
                        }
                    }
                    Toggle("Automatic fallback", isOn: $s.autoFallback)
                    VStack(alignment: .leading) {
                        Text("Refresh every \(Int(s.refreshInterval)) s")
                        Slider(value: $s.refreshInterval, in: 3...60, step: 1)
                    }
                    if s.dataSource == .airplanesLive || !s.airplanesLiveKey.isEmpty {
                        SecureField("airplanes.live API key (optional)", text: $s.airplanesLiveKey)
                    }
                    LabeledContent("Active source", value: store.activeSource.displayName)
                    if let t = store.lastUpdated {
                        LabeledContent("Last update") { Text(t, style: .relative) }
                    }
                } header: { Text("Live data") } footer: {
                    Text("adsb.lol and adsb.fi need no key. airplanes.live started requiring an API key in 2026. OpenSky is the slow fallback (anonymous quota). The app never polls faster than each source allows and backs off on errors or rate limits.")
                }
                Section("Notifications") {
                    Toggle("Alert on nearby emergency squawks", isOn: $s.notifyEmergenciesNearby)
                    Text("Tracked flights always alert on landing, take-off and emergencies while SkyGlass is open.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    NavigationLink("Connection log") { RequestLogView() }
                    NavigationLink("About & data attribution") { AboutView() }
                }
            }
            .navigationTitle("Settings")
            .onChange(of: s.dataSource) { _, new in
                if new == .airplanesLive && s.airplanesLiveKey.isEmpty { /* key field appears */ }
                store.refreshNow()
            }
        }
    }
}

struct RequestLogView: View {
    var body: some View {
        let log = RequestLog.shared
        List {
            if log.lines.isEmpty {
                Text("No request errors yet. A source disappears from this list after it succeeds.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(log.lines) { line in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(line.source).font(.headline)
                        Spacer()
                        Text(line.date.formatted(date: .omitted, time: .standard))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    Text(line.message).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Connection log")
    }
}

struct AboutView: View {
    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("SkyGlass").font(.largeTitle.bold())
                    Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")")
                        .foregroundStyle(.secondary)
                    Text("Live flight tracking and aviation weather. Not for navigation or operational use.")
                        .font(.footnote)
                }
            }
            Section("Flight data") {
                credit("adsb.lol", "Live ADS-B data, open data (ODbL 1.0). Community-fed receivers.", "https://adsb.lol")
                credit("adsb.fi", "Open data API, personal non-commercial use, 1 request/second.", "https://adsb.fi")
                credit("airplanes.live", "ADS-B data (API key required since 2026). Personal non-commercial use.", "https://airplanes.live")
                credit("The OpenSky Network", "Matthias Schäfer et al., \"Bringing Up OpenSky: A Large-scale ADS-B Sensor Network for Research\", IPSN 2014. Non-commercial use.", "https://opensky-network.org")
                credit("adsbdb.com", "Aircraft and callsign route database.", "https://www.adsbdb.com")
                credit("Planespotters.net", "Aircraft photos © their photographers, credited on each photo.", "https://www.planespotters.net")
            }
            Section("Weather") {
                credit("Open-Meteo.com", "Weather data by Open-Meteo.com (CC BY 4.0).", "https://open-meteo.com")
                credit("RainViewer", "Precipitation radar tiles.", "https://www.rainviewer.com")
                credit("NOAA Aviation Weather Center", "METAR observations from aviationweather.gov.", "https://aviationweather.gov")
            }
            Section("Maps") {
                Text("Maps © Apple Maps and its data providers.").font(.footnote)
            }
            Section("Novelty flight card") {
                Text("Cards are keepsakes made from public tracking data. They contain no boarding-pass barcode, use no airline logos and are marked \"Not a travel document\".")
                    .font(.footnote)
            }
        }
        .navigationTitle("About")
    }

    private func credit(_ name: String, _ detail: String, _ url: String) -> some View {
        Link(destination: URL(string: url)!) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
