import Foundation

/// OpenSky Network /api/states/all decoder.
/// Each state vector is a heterogeneous JSON array (documented at
/// https://openskynetwork.github.io/opensky-api/rest.html):
/// 0 icao24, 1 callsign, 2 origin_country, 3 time_position, 4 last_contact, 5 longitude,
/// 6 latitude, 7 baro_altitude (m), 8 on_ground, 9 velocity (m/s), 10 true_track,
/// 11 vertical_rate (m/s), 12 sensors, 13 geo_altitude (m), 14 squawk, 15 spi,
/// 16 position_source, 17 category (only with extended=1).
public struct OpenSkyResponse: Decodable, Sendable {
    public let time: Int
    public let states: [OpenSkyState]

    enum CodingKeys: String, CodingKey { case time, states }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        time = try c.decodeIfPresent(Int.self, forKey: .time) ?? Int(Date().timeIntervalSince1970)
        states = (try c.decodeIfPresent(LossyArray<OpenSkyState>.self, forKey: .states))?.elements ?? []
    }

    public func toAircraft() -> [Aircraft] {
        let snapshot = Date(timeIntervalSince1970: TimeInterval(time))
        return states.compactMap { $0.toAircraft(snapshot: snapshot) }
    }
}

public enum JSONScalar: Decodable, Sendable, Hashable {
    case string(String), number(Double), bool(Bool), null, other

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let d = try? c.decode(Double.self) { self = .number(d) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else { self = .other }
    }

    var double: Double? { if case .number(let d) = self { return d }; return nil }
    var string: String? { if case .string(let s) = self { return s }; return nil }
    var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
}

public struct OpenSkyState: Decodable, Sendable, Hashable {
    public let values: [JSONScalar]

    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        var v: [JSONScalar] = []
        while !c.isAtEnd { v.append((try? c.decode(JSONScalar.self)) ?? .other) }
        guard v.count >= 17 else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "short state vector"))
        }
        values = v
    }

    public func toAircraft(snapshot: Date) -> Aircraft? {
        guard let hex = values[0].string,
              let lon = values[5].double, let lat = values[6].double else { return nil }
        let p = GeoPoint(latitude: lat, longitude: lon)
        guard p.isValid else { return nil }
        let timePosition = values[3].double.map { Date(timeIntervalSince1970: $0) } ?? snapshot
        guard snapshot.timeIntervalSince(timePosition) < 60 else { return nil }
        let callsign = values[1].string?.trimmingCharacters(in: .whitespaces)
        let ftPerM = 3.28084
        let category = values.count > 17 ? values[17].double.map { OpenSkyState.categoryString(Int($0)) } ?? nil : nil
        return Aircraft(
            hex: hex,
            callsign: (callsign?.isEmpty ?? true) ? nil : callsign,
            position: p,
            altitudeBaroFt: values[7].double.map { Int(($0 * ftPerM).rounded()) },
            altitudeGeomFt: values[13].double.map { Int(($0 * ftPerM).rounded()) },
            onGround: values[8].bool ?? false,
            groundSpeedKt: values[9].double.map { $0 * 1.943844 },
            trackDeg: values[10].double,
            verticalRateFpm: values[11].double.map { Int(($0 * 196.8504).rounded()) },
            squawk: values[14].string,
            category: category,
            originCountry: values[2].string,
            source: .openSky,
            positionTimestamp: timePosition
        )
    }

    /// Maps OpenSky's numeric category to the ADS-B emitter category string (A1…C7).
    static func categoryString(_ n: Int) -> String? {
        switch n {
        case 2...8: return "A\(n - 1)"
        case 9...15: return "B\(n - 8)"
        case 16...20: return "C\(n - 15)"
        default: return nil
        }
    }
}
