import Foundation

/// Decides how long to wait before the next poll: user interval, source floor,
/// exponential backoff on errors, Retry-After on HTTP 429, and slower polling when idle.
public struct PollingPolicy: Sendable {
    public var baseInterval: TimeInterval
    public var maxBackoff: TimeInterval = 120
    public private(set) var consecutiveFailures = 0
    public private(set) var retryAfterUntil: Date?

    public init(baseInterval: TimeInterval) { self.baseInterval = baseInterval }

    public mutating func recordSuccess() {
        consecutiveFailures = 0
        retryAfterUntil = nil
    }

    public mutating func recordFailure(retryAfter: TimeInterval? = nil, now: Date = Date()) {
        consecutiveFailures += 1
        if let retryAfter { retryAfterUntil = now.addingTimeInterval(retryAfter) }
    }

    public func nextDelay(source: DataSourceKind, lowPower: Bool = false, now: Date = Date(),
                          jitter: Double = Double.random(in: 0...0.15)) -> TimeInterval {
        var delay = max(baseInterval, source.minimumInterval)
        if lowPower { delay *= 2 }
        if consecutiveFailures > 0 {
            let exp = pow(2, Double(min(consecutiveFailures, 6)))
            delay = min(maxBackoff, delay * exp)
        }
        if let until = retryAfterUntil {
            delay = max(delay, until.timeIntervalSince(now))
        }
        return delay * (1 + jitter)
    }

    /// Parses an HTTP Retry-After header (seconds or HTTP date).
    public static func parseRetryAfter(_ value: String?, now: Date = Date()) -> TimeInterval? {
        guard let v = value?.trimmingCharacters(in: .whitespaces), !v.isEmpty else { return nil }
        if let s = Double(v) { return max(0, s) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        if let d = f.date(from: v) { return max(0, d.timeIntervalSince(now)) }
        return nil
    }
}

/// Decides whether a viewport change is big enough to justify a new request.
public struct ViewportQuery: Hashable, Sendable {
    public var center: GeoPoint
    public var radiusNM: Double
    public init(center: GeoPoint, radiusNM: Double) { self.center = center; self.radiusNM = radiusNM }

    public func needsRefetch(comparedTo old: ViewportQuery?) -> Bool {
        guard let old else { return true }
        let moved = Geo.distanceNM(center, old.center)
        if moved > old.radiusNM * 0.35 { return true }
        let ratio = radiusNM / max(old.radiusNM, 0.1)
        return ratio > 1.4 || ratio < 0.6
    }

    /// Integer NM radius rounded up to keep URLs cache-friendly.
    public var requestRadius: Int { Int(radiusNM.rounded(.up)) }
}
