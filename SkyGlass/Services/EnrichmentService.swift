import Foundation
import UIKit

/// Route, aircraft metadata and photo lookups with in-memory caching.
actor EnrichmentService {
    static let shared = EnrichmentService()

    private var routes: [String: FlightRoute?] = [:]
    private var infos: [String: AircraftInfo?] = [:]
    private var photos: [String: PlanespottersPhoto?] = [:]
    private var inFlightRoutes: [String: Task<FlightRoute?, Never>] = [:]

    /// adsbdb.com callsign -> route (verified live). Returns nil when unknown.
    func route(for callsign: String) async -> FlightRoute? {
        let key = callsign.uppercased()
        if let cached = routes[key] { return cached }
        if let t = inFlightRoutes[key] { return await t.value }
        let task = Task<FlightRoute?, Never> {
            guard let url = URL(string: "https://api.adsbdb.com/v0/callsign/\(key)") else { return nil }
            do { return try await HTTPClient.shared.get(AdsbdbCallsignResponse.self, from: url).route }
            catch { Log.network.notice("route lookup failed: \(error.localizedDescription, privacy: .public)"); return nil }
        }
        inFlightRoutes[key] = task
        let r = await task.value
        routes[key] = r
        inFlightRoutes[key] = nil
        return r
    }

    func aircraftInfo(hex: String) async -> AircraftInfo? {
        if let cached = infos[hex] { return cached }
        guard let url = URL(string: "https://api.adsbdb.com/v0/aircraft/\(hex)") else { return nil }
        let info = try? await HTTPClient.shared.get(AdsbdbAircraftResponse.self, from: url).aircraft
        infos[hex] = info
        return info
    }

    /// planespotters.net photo metadata (JSON may be cached up to 24 h per their terms — we keep it in memory only).
    func photo(hex: String, registration: String?) async -> PlanespottersPhoto? {
        if let cached = photos[hex] { return cached }
        var result: PlanespottersPhoto?
        if let url = URL(string: "https://api.planespotters.net/pub/photos/hex/\(hex)") {
            result = try? await HTTPClient.ephemeral.get(PlanespottersResponse.self, from: url).photos.first
        }
        if result == nil, let reg = registration, !reg.isEmpty,
           let url = URL(string: "https://api.planespotters.net/pub/photos/reg/\(reg)") {
            result = try? await HTTPClient.ephemeral.get(PlanespottersResponse.self, from: url).photos.first
        }
        photos[hex] = result
        return result
    }

    /// Downloads the thumbnail straight from planespotters, memory only (never written to disk).
    func image(at url: URL) async -> UIImage? {
        guard let data = try? await HTTPClient.ephemeral.data(URLRequest(url: url)) else { return nil }
        return UIImage(data: data)
    }
}
