import Foundation

/// Decoder for the ADS-B Exchange v2-compatible JSON served by adsb.lol, adsb.fi and airplanes.live.
/// Verified live (Dec 2026): adsb.lol uses root key "ac" and "now" in milliseconds;
/// adsb.fi uses root key "aircraft" and "now" in (fractional) seconds.
public struct ADSBv2Response: Decodable, Sendable {
    public let aircraft: [ADSBv2Aircraft]
    public let snapshot: Date
    public let total: Int?
    public let message: String?

    enum CodingKeys: String, CodingKey { case ac, aircraft, now, total, msg }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if c.contains(.ac) {
            aircraft = (try c.decode(LossyArray<ADSBv2Aircraft>.self, forKey: .ac)).elements
        } else if c.contains(.aircraft) {
            aircraft = (try c.decode(LossyArray<ADSBv2Aircraft>.self, forKey: .aircraft)).elements
        } else {
            aircraft = []
        }
        let raw = try c.decodeIfPresent(Double.self, forKey: .now)
        if let raw {
            snapshot = Date(timeIntervalSince1970: raw > 100_000_000_000 ? raw / 1000 : raw)
        } else {
            snapshot = Date()
        }
        total = try? c.decodeIfPresent(Int.self, forKey: .total)
        message = try? c.decodeIfPresent(String.self, forKey: .msg)
    }

    public func toAircraft(source: DataSourceKind) -> [Aircraft] {
        aircraft.compactMap { $0.toAircraft(source: source, snapshot: snapshot) }
    }
}

/// alt_baro is either a number of feet or the string "ground".
public enum AltitudeValue: Decodable, Sendable, Hashable {
    case feet(Int)
    case ground

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let d = try? c.decode(Double.self) {
            self = .feet(Int(d.rounded()))
        } else if let s = try? c.decode(String.self), s.lowercased() == "ground" {
            self = .ground
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unexpected altitude value")
        }
    }
}

public struct ADSBv2LastPosition: Decodable, Sendable, Hashable {
    public let lat: Double
    public let lon: Double
    public let seen_pos: Double?
}

public struct ADSBv2Aircraft: Decodable, Sendable, Hashable {
    public let hex: String
    public let type: String?
    public let flight: String?
    public let r: String?
    public let t: String?
    public let desc: String?
    public let dbFlags: Int?
    public let alt_baro: AltitudeValue?
    public let alt_geom: Double?
    public let gs: Double?
    public let ias: Double?
    public let tas: Double?
    public let mach: Double?
    public let track: Double?
    public let track_rate: Double?
    public let roll: Double?
    public let mag_heading: Double?
    public let true_heading: Double?
    public let baro_rate: Double?
    public let geom_rate: Double?
    public let squawk: String?
    public let emergency: String?
    public let category: String?
    public let lat: Double?
    public let lon: Double?
    public let seen_pos: Double?
    public let seen: Double?
    public let wd: Double?
    public let ws: Double?
    public let oat: Double?
    public let lastPosition: ADSBv2LastPosition?

    public func toAircraft(source: DataSourceKind, snapshot: Date) -> Aircraft? {
        var point: GeoPoint?
        var age: Double = seen_pos ?? seen ?? 0
        if let lat, let lon {
            point = GeoPoint(latitude: lat, longitude: lon)
        } else if let lp = lastPosition {
            point = GeoPoint(latitude: lp.lat, longitude: lp.lon)
            age = lp.seen_pos ?? age
        }
        guard let p = point, p.isValid else { return nil }
        // Drop positions older than 60 s – they are no longer "live".
        guard age < 60 else { return nil }

        let cleanHex = hex.trimmingCharacters(in: .whitespaces).lowercased()
            .replacingOccurrences(of: "~", with: "") // "~" prefixes non-ICAO (TIS-B) addresses
        let callsign = flight?.trimmingCharacters(in: .whitespaces)
        var onGround = false
        var baro: Int?
        switch alt_baro {
        case .ground?: onGround = true
        case .feet(let f)?: baro = f
        case nil: break
        }
        let rate = baro_rate ?? geom_rate
        return Aircraft(
            hex: cleanHex,
            callsign: (callsign?.isEmpty ?? true) ? nil : callsign,
            registration: r?.trimmingCharacters(in: .whitespaces),
            typeCode: t?.trimmingCharacters(in: .whitespaces),
            typeDescription: desc,
            position: p,
            altitudeBaroFt: baro,
            altitudeGeomFt: alt_geom.map { Int($0.rounded()) },
            onGround: onGround,
            groundSpeedKt: gs,
            trackDeg: track,
            headingDeg: true_heading ?? mag_heading,
            trackRateDegPerSec: track_rate,
            verticalRateFpm: rate.map { Int($0.rounded()) },
            rollDeg: roll,
            squawk: squawk,
            emergency: emergency,
            category: category,
            isMilitary: ((dbFlags ?? 0) & 1) == 1,
            mach: mach,
            indicatedAirspeedKt: ias,
            trueAirspeedKt: tas,
            windDirectionDeg: wd,
            windSpeedKt: ws,
            outsideAirTempC: oat,
            source: source,
            positionTimestamp: snapshot.addingTimeInterval(-age)
        )
    }
}

/// Decodes an array, silently skipping elements that fail to decode,
/// so one malformed aircraft never blanks the whole map.
public struct LossyArray<Element: Decodable>: Decodable {
    public var elements: [Element]

    /// Consumes one JSON value of any shape, including null, so the array index always advances.
    private struct Skip: Decodable {
        private struct AnyKey: CodingKey {
            var stringValue: String
            var intValue: Int?
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { self.stringValue = "\(intValue)"; self.intValue = intValue }
        }

        init(from decoder: Decoder) throws {
            if var unkeyed = try? decoder.unkeyedContainer() {
                while !unkeyed.isAtEnd {
                    let index = unkeyed.currentIndex
                    if (try? unkeyed.decode(Skip.self)) == nil || unkeyed.currentIndex == index { break }
                }
                return
            }
            if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
                for key in keyed.allKeys { _ = try? keyed.decode(Skip.self, forKey: key) }
                return
            }
            let single = try decoder.singleValueContainer()
            if single.decodeNil() { return }
            if (try? single.decode(Bool.self)) != nil { return }
            if (try? single.decode(Double.self)) != nil { return }
            if (try? single.decode(String.self)) != nil { return }
        }
    }

    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var result: [Element] = []
        result.reserveCapacity(container.count ?? 0)
        while !container.isAtEnd {
            let index = container.currentIndex
            if let value = try? container.decode(Element.self) {
                result.append(value)
            } else if (try? container.decode(Skip.self)) == nil || container.currentIndex == index {
                // A value that cannot be skipped would otherwise spin forever on the main thread.
                break
            }
        }
        elements = result
    }
}
