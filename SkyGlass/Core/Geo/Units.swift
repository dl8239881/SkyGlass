import Foundation

public enum SpeedUnit: String, CaseIterable, Codable, Sendable, Identifiable {
    case knots, kmh, mph
    public var id: String { rawValue }
    public var label: String { switch self { case .knots: return "kt"; case .kmh: return "km/h"; case .mph: return "mph" } }
    public func fromKnots(_ kt: Double) -> Double {
        switch self { case .knots: return kt; case .kmh: return kt * 1.852; case .mph: return kt * 1.150779 }
    }
}

public enum AltitudeUnit: String, CaseIterable, Codable, Sendable, Identifiable {
    case feet, meters
    public var id: String { rawValue }
    public var label: String { self == .feet ? "ft" : "m" }
    public func fromFeet(_ ft: Double) -> Double { self == .feet ? ft : ft * 0.3048 }
}

public enum DistanceUnit: String, CaseIterable, Codable, Sendable, Identifiable {
    case nauticalMiles, kilometers, miles
    public var id: String { rawValue }
    public var label: String { switch self { case .nauticalMiles: return "nm"; case .kilometers: return "km"; case .miles: return "mi" } }
    public func fromNM(_ nm: Double) -> Double {
        switch self { case .nauticalMiles: return nm; case .kilometers: return nm * 1.852; case .miles: return nm * 1.150779 }
    }
}

public enum TemperatureUnit: String, CaseIterable, Codable, Sendable, Identifiable {
    case celsius, fahrenheit
    public var id: String { rawValue }
    public var label: String { self == .celsius ? "°C" : "°F" }
    public func fromCelsius(_ c: Double) -> Double { self == .celsius ? c : c * 9 / 5 + 32 }
}

public struct UnitPreferences: Hashable, Sendable {
    public var speed: SpeedUnit
    public var altitude: AltitudeUnit
    public var distance: DistanceUnit
    public var temperature: TemperatureUnit
    public init(speed: SpeedUnit = .knots, altitude: AltitudeUnit = .feet,
                distance: DistanceUnit = .nauticalMiles, temperature: TemperatureUnit = .celsius) {
        self.speed = speed; self.altitude = altitude; self.distance = distance; self.temperature = temperature
    }

    public func altitude(_ ft: Int?, onGround: Bool = false) -> String {
        if onGround { return "Ground" }
        guard let ft else { return "—" }
        let v = altitude.fromFeet(Double(ft))
        if altitude == .feet, ft >= 18_000 { return "FL\(String(format: "%03d", ft / 100))" }
        return "\(Self.grouped(v)) \(altitude.label)"
    }
    public func speed(_ kt: Double?) -> String {
        guard let kt else { return "—" }
        return "\(Int(speed.fromKnots(kt).rounded())) \(speed.label)"
    }
    public func distance(_ nm: Double?) -> String {
        guard let nm else { return "—" }
        let v = distance.fromNM(nm)
        return v < 10 ? String(format: "%.1f", v) + " " + distance.label : "\(Int(v.rounded())) \(distance.label)"
    }
    public func temperature(_ c: Double?) -> String {
        guard let c else { return "—" }
        return "\(Int(temperature.fromCelsius(c).rounded()))°"
    }
    public func verticalRate(_ fpm: Int?) -> String {
        guard let fpm else { return "—" }
        let arrow = fpm > 100 ? "↑" : (fpm < -100 ? "↓" : "→")
        let value = altitude == .feet ? Double(fpm) : Double(fpm) * 0.00508
        let unit = altitude == .feet ? "fpm" : "m/s"
        return altitude == .feet ? "\(arrow) \(Self.grouped(abs(value))) \(unit)" : arrow + " " + String(format: "%.1f", abs(value)) + " " + unit
    }

    static func grouped(_ v: Double) -> String {
        let n = Int(v.rounded())
        let s = String(abs(n))
        var out = ""
        for (i, ch) in s.reversed().enumerated() {
            if i > 0 && i % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        return (n < 0 ? "-" : "") + String(out.reversed())
    }
}
