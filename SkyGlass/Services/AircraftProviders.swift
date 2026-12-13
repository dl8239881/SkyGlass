import Foundation

/// A live ADS-B source. All verified to be keyless except airplanes.live (needs a key since 2026).
protocol AircraftProvider: Sendable {
    var kind: DataSourceKind { get }
    func aircraft(around center: GeoPoint, radiusNM: Int) async throws -> [Aircraft]
    func lookup(_ query: AircraftSearch.Kind) async throws -> [Aircraft]
}

/// adsb.lol, adsb.fi, airplanes.live — all ADS-B Exchange v2 compatible.
struct ADSBv2Provider: AircraftProvider {
    let kind: DataSourceKind
    var apiKey: String? = nil

    private var base: String {
        switch kind {
        case .adsbLol: return "https://api.adsb.lol/v2"
        case .adsbFi: return "https://opendata.adsb.fi/api/v2"
        case .airplanesLive: return "https://api.airplanes.live/v2"
        case .openSky: return ""
        }
    }

    private var headers: [String: String] {
        guard kind == .airplanesLive, let apiKey, !apiKey.isEmpty else { return [:] }
        return ["X-API-Key": apiKey]
    }

    func aircraft(around c: GeoPoint, radiusNM: Int) async throws -> [Aircraft] {
        let r = max(1, min(radiusNM, 250))
        let lat = String(format: "%.4f", c.latitude), lon = String(format: "%.4f", c.longitude)
        let path: String
        switch kind {
        case .adsbFi: path = "/lat/\(lat)/lon/\(lon)/dist/\(r)"     // verified live
        default: path = "/point/\(lat)/\(lon)/\(r)"                   // verified live (adsb.lol)
        }
        let resp = try await HTTPClient.shared.get(ADSBv2Response.self, from: URL(string: base + path)!, headers: headers)
        return resp.toAircraft(source: kind)
    }

    func lookup(_ q: AircraftSearch.Kind) async throws -> [Aircraft] {
        let path: String
        switch (kind, q) {
        case (.adsbFi, .hex(let h)): path = "/hex/\(h)"
        case (.adsbFi, .callsign(let c)): path = "/callsign/\(c)"
        case (.adsbFi, .registration(let r)): path = "/registration/\(r)"
        case (_, .hex(let h)): path = "/hex/\(h)"
        case (_, .callsign(let c)): path = "/callsign/\(c)"
        case (_, .registration(let r)): path = "/reg/\(r)"
        }
        guard let url = URL(string: base + path) else { return [] }
        return try await HTTPClient.shared.get(ADSBv2Response.self, from: url, headers: headers).toAircraft(source: kind)
    }
}

/// OpenSky anonymous REST fallback (bounding box). Anonymous quota is small (credits/day),
/// so the store polls it no faster than every 15 s.
struct OpenSkyProvider: AircraftProvider {
    let kind: DataSourceKind = .openSky

    func aircraft(around c: GeoPoint, radiusNM: Int) async throws -> [Aircraft] {
        let r = Double(min(radiusNM, 150))
        let dLat = r / 60
        let dLon = r / (60 * max(cos(Geo.rad(c.latitude)), 0.1))
        var comps = URLComponents(string: "https://opensky-network.org/api/states/all")!
        comps.queryItems = [
            .init(name: "lamin", value: String(format: "%.3f", c.latitude - dLat)),
            .init(name: "lomin", value: String(format: "%.3f", c.longitude - dLon)),
            .init(name: "lamax", value: String(format: "%.3f", c.latitude + dLat)),
            .init(name: "lomax", value: String(format: "%.3f", c.longitude + dLon)),
            .init(name: "extended", value: "1"),
        ]
        return try await HTTPClient.shared.get(OpenSkyResponse.self, from: comps.url!).toAircraft()
    }

    func lookup(_ q: AircraftSearch.Kind) async throws -> [Aircraft] {
        guard case .hex(let h) = q,
              let url = URL(string: "https://opensky-network.org/api/states/all?icao24=\(h)&extended=1") else { return [] }
        return try await HTTPClient.shared.get(OpenSkyResponse.self, from: url).toAircraft()
    }
}

enum ProviderFactory {
    static func make(_ kind: DataSourceKind, airplanesLiveKey: String?) -> AircraftProvider {
        switch kind {
        case .openSky: return OpenSkyProvider()
        default: return ADSBv2Provider(kind: kind, apiKey: airplanesLiveKey)
        }
    }

    /// Order to try when the selected source fails.
    static func fallbackChain(primary: DataSourceKind, hasAirplanesLiveKey: Bool) -> [DataSourceKind] {
        var chain = [primary]
        for k in [DataSourceKind.adsbLol, .adsbFi, .airplanesLive, .openSky] where !chain.contains(k) {
            if k == .airplanesLive && !hasAirplanesLiveKey { continue }
            chain.append(k)
        }
        return chain
    }
}
