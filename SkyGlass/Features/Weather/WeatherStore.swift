import Foundation
import Observation

@MainActor
@Observable
final class WeatherStore {
    enum Phase: Equatable { case idle, loading, loaded, failed(String) }
    private(set) var forecast: WeatherForecast?
    private(set) var metar: METARReport?
    private(set) var radar: RainViewerMaps?
    private(set) var phase: Phase = .idle
    private(set) var placeName: String?
    private var lastLoad: (GeoPoint, Date)?

    func load(at p: GeoPoint, force: Bool = false) async {
        if !force, case let (lp, t)? = lastLoad, Geo.distanceNM(lp, p) < 5, Date().timeIntervalSince(t) < 600 { return }
        phase = forecast == nil ? .loading : phase
        async let fc = HTTPClient.shared.get(OpenMeteoResponse.self, from: OpenMeteoResponse.url(latitude: p.latitude, longitude: p.longitude))
        async let mt = HTTPClient.shared.get([METARReport].self, from: METARQuery.url(around: p))
        async let rv = HTTPClient.shared.get(RainViewerMaps.self, from: RainViewerMaps.url)
        do {
            forecast = try await fc.toForecast()
            phase = .loaded
            lastLoad = (p, Date())
        } catch {
            Log.weather.error("forecast failed: \(error.localizedDescription, privacy: .public)")
            phase = .failed((error as? LocalizedError)?.errorDescription ?? "Weather unavailable")
        }
        if let reports = try? await mt {
            metar = METARQuery.nearest(reports, to: p)
        } else if let wide = try? await HTTPClient.shared.get([METARReport].self, from: METARQuery.url(around: p, radiusDeg: 2.5)) {
            metar = METARQuery.nearest(wide, to: p)
        }
        radar = try? await rv
    }

    func refreshRadar() async {
        radar = try? await HTTPClient.shared.get(RainViewerMaps.self, from: RainViewerMaps.url)
    }
}
