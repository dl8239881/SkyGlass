import Foundation

public struct AirportInfo: Hashable, Codable, Sendable {
    public var icao: String?
    public var iata: String?
    public var name: String
    public var municipality: String?
    public var countryISO: String?
    public var countryName: String?
    public var location: GeoPoint
    public var elevationFt: Int?

    public var code: String { iata ?? icao ?? "—" }
    public var city: String { municipality ?? name }
}

public struct FlightRoute: Hashable, Codable, Sendable {
    public var callsign: String
    public var callsignIATA: String?
    public var airlineName: String?
    public var airlineICAO: String?
    public var airlineIATA: String?
    public var airlineCountry: String?
    public var origin: AirportInfo
    public var destination: AirportInfo

    public var totalDistanceNM: Double { Geo.distanceNM(origin.location, destination.location) }

    /// Fraction 0...1 of the route flown, based on distance from origin vs to destination.
    public func progress(at p: GeoPoint) -> Double {
        let flown = Geo.distanceNM(origin.location, p)
        let remaining = Geo.distanceNM(p, destination.location)
        let sum = flown + remaining
        guard sum > 0 else { return 0 }
        return min(1, max(0, flown / sum))
    }

    public func remainingNM(from p: GeoPoint) -> Double { Geo.distanceNM(p, destination.location) }

    /// Simple ETA from current ground speed (no wind/approach modelling).
    public func eta(from p: GeoPoint, groundSpeedKt: Double?, now: Date = Date()) -> Date? {
        guard let gs = groundSpeedKt, gs > 60 else { return nil }
        return now.addingTimeInterval(remainingNM(from: p) / gs * 3600)
    }

    /// Sanity check: a route is only plausible if the aircraft is near the great circle.
    public func isPlausible(for p: GeoPoint) -> Bool {
        let detour = Geo.distanceNM(origin.location, p) + Geo.distanceNM(p, destination.location)
        return detour < totalDistanceNM * 1.35 + 150
    }
}

/// adsbdb.com /v0/callsign/{callsign} response (verified live Dec 2026).
/// Unknown callsigns return {"response":"unknown callsign"}.
public struct AdsbdbCallsignResponse: Decodable, Sendable {
    public let route: FlightRoute?

    struct Airline: Decodable { let name: String?; let icao: String?; let iata: String?; let country: String? }
    struct Airport: Decodable {
        let country_iso_name: String?; let country_name: String?; let elevation: Int?
        let iata_code: String?; let icao_code: String?; let latitude: Double; let longitude: Double
        let municipality: String?; let name: String
        var info: AirportInfo {
            AirportInfo(icao: icao_code, iata: iata_code, name: name, municipality: municipality,
                        countryISO: country_iso_name, countryName: country_name,
                        location: GeoPoint(latitude: latitude, longitude: longitude), elevationFt: elevation)
        }
    }
    struct FR: Decodable {
        let callsign: String; let callsign_icao: String?; let callsign_iata: String?
        let airline: Airline?; let origin: Airport; let destination: Airport
    }
    struct Inner: Decodable { let flightroute: FR? }
    enum CodingKeys: String, CodingKey { case response }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let inner = try? c.decode(Inner.self, forKey: .response), let fr = inner.flightroute else {
            route = nil
            return
        }
        route = FlightRoute(callsign: fr.callsign_icao ?? fr.callsign, callsignIATA: fr.callsign_iata,
                            airlineName: fr.airline?.name, airlineICAO: fr.airline?.icao,
                            airlineIATA: fr.airline?.iata, airlineCountry: fr.airline?.country,
                            origin: fr.origin.info, destination: fr.destination.info)
    }
}

public struct AircraftInfo: Hashable, Codable, Sendable {
    public var type: String?
    public var icaoType: String?
    public var manufacturer: String?
    public var registration: String?
    public var owner: String?
    public var ownerCountry: String?
}

/// adsbdb.com /v0/aircraft/{hex} response (verified live Dec 2026).
public struct AdsbdbAircraftResponse: Decodable, Sendable {
    public let aircraft: AircraftInfo?
    struct A: Decodable {
        let type: String?; let icao_type: String?; let manufacturer: String?; let registration: String?
        let registered_owner: String?; let registered_owner_country_name: String?
    }
    struct Inner: Decodable { let aircraft: A? }
    enum CodingKeys: String, CodingKey { case response }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let a = (try? c.decode(Inner.self, forKey: .response))?.aircraft else { aircraft = nil; return }
        aircraft = AircraftInfo(type: a.type, icaoType: a.icao_type, manufacturer: a.manufacturer,
                                registration: a.registration, owner: a.registered_owner,
                                ownerCountry: a.registered_owner_country_name)
    }
}
