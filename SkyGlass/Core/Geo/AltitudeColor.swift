import Foundation

/// tar1090/FR24-style altitude colour ramp. Returns RGB components 0...1 so Core stays UI-free.
public struct RGB: Hashable, Sendable {
    public var r: Double, g: Double, b: Double
    public init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
}

public enum AltitudeColor {
    /// (feet, colour) stops.
    public static let stops: [(Double, RGB)] = [
        (0, RGB(0.95, 0.45, 0.10)),      // orange – low
        (2_000, RGB(1.00, 0.62, 0.00)),
        (4_000, RGB(1.00, 0.84, 0.00)),  // yellow
        (8_000, RGB(0.55, 0.85, 0.20)),  // green
        (14_000, RGB(0.10, 0.80, 0.55)),
        (20_000, RGB(0.10, 0.70, 0.95)), // cyan/blue
        (30_000, RGB(0.30, 0.45, 1.00)),
        (40_000, RGB(0.75, 0.30, 1.00)), // violet – high
        (45_000, RGB(0.95, 0.30, 0.85)),
    ]
    public static let ground = RGB(0.55, 0.55, 0.60)

    public static func color(altitudeFt: Int?, onGround: Bool = false) -> RGB {
        if onGround { return ground }
        guard let alt = altitudeFt else { return ground }
        let a = Double(alt)
        if a <= stops[0].0 { return stops[0].1 }
        for i in 1..<stops.count where a <= stops[i].0 {
            let (a0, c0) = stops[i - 1]
            let (a1, c1) = stops[i]
            let t = (a - a0) / (a1 - a0)
            return RGB(c0.r + (c1.r - c0.r) * t, c0.g + (c1.g - c0.g) * t, c0.b + (c1.b - c0.b) * t)
        }
        return stops[stops.count - 1].1
    }
}
