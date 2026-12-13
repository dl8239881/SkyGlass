import SwiftUI
import Observation

enum MapStyleChoice: String, CaseIterable, Identifiable, Codable {
    case standard, hybrid, imagery
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum AppearanceChoice: String, CaseIterable, Identifiable, Codable {
    case system, dark, light
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var colorScheme: ColorScheme? { self == .system ? nil : (self == .dark ? .dark : .light) }
}

/// User preferences persisted in UserDefaults.
@Observable
final class SettingsStore {
    private let d = UserDefaults.standard

    var speedUnit: SpeedUnit { didSet { d.set(speedUnit.rawValue, forKey: "speedUnit") } }
    var altitudeUnit: AltitudeUnit { didSet { d.set(altitudeUnit.rawValue, forKey: "altitudeUnit") } }
    var distanceUnit: DistanceUnit { didSet { d.set(distanceUnit.rawValue, forKey: "distanceUnit") } }
    var temperatureUnit: TemperatureUnit { didSet { d.set(temperatureUnit.rawValue, forKey: "temperatureUnit") } }
    var mapStyle: MapStyleChoice { didSet { d.set(mapStyle.rawValue, forKey: "mapStyle") } }
    var appearance: AppearanceChoice { didSet { d.set(appearance.rawValue, forKey: "appearance") } }
    var dataSource: DataSourceKind { didSet { d.set(dataSource.rawValue, forKey: "dataSource") } }
    var autoFallback: Bool { didSet { d.set(autoFallback, forKey: "autoFallback") } }
    var refreshInterval: Double { didSet { d.set(refreshInterval, forKey: "refreshInterval") } }
    var smoothMotion: Bool { didSet { d.set(smoothMotion, forKey: "smoothMotion") } }
    var showTrails: Bool { didSet { d.set(showTrails, forKey: "showTrails") } }
    var showLabels: Bool { didSet { d.set(showLabels, forKey: "showLabels") } }
    var maxAircraftOnMap: Int { didSet { d.set(maxAircraftOnMap, forKey: "maxAircraftOnMap") } }
    var notifyEmergenciesNearby: Bool { didSet { d.set(notifyEmergenciesNearby, forKey: "notifyEmergenciesNearby") } }
    var airplanesLiveKey: String { didSet { d.set(airplanesLiveKey, forKey: "airplanesLiveKey") } }
    var filter: AircraftFilter {
        didSet { if let data = try? JSONEncoder().encode(filter) { d.set(data, forKey: "filter") } }
    }

    init() {
        let d = UserDefaults.standard
        speedUnit = SpeedUnit(rawValue: d.string(forKey: "speedUnit") ?? "") ?? .knots
        altitudeUnit = AltitudeUnit(rawValue: d.string(forKey: "altitudeUnit") ?? "") ?? .feet
        distanceUnit = DistanceUnit(rawValue: d.string(forKey: "distanceUnit") ?? "") ?? .nauticalMiles
        temperatureUnit = TemperatureUnit(rawValue: d.string(forKey: "temperatureUnit") ?? "") ?? .celsius
        mapStyle = MapStyleChoice(rawValue: d.string(forKey: "mapStyle") ?? "") ?? .standard
        appearance = AppearanceChoice(rawValue: d.string(forKey: "appearance") ?? "") ?? .system
        var source = DataSourceKind(rawValue: d.string(forKey: "dataSource") ?? "") ?? .adsbLol
        let key = d.string(forKey: "airplanesLiveKey") ?? ""
        if source == .airplanesLive && key.isEmpty { source = .adsbLol }
        dataSource = source
        airplanesLiveKey = key
        autoFallback = d.object(forKey: "autoFallback") as? Bool ?? true
        refreshInterval = d.object(forKey: "refreshInterval") as? Double ?? 5
        smoothMotion = d.object(forKey: "smoothMotion") as? Bool ?? true
        showTrails = d.object(forKey: "showTrails") as? Bool ?? true
        showLabels = d.object(forKey: "showLabels") as? Bool ?? true
        maxAircraftOnMap = d.object(forKey: "maxAircraftOnMap") as? Int ?? 350
        notifyEmergenciesNearby = d.object(forKey: "notifyEmergenciesNearby") as? Bool ?? false
        if let data = d.data(forKey: "filter"), let f = try? JSONDecoder().decode(AircraftFilter.self, from: data) {
            filter = f
        } else {
            filter = AircraftFilter()
        }
    }

    var units: UnitPreferences {
        UnitPreferences(speed: speedUnit, altitude: altitudeUnit, distance: distanceUnit, temperature: temperatureUnit)
    }
}
