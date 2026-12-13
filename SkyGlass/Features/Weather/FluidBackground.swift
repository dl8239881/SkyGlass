import SwiftUI

/// Fluid Meteo-style animated gradient. iOS 18+: animated MeshGradient.
/// iOS 17: drifting blurred colour blobs drawn in a Canvas via TimelineView.
struct FluidBackground: View {
    var family: WeatherCondition.Family
    var isDay: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var palette: [Color] { Self.palette(family: family, isDay: isDay) }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            if #available(iOS 18.0, *) {
                MeshGradient(width: 3, height: 3, points: Self.points(t), colors: Self.meshColors(palette))
            } else {
                blobs(t)
            }
        }
        .animation(.easeInOut(duration: 1.5), value: family)
    }

    private func blobs(_ t: Double) -> some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(palette[0]))
            ctx.addFilter(.blur(radius: 60))
            for (i, color) in palette.enumerated() {
                let phase = Double(i) * 1.7
                let x = size.width * (0.5 + 0.35 * sin(t * 0.08 + phase))
                let y = size.height * (0.5 + 0.35 * cos(t * 0.06 + phase * 1.3))
                let r = max(size.width, size.height) * 0.45
                ctx.fill(Path(ellipseIn: CGRect(x: x - r / 2, y: y - r / 2, width: r, height: r)), with: .color(color.opacity(0.85)))
            }
        }
    }

    static func points(_ t: Double) -> [SIMD2<Float>] {
        func w(_ base: Float, _ speed: Double, _ phase: Double, _ amp: Float = 0.12) -> Float {
            base + amp * Float(sin(t * speed + phase))
        }
        return [
            [0, 0], [0.5, 0], [1, 0],
            [0, w(0.5, 0.21, 0)], [w(0.5, 0.17, 1), w(0.5, 0.23, 2)], [1, w(0.5, 0.19, 3)],
            [0, 1], [w(0.5, 0.13, 4), 1], [1, 1],
        ]
    }

    static func meshColors(_ p: [Color]) -> [Color] {
        [p[0], p[1], p[0], p[2], p[3], p[1], p[3], p[2], p[0]]
    }

    static func palette(family: WeatherCondition.Family, isDay: Bool) -> [Color] {
        func c(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
        switch (family, isDay) {
        case (.clear, true): return [c(0.16, 0.47, 0.95), c(0.35, 0.72, 1.0), c(0.98, 0.78, 0.45), c(0.55, 0.85, 1.0)]
        case (.clear, false): return [c(0.03, 0.05, 0.18), c(0.12, 0.10, 0.38), c(0.25, 0.18, 0.55), c(0.05, 0.20, 0.40)]
        case (.cloudy, true): return [c(0.35, 0.55, 0.85), c(0.65, 0.75, 0.90), c(0.85, 0.88, 0.95), c(0.45, 0.62, 0.85)]
        case (.cloudy, false): return [c(0.08, 0.10, 0.22), c(0.20, 0.22, 0.38), c(0.30, 0.30, 0.45), c(0.12, 0.16, 0.30)]
        case (.overcast, true): return [c(0.45, 0.50, 0.58), c(0.62, 0.66, 0.72), c(0.75, 0.78, 0.82), c(0.52, 0.57, 0.65)]
        case (.overcast, false): return [c(0.12, 0.13, 0.17), c(0.22, 0.24, 0.29), c(0.30, 0.32, 0.36), c(0.16, 0.18, 0.23)]
        case (.rain, true): return [c(0.20, 0.32, 0.48), c(0.30, 0.45, 0.62), c(0.45, 0.58, 0.70), c(0.18, 0.40, 0.55)]
        case (.rain, false): return [c(0.04, 0.08, 0.15), c(0.10, 0.18, 0.28), c(0.15, 0.25, 0.35), c(0.06, 0.14, 0.24)]
        case (.snow, true): return [c(0.70, 0.80, 0.92), c(0.88, 0.92, 0.98), c(0.96, 0.97, 1.0), c(0.75, 0.85, 0.95)]
        case (.snow, false): return [c(0.18, 0.22, 0.35), c(0.32, 0.36, 0.50), c(0.45, 0.48, 0.60), c(0.22, 0.28, 0.42)]
        case (.storm, _): return [c(0.10, 0.08, 0.20), c(0.28, 0.20, 0.42), c(0.45, 0.30, 0.55), c(0.15, 0.12, 0.30)]
        }
    }
}
