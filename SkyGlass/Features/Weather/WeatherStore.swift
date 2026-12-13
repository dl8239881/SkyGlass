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
        if forecast == nil { phase = .loading }
        // Forecast is awaited on its own so a slow METAR cannot hold the spinner.
        do {
            let fc = try await HTTPClient.shared.get(OpenMeteoResponse.self, from: OpenMeteoResponse.url(latitude: p.latitude, longitude: p.longitude))
            forecast = fc.toForecast()
            phase = .loaded
            lastLoad = (p, Date())
            RequestLog.record(source: "Open-Meteo", message: nil)
        } catch {
            let msg = (error as? LocalizedError)?.errorDescription ?? "Weather unavailable"
            Log.weather.error("forecast failed: \(msg, privacy: .public)")
            RequestLog.record(source: "Open-Meteo", message: msg)
            if forecast == nil { phase = .failed(msg) }
        }
        await loadMETAR(at: p)
        await loadRadar()
    }

    private func loadMETAR(at p: GeoPoint) async {
        do {
            let reports = try await HTTPClient.shared.get([METARReport].self, from: METARQuery.url(around: p))
            if let nearest = METARQuery.nearest(reports, to: p) {
                metar = nearest
            } else {
                let wide = try await HTTPClient.shared.get([METARReport].self, from: METARQuery.url(around: p, radiusDeg: 2.5))
                metar = METARQuery.nearest(wide, to: p)
            }
            RequestLog.record(source: "METAR", message: nil)
        } catch {
            let msg = (error as? LocalizedError)?.errorDescription ?? "METAR unavailable"
            RequestLog.record(source: "METAR", message: msg)
        }
    }

    private func loadRadar() async {
        do {
            radar = try await HTTPClient.shared.get(RainViewerMaps.self, from: RainViewerMaps.url)
            RequestLog.record(source: "RainViewer", message: nil)
        } catch {
            let msg = (error as? LocalizedError)?.errorDescription ?? "Radar unavailable"
            RequestLog.record(source: "RainViewer", message: msg)
        }
    }

    func refreshRadar() async {
        radar = try? await HTTPClient.shared.get(RainViewerMaps.self, from: RainViewerMaps.url)
    }
}
