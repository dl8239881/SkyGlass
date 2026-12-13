import Foundation

/// RainViewer public weather-maps.json (verified live Dec 2026).
/// Tiles: {host}{path}/{size}/{z}/{x}/{y}/{color}/{smooth}_{snow}.png
public struct RainViewerMaps: Decodable, Sendable {
    public let version: String?
    public let generated: Int
    public let host: String
    public let radar: Radar

    public struct Radar: Decodable, Sendable {
        public let past: [Frame]
        public let nowcast: [Frame]?
    }

    public struct Frame: Decodable, Hashable, Sendable, Identifiable {
        public var id: Int { time }
        public let time: Int
        public let path: String
        public var date: Date { Date(timeIntervalSince1970: TimeInterval(time)) }
    }

    public static let url = URL(string: "https://api.rainviewer.com/public/weather-maps.json")!

    public var frames: [Frame] { radar.past + (radar.nowcast ?? []) }

    /// URL template for MKTileOverlay ({z}/{x}/{y} placeholders). Colour scheme 2 = Universal Blue.
    public func tileTemplate(for frame: Frame, size: Int = 256, color: Int = 2, smooth: Bool = true, snow: Bool = true) -> String {
        "\(host)\(frame.path)/\(size)/{z}/{x}/{y}/\(color)/\(smooth ? 1 : 0)_\(snow ? 1 : 0).png"
    }

    public static func tileURL(template: String, z: Int, x: Int, y: Int) -> URL? {
        URL(string: template.replacingOccurrences(of: "{z}", with: String(z))
            .replacingOccurrences(of: "{x}", with: String(x))
            .replacingOccurrences(of: "{y}", with: String(y)))
    }
}
