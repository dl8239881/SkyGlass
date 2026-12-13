import Foundation

/// Platform-neutral coordinate so Core compiles on Linux (no CoreLocation).
public struct GeoPoint: Hashable, Codable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
    public var isValid: Bool {
        (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }
}

public enum DataSourceKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case adsbLol
    case adsbFi
    case airplanesLive
    case openSky

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .adsbLol: return "adsb.lol"
        case .adsbFi: return "adsb.fi"
        case .airplanesLive: return "airplanes.live"
        case .openSky: return "OpenSky Network"
        }
    }

    /// Whether the source is usable without any key or account (verified Dec 2026).
    public var isKeyless: Bool {
        switch self {
        case .adsbLol, .adsbFi, .openSky: return true
        case .airplanesLive: return false // returned 403 "Missing or invalid API key" in Dec 2026
        }
    }

    /// Minimum seconds between requests we allow ourselves for this source.
    public var minimumInterval: TimeInterval {
        switch self {
        case .adsbLol: return 3
        case .adsbFi: return 2       // documented 1 req/s
        case .airplanesLive: return 2
        case .openSky: return 15     // anonymous: daily credit budget, 10 s resolution
        }
    }

    /// Max query radius in nautical miles.
    public var maxRadiusNM: Double {
        switch self {
        case .adsbLol, .adsbFi, .airplanesLive: return 250
        case .openSky: return 250
        }
    }
}

public struct Aircraft: Identifiable, Hashable, Sendable {
    public var id: String { hex }

    public var hex: String
    public var callsign: String?
    public var registration: String?
    public var typeCode: String?
    public var typeDescription: String?
    public var position: GeoPoint?
    public var altitudeBaroFt: Int?
    public var altitudeGeomFt: Int?
    public var onGround: Bool
    public var groundSpeedKt: Double?
    public var trackDeg: Double?
    public var headingDeg: Double?
    public var trackRateDegPerSec: Double?
    public var verticalRateFpm: Int?
    public var rollDeg: Double?
    public var squawk: String?
    public var emergency: String?
    public var category: String?
    public var isMilitary: Bool
    public var mach: Double?
    public var indicatedAirspeedKt: Double?
    public var trueAirspeedKt: Double?
    public var windDirectionDeg: Double?
    public var windSpeedKt: Double?
    public var outsideAirTempC: Double?
    public var originCountry: String?
    public var source: DataSourceKind
    /// Time the position was valid (snapshot time minus position age).
    public var positionTimestamp: Date

    public init(hex: String, callsign: String? = nil, registration: String? = nil, typeCode: String? = nil,
                typeDescription: String? = nil, position: GeoPoint?, altitudeBaroFt: Int? = nil,
                altitudeGeomFt: Int? = nil, onGround: Bool = false, groundSpeedKt: Double? = nil,
                trackDeg: Double? = nil, headingDeg: Double? = nil, trackRateDegPerSec: Double? = nil,
                verticalRateFpm: Int? = nil, rollDeg: Double? = nil, squawk: String? = nil,
                emergency: String? = nil, category: String? = nil, isMilitary: Bool = false,
                mach: Double? = nil, indicatedAirspeedKt: Double? = nil, trueAirspeedKt: Double? = nil,
                windDirectionDeg: Double? = nil, windSpeedKt: Double? = nil, outsideAirTempC: Double? = nil,
                originCountry: String? = nil, source: DataSourceKind, positionTimestamp: Date) {
        self.hex = hex.lowercased()
        self.callsign = callsign
        self.registration = registration
        self.typeCode = typeCode
        self.typeDescription = typeDescription
        self.position = position
        self.altitudeBaroFt = altitudeBaroFt
        self.altitudeGeomFt = altitudeGeomFt
        self.onGround = onGround
        self.groundSpeedKt = groundSpeedKt
        self.trackDeg = trackDeg
        self.headingDeg = headingDeg
        self.trackRateDegPerSec = trackRateDegPerSec
        self.verticalRateFpm = verticalRateFpm
        self.rollDeg = rollDeg
        self.squawk = squawk
        self.emergency = emergency
        self.category = category
        self.isMilitary = isMilitary
        self.mach = mach
        self.indicatedAirspeedKt = indicatedAirspeedKt
        self.trueAirspeedKt = trueAirspeedKt
        self.windDirectionDeg = windDirectionDeg
        self.windSpeedKt = windSpeedKt
        self.outsideAirTempC = outsideAirTempC
        self.originCountry = originCountry
        self.source = source
        self.positionTimestamp = positionTimestamp
    }

    /// Best available altitude in feet (0 when on the ground).
    public var altitudeFt: Int? {
        if onGround { return 0 }
        return altitudeBaroFt ?? altitudeGeomFt
    }

    /// Direction of travel used to rotate the icon: track over ground, else heading.
    public var directionDeg: Double? { trackDeg ?? headingDeg }

    public var displayCallsign: String {
        if let c = callsign, !c.isEmpty { return c }
        if let r = registration, !r.isEmpty { return r }
        return hex.uppercased()
    }

    public var squawkAlert: SquawkAlert? {
        SquawkAlert(squawk: squawk, emergencyField: emergency)
    }

    public var isEmergency: Bool { squawkAlert != nil }

    /// Airline ICAO prefix from a callsign like "QFA123" -> "QFA".
    public var airlineICAO: String? {
        guard let c = callsign, c.count >= 4 else { return nil }
        let prefix = String(c.prefix(3))
        guard prefix.allSatisfy({ $0.isLetter }), c.dropFirst(3).first?.isNumber == true else { return nil }
        return prefix.uppercased()
    }

    /// Dead-reckoned position at a given time, for smooth movement between polls.
    /// Capped so stale aircraft don't fly off the map.
    public func predictedPosition(at date: Date, maxExtrapolation: TimeInterval = 30) -> GeoPoint? {
        guard let p = position else { return nil }
        guard !onGround || (groundSpeedKt ?? 0) > 3 else { return p }
        guard let gs = groundSpeedKt, let trk = directionDeg, gs > 0 else { return p }
        let dt = min(max(date.timeIntervalSince(positionTimestamp), 0), maxExtrapolation)
        guard dt > 0 else { return p }
        var heading = trk
        // Integrate turn rate in small steps for curved paths.
        if let rate = trackRateDegPerSec, abs(rate) > 0.05 {
            var point = p
            let steps = max(1, Int(dt.rounded(.up)))
            let stepDt = dt / Double(steps)
            for _ in 0..<steps {
                let distNM = gs * stepDt / 3600
                point = Geo.destination(from: point, bearingDeg: heading, distanceNM: distNM)
                heading = Geo.normalize(heading + rate * stepDt)
            }
            return point
        }
        return Geo.destination(from: p, bearingDeg: heading, distanceNM: gs * dt / 3600)
    }
}

public enum SquawkAlert: String, Sendable, Hashable {
    case hijack = "7500"
    case radioFailure = "7600"
    case emergency = "7700"
    case reported

    public init?(squawk: String?, emergencyField: String?) {
        switch squawk {
        case "7500": self = .hijack
        case "7600": self = .radioFailure
        case "7700": self = .emergency
        default:
            if let e = emergencyField?.lowercased(), !e.isEmpty, e != "none" {
                self = .reported
            } else {
                return nil
            }
        }
    }

    public var title: String {
        switch self {
        case .hijack: return "Unlawful interference (7500)"
        case .radioFailure: return "Radio failure (7600)"
        case .emergency: return "General emergency (7700)"
        case .reported: return "Emergency reported"
        }
    }
}
