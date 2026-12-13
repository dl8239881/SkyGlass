import Foundation

public enum Geo {
    public static let earthRadiusM = 6_371_008.8
    public static let metersPerNM = 1852.0

    @inlinable public static func rad(_ d: Double) -> Double { d * .pi / 180 }
    @inlinable public static func deg(_ r: Double) -> Double { r * 180 / .pi }
    @inlinable public static func normalize(_ d: Double) -> Double {
        let v = d.truncatingRemainder(dividingBy: 360)
        return v < 0 ? v + 360 : v
    }

    /// Great-circle distance in metres (haversine).
    public static func distanceM(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let dLat = rad(b.latitude - a.latitude)
        let dLon = rad(b.longitude - a.longitude)
        let h = sin(dLat / 2) * sin(dLat / 2) +
            cos(rad(a.latitude)) * cos(rad(b.latitude)) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * earthRadiusM * atan2(sqrt(h), sqrt(max(0, 1 - h)))
    }

    public static func distanceNM(_ a: GeoPoint, _ b: GeoPoint) -> Double { distanceM(a, b) / metersPerNM }

    /// Initial bearing from a to b, degrees true 0..<360.
    public static func bearing(from a: GeoPoint, to b: GeoPoint) -> Double {
        let p1 = rad(a.latitude), p2 = rad(b.latitude)
        let dl = rad(b.longitude - a.longitude)
        let y = sin(dl) * cos(p2)
        let x = cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)
        return normalize(deg(atan2(y, x)))
    }

    /// Point reached travelling distanceNM along bearingDeg.
    public static func destination(from p: GeoPoint, bearingDeg: Double, distanceNM: Double) -> GeoPoint {
        let delta = distanceNM * metersPerNM / earthRadiusM
        let theta = rad(bearingDeg)
        let p1 = rad(p.latitude), l1 = rad(p.longitude)
        let p2 = asin(sin(p1) * cos(delta) + cos(p1) * sin(delta) * cos(theta))
        let l2 = l1 + atan2(sin(theta) * sin(delta) * cos(p1), cos(delta) - sin(p1) * sin(p2))
        var lon = deg(l2)
        lon = (lon + 540).truncatingRemainder(dividingBy: 360) - 180
        return GeoPoint(latitude: deg(p2), longitude: lon)
    }

    /// Elevation angle (degrees above the horizon) of a target at altitude, seen by an observer,
    /// corrected for Earth curvature (4/3 effective radius for standard refraction).
    public static func elevationAngle(observer: GeoPoint, observerAltM: Double = 0,
                                      target: GeoPoint, targetAltM: Double) -> Double {
        let d = distanceM(observer, target)
        guard d > 1 else { return 90 }
        let effectiveR = earthRadiusM * 4 / 3
        let drop = d * d / (2 * effectiveR)
        return deg(atan2(targetAltM - observerAltM - drop, d))
    }

    /// Radius (NM) that covers a viewport given its span in degrees, clamped to source limits.
    public static func viewportRadiusNM(center: GeoPoint, latitudeDelta: Double, longitudeDelta: Double,
                                        maxNM: Double = 250, minNM: Double = 5) -> Double {
        let corner = GeoPoint(latitude: min(90, center.latitude + latitudeDelta / 2),
                              longitude: center.longitude + longitudeDelta / 2)
        let r = distanceNM(center, corner)
        return min(maxNM, max(minNM, r.isFinite ? r : maxNM))
    }

    /// 16-point compass name.
    public static func compassPoint(_ bearing: Double) -> String {
        let names = ["N","NNE","NE","ENE","E","ESE","SE","SSE","S","SSW","SW","WSW","W","WNW","NW","NNW"]
        let i = Int((normalize(bearing) / 22.5).rounded()) % 16
        return names[i]
    }

    /// Smallest signed difference b - a in degrees (-180...180).
    public static func angleDelta(_ a: Double, _ b: Double) -> Double {
        var d = normalize(b) - normalize(a)
        if d > 180 { d -= 360 }
        if d < -180 { d += 360 }
        return d
    }
}
