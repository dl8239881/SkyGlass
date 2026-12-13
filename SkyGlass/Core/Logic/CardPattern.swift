import Foundation

/// Generates a purely decorative, NON-encoding stripe pattern for the novelty flight card.
///
/// Safety design (deliberate): this is NOT a barcode. It does not implement IATA BCBP,
/// PDF417, Aztec, Code128 or any symbology. Widths are pseudo-random from a hash of the
/// flight id, there are no start/stop/quiet-zone guards, and stripe widths vary
/// continuously (not in integer module multiples), so scanners cannot decode it.
public enum CardPattern {
    public struct Stripe: Hashable, Sendable { public var x: Double; public var width: Double; public var opacity: Double }

    public static func stripes(seed: String, totalWidth: Double, count: Int = 54) -> [Stripe] {
        var rng = SplitMix64(seed: fnv1a(seed))
        var raw: [(Double, Double, Double)] = []
        for _ in 0..<count {
            let w = 0.6 + Double(rng.next() % 1000) / 1000 * 3.1   // continuous, non-modular widths
            let gap = 0.9 + Double(rng.next() % 1000) / 1000 * 2.7
            let op = 0.25 + Double(rng.next() % 1000) / 1000 * 0.75 // varying opacity breaks binary contrast
            raw.append((w, gap, op))
        }
        let sum = raw.reduce(0) { $0 + $1.0 + $1.1 }
        let scale = totalWidth / max(sum, 1)
        var x = 0.0
        return raw.map { w, gap, op in
            defer { x += (w + gap) * scale }
            return Stripe(x: x, width: w * scale, opacity: op)
        }
    }

    /// The only machine-readable content allowed on the card: a link to public live tracking.
    public static func trackingURL(hex: String) -> URL {
        URL(string: "https://globe.adsb.lol/?icao=\(hex.lowercased())")!
    }

    static func fnv1a(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for b in s.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
        return h
    }

    struct SplitMix64 {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }
}

/// Fun, editable fields for the novelty card. Seat / name / gate / times are user-editable.
public enum CardText {
    /// Unknown flight data is a dash, never a blank or a made-up place name.
    public static func dash(_ value: String?) -> String {
        let t = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if t.isEmpty || t == "???" { return "—" }
        return t
    }
}

public struct NoveltyCardData: Hashable, Sendable {
    public var passengerName: String = "SKY / TRAVELLER"
    public var seat: String = "1A"
    public var gate: String = "G7"
    public var cabin: String = "First"
    public var airlineName: String
    public var flightNumber: String
    public var originCode: String
    public var originCity: String
    public var originName: String
    public var destinationCode: String
    public var destinationCity: String
    public var destinationName: String
    public var departure: Date?
    public var arrival: Date?
    public var distanceNM: Double?
    public var duration: TimeInterval?
    public var aircraftType: String?
    public var registration: String?
    public var hex: String

    public init(airlineName: String, flightNumber: String, originCode: String, originCity: String,
                originName: String = "", destinationCode: String, destinationCity: String,
                destinationName: String = "", departure: Date?, arrival: Date?,
                distanceNM: Double? = nil, duration: TimeInterval? = nil,
                aircraftType: String?, registration: String?, hex: String) {
        self.airlineName = airlineName; self.flightNumber = flightNumber
        self.originCode = originCode; self.originCity = originCity; self.originName = originName
        self.destinationCode = destinationCode; self.destinationCity = destinationCity
        self.destinationName = destinationName
        self.departure = departure; self.arrival = arrival
        self.distanceNM = distanceNM; self.duration = duration
        self.aircraftType = aircraftType; self.registration = registration; self.hex = hex
    }

    /// Build from a real tracked flight. Route may be unknown.
    /// Times are estimated from position, ground speed and remaining distance.
    /// adsbdb does not publish a schedule, so there is no scheduled time to prefer.
    public static func from(aircraft a: Aircraft, route: FlightRoute?, now: Date = Date()) -> NoveltyCardData {
        var departure: Date?
        var arrival: Date?
        var distance: Double?
        var duration: TimeInterval?
        if let r = route {
            distance = r.totalDistanceNM
            if let p = a.position, let gs = a.groundSpeedKt, gs > 40, r.totalDistanceNM > 1 {
                let flown = Geo.distanceNM(r.origin.location, p)
                let remaining = r.remainingNM(from: p)
                let nearOrigin = flown < 20
                let nearDest = remaining < 20
                if a.onGround && nearDest {
                    arrival = now
                    departure = now.addingTimeInterval(-r.totalDistanceNM / gs * 3600)
                } else if a.onGround && nearOrigin {
                    departure = now
                    arrival = now.addingTimeInterval(r.totalDistanceNM / gs * 3600)
                } else {
                    departure = now.addingTimeInterval(-flown / gs * 3600)
                    arrival = now.addingTimeInterval(remaining / gs * 3600)
                }
                if let departure, let arrival { duration = max(0, arrival.timeIntervalSince(departure)) }
            } else if let gs = a.groundSpeedKt, gs > 40 {
                duration = r.totalDistanceNM / gs * 3600
            }
        }
        let flight = route?.callsignIATA ?? route?.callsign ?? a.callsign
        return NoveltyCardData(
            airlineName: route?.airlineName ?? "",
            flightNumber: flight ?? "",
            originCode: route?.origin.code ?? "",
            originCity: route?.origin.city ?? "",
            originName: route?.origin.name ?? "",
            destinationCode: route?.destination.code ?? "",
            destinationCity: route?.destination.city ?? "",
            destinationName: route?.destination.name ?? "",
            departure: departure, arrival: arrival,
            distanceNM: distance, duration: duration,
            aircraftType: a.typeDescription ?? a.typeCode,
            registration: a.registration, hex: a.hex)
    }
}
