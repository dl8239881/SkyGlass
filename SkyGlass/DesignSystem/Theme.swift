import SwiftUI

extension Color {
    init(_ rgb: RGB) { self.init(red: rgb.r, green: rgb.g, blue: rgb.b) }

    static func altitude(_ a: Aircraft) -> Color {
        if a.isEmergency { return .red }
        return Color(AltitudeColor.color(altitudeFt: a.altitudeFt, onGround: a.onGround))
    }
}

extension GeoPoint {
    init(_ c: CLLocationCoordinate2D) { self.init(latitude: c.latitude, longitude: c.longitude) }
    var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}

import CoreLocation

struct StatTile: View {
    let title: String
    let value: String
    var symbol: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            Text(value)
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .glassCard(cornerRadius: 18)
    }
}

/// Altitude legend strip.
struct AltitudeLegend: View {
    var body: some View {
        HStack(spacing: 6) {
            Text("0").font(.caption2)
            LinearGradient(colors: AltitudeColor.stops.map { Color($0.1) }, startPoint: .leading, endPoint: .trailing)
                .frame(width: 120, height: 6)
                .clipShape(Capsule())
            Text("45k ft").font(.caption2)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .glassCapsule()
    }
}
