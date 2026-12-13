import Foundation
import Observation

struct SavedFlight: Codable, Hashable, Identifiable {
    var id: String { hex }
    var hex: String
    var callsign: String?
    var registration: String?
    var typeCode: String?
    var addedAt: Date
    var notify: Bool
}

/// Favorites (starred aircraft) and tracked flights (notifications on events).
@Observable
final class LibraryStore {
    private(set) var favorites: [SavedFlight] = []
    private(set) var tracked: [SavedFlight] = []
    private let d = UserDefaults.standard

    init() {
        favorites = load("favorites")
        tracked = load("tracked")
    }

    func isFavorite(_ hex: String) -> Bool { favorites.contains { $0.hex == hex } }
    func isTracked(_ hex: String) -> Bool { tracked.contains { $0.hex == hex } }
    var trackedHexes: Set<String> { Set(tracked.map(\.hex)) }

    func toggleFavorite(_ a: Aircraft) {
        if isFavorite(a.hex) { favorites.removeAll { $0.hex == a.hex } }
        else { favorites.insert(saved(a, notify: false), at: 0) }
        save(favorites, "favorites")
    }

    func toggleTracked(_ a: Aircraft) {
        if isTracked(a.hex) { tracked.removeAll { $0.hex == a.hex } }
        else { tracked.insert(saved(a, notify: true), at: 0) }
        save(tracked, "tracked")
    }

    func remove(favorite hex: String) { favorites.removeAll { $0.hex == hex }; save(favorites, "favorites") }
    func remove(tracked hex: String) { tracked.removeAll { $0.hex == hex }; save(tracked, "tracked") }

    private func saved(_ a: Aircraft, notify: Bool) -> SavedFlight {
        SavedFlight(hex: a.hex, callsign: a.callsign, registration: a.registration, typeCode: a.typeCode, addedAt: Date(), notify: notify)
    }

    private func load(_ key: String) -> [SavedFlight] {
        guard let data = d.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([SavedFlight].self, from: data)) ?? []
    }

    private func save(_ list: [SavedFlight], _ key: String) {
        if let data = try? JSONEncoder().encode(list) { d.set(data, forKey: key) }
    }
}
