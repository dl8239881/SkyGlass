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
public struct NoveltyCardData: Hashable, Sendable {
    public var passengerName: String = "SKY / TRAVELLER"
    public var seat: String = "1A"
    public var gate: String = "G7"
    public var cabin: String = "First"
    public var airlineName: String
    public var flightNumber: String
    public var originCode: String
    public var originCity: String
    public var destinationCode: String
    public var destinationCity: String
    public var departure: Date
    public var arrival: Date?
    public var aircraftType: String?
    public var registration: String?
    public var hex: String

    public init(airlineName: String, flightNumber: String, originCode: String, originCity: String,
                destinationCode: String, destinationCity: String, departure: Date, arrival: Date?,
                aircraftType: String?, registration: String?, hex: String) {
        self.airlineName = airlineName; self.flightNumber = flightNumber
        self.originCode = originCode; self.originCity = originCity
        self.destinationCode = destinationCode; self.destinationCity = destinationCity
        self.departure = departure; self.arrival = arrival
        self.aircraftType = aircraftType; self.registration = registration; self.hex = hex
    }

    /// Build from a real tracked flight. Route may be unknown.
    public static func from(aircraft a: Aircraft, route: FlightRoute?, now: Date = Date()) -> NoveltyCardData {
        let eta = route.flatMap { r in a.position.flatMap { r.eta(from: $0, groundSpeedKt: a.groundSpeedKt, now: now) } }
        var dep = now.addingTimeInterval(-3600)
        if let r = route, let p = a.position, let gs = a.groundSpeedKt, gs > 60 {
            dep = now.addingTimeInterval(-Geo.distanceNM(r.origin.location, p) / gs * 3600 - 900)
        }
        return NoveltyCardData(
            airlineName: route?.airlineName ?? "SkyGlass Airways",
            flightNumber: route?.callsignIATA ?? a.displayCallsign,
            originCode: route?.origin.code ?? "???", originCity: route?.origin.city ?? "Somewhere",
            destinationCode: route?.destination.code ?? "???", destinationCity: route?.destination.city ?? "Elsewhere",
            departure: dep, arrival: eta, aircraftType: a.typeDescription ?? a.typeCode,
            registration: a.registration, hex: a.hex)
    }
}
