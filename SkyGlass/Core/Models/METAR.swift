import Foundation

/// aviationweather.gov /api/data/metar?format=json (verified live Dec 2026).
/// Note: "visib" is a string like "6+" or a number; "wdir" can be "VRB".
public struct METARReport: Decodable, Hashable, Sendable, Identifiable {
    public var id: String { icaoId + String(obsTime ?? 0) }
    public let icaoId: String
    public let obsTime: Int?
    public let reportTime: String?
    public let temp: Double?
    public let dewp: Double?
    public let wdir: FlexibleValue?
    public let wspd: Double?
    public let wgst: Double?
    public let visib: FlexibleValue?
    public let altim: Double?
    public let rawOb: String
    public let lat: Double
    public let lon: Double
    public let elev: Double?
    public let name: String?
    public let cover: String?
    public let clouds: [Cloud]?
    public let fltCat: String?

    public struct Cloud: Decodable, Hashable, Sendable {
        public let cover: String
        public let base: Int?
    }

    public var location: GeoPoint { GeoPoint(latitude: lat, longitude: lon) }
    public var observed: Date? { obsTime.map { Date(timeIntervalSince1970: TimeInterval($0)) } }

    public var flightCategory: FlightCategory {
        FlightCategory(rawValue: fltCat ?? "") ?? FlightCategory.derive(visibilitySM: visibilityStatuteMiles, ceilingFt: ceilingFt)
    }

    /// Lowest BKN/OVC/VV layer.
    public var ceilingFt: Int? {
        clouds?.filter { ["BKN", "OVC", "VV", "OVX"].contains($0.cover) }.compactMap { $0.base }.min()
    }

    public var visibilityStatuteMiles: Double? {
        switch visib {
        case .number(let d)?: return d
        case .string(let s)?:
            let cleaned = s.replacingOccurrences(of: "+", with: "")
            if let d = Double(cleaned) { return d }
            if cleaned.contains("/") {
                let parts = cleaned.split(separator: "/").compactMap { Double($0) }
                if parts.count == 2, parts[1] != 0 { return parts[0] / parts[1] }
            }
            return nil
        case nil: return nil
        }
    }

    public var windDescription: String {
        let dir: String
        switch wdir {
        case .number(let d)?: dir = String(format: "%03d°", Int(d))
        case .string(let s)?: dir = s
        case nil: dir = "—"
        }
        guard let wspd else { return dir }
        if wspd == 0 { return "Calm" }
        var s = "\(dir) \(Int(wspd)) kt"
        if let g = wgst { s += " G\(Int(g))" }
        return s
    }
}

public enum FlexibleValue: Decodable, Hashable, Sendable {
    case number(Double), string(String)
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let d = try? c.decode(Double.self) { self = .number(d) }
        else { self = .string(try c.decode(String.self)) }
    }
}

public enum FlightCategory: String, Sendable, Hashable {
    case VFR, MVFR, IFR, LIFR, unknown

    static func derive(visibilitySM: Double?, ceilingFt: Int?) -> FlightCategory {
        guard visibilitySM != nil || ceilingFt != nil else { return .unknown }
        let v = visibilitySM ?? 10
        let c = ceilingFt ?? 99_999
        if v < 1 || c < 500 { return .LIFR }
        if v < 3 || c < 1000 { return .IFR }
        if v <= 5 || c <= 3000 { return .MVFR }
        return .VFR
    }
}

public enum METARQuery {
    /// Bounding box query (lat0,lon0,lat1,lon1) around a point.
    public static func url(around p: GeoPoint, radiusDeg: Double = 0.75) -> URL {
        let b = String(format: "%.2f,%.2f,%.2f,%.2f", p.latitude - radiusDeg, p.longitude - radiusDeg,
                       p.latitude + radiusDeg, p.longitude + radiusDeg)
        return URL(string: "https://aviationweather.gov/api/data/metar?bbox=\(b)&format=json")!
    }

    public static func url(ids: [String]) -> URL {
        URL(string: "https://aviationweather.gov/api/data/metar?ids=\(ids.joined(separator: ","))&format=json")!
    }

    public static func nearest(_ reports: [METARReport], to p: GeoPoint) -> METARReport? {
        reports.min { Geo.distanceM($0.location, p) < Geo.distanceM($1.location, p) }
    }
}
