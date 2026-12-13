import Foundation

public struct TrackPoint: Hashable, Sendable, Codable {
    public var position: GeoPoint
    public var altitudeFt: Int?
    public var time: Date
}

/// Bounded per-aircraft breadcrumb trail.
public struct TrackHistory: Sendable {
    public private(set) var points: [String: [TrackPoint]] = [:]
    public var maxPointsPerAircraft = 400
    public var minSpacingM = 150.0

    public init() {}

    public mutating func record(_ aircraft: [Aircraft]) {
        for a in aircraft {
            guard let p = a.position else { continue }
            var list = points[a.hex] ?? []
            if let last = list.last, Geo.distanceM(last.position, p) < minSpacingM { continue }
            list.append(TrackPoint(position: p, altitudeFt: a.altitudeFt, time: a.positionTimestamp))
            if list.count > maxPointsPerAircraft { list.removeFirst(list.count - maxPointsPerAircraft) }
            points[a.hex] = list
        }
    }

    /// Drop trails of aircraft not seen for a while.
    public mutating func prune(olderThan cutoff: Date) {
        points = points.filter { ($0.value.last?.time ?? .distantPast) >= cutoff }
    }

    public func trail(for hex: String) -> [TrackPoint] { points[hex] ?? [] }
}

/// Detects state transitions worth notifying about for tracked flights.
public enum FlightEvent: Hashable, Sendable {
    case emergency(SquawkAlert)
    case landed
    case tookOff
}

public enum FlightEventDetector {
    public static func events(previous: Aircraft?, current: Aircraft) -> [FlightEvent] {
        var out: [FlightEvent] = []
        if let alert = current.squawkAlert, previous?.squawkAlert != alert {
            out.append(.emergency(alert))
        }
        guard let previous else { return out }
        let wasAirborne = !previous.onGround && (previous.altitudeFt ?? 0) > 300
        let isLanded = current.onGround || ((current.altitudeFt ?? 10_000) < 200 && (current.groundSpeedKt ?? 200) < 70)
        if wasAirborne && isLanded { out.append(.landed) }
        if previous.onGround && !current.onGround && (current.altitudeFt ?? 0) > 500 { out.append(.tookOff) }
        return out
    }
}
