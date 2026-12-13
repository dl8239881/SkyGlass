import SwiftUI
import CoreLocation

struct WeatherView: View {
    @Environment(WeatherStore.self) private var weather
    @Environment(LocationManager.self) private var location
    @Environment(SettingsStore.self) private var settings
    @State private var showRadar = false

    private var fallbackPoint: GeoPoint { GeoPoint(latitude: -31.95, longitude: 115.86) }

    var body: some View {
        let cur = weather.forecast?.current
        ZStack {
            FluidBackground(family: cur?.condition.family ?? .clear, isDay: cur?.isDay ?? true)
                .ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    switch weather.phase {
                    case .failed(let msg) where weather.forecast == nil:
                        ContentUnavailableView {
                            Label("Weather unavailable", systemImage: "cloud.slash")
                        } description: { Text(msg) } actions: {
                            Button("Retry") { Task { await load(force: true) } }.glassButton(prominent: true)
                        }
                    case .loading where weather.forecast == nil, .idle:
                        ProgressView().padding(.top, 120)
                    default:
                        if let f = weather.forecast { forecastContent(f) }
                    }
                }
                .padding(16)
            }
            .refreshable { await load(force: true) }
        }
        .foregroundStyle(.white)
        .task { location.request(); await load() }
        .onChange(of: location.location) { _, _ in Task { await load() } }
        .fullScreenCover(isPresented: $showRadar) {
            RadarScreen(center: (location.point ?? fallbackPoint).coordinate)
        }
    }

    private func load(force: Bool = false) async {
        await weather.load(at: location.point ?? fallbackPoint, force: force)
    }

    @ViewBuilder
    private func forecastContent(_ f: WeatherForecast) -> some View {
        let u = settings.units
        if let c = f.current {
            VStack(spacing: 4) {
                Image(systemName: c.condition.symbolName(isDay: c.isDay))
                    .symbolRenderingMode(.multicolor).font(.system(size: 54))
                Text(u.temperature(c.temperatureC)).font(.system(size: 88, weight: .thin, design: .rounded))
                Text(c.condition.description).font(.title3.weight(.medium))
                if let today = f.daily.first {
                    Text("H \(u.temperature(today.maxC))  L \(u.temperature(today.minC))  · Feels \(u.temperature(c.apparentC))")
                        .font(.subheadline).opacity(0.85)
                }
            }
            .padding(.top, 30)
            .shadow(color: .black.opacity(0.2), radius: 8)
        }
        hourly(f)
        if let m = weather.metar { METARCard(metar: m) }
        aviation(f)
        daily(f)
        Button { showRadar = true } label: {
            Label("Precipitation radar", systemImage: "dot.radiowaves.left.and.right").frame(maxWidth: .infinity)
        }
        .glassButton(prominent: true)
        Text("Forecast: Open-Meteo.com · METAR: aviationweather.gov · Radar: RainViewer")
            .font(.caption2).opacity(0.7).padding(.bottom, 30)
    }

    private func hourly(_ f: WeatherForecast) -> some View {
        let hours = f.upcomingHours()
        return VStack(alignment: .leading, spacing: 10) {
            Label("Hourly", systemImage: "clock").font(.caption.weight(.semibold)).opacity(0.8)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
                    ForEach(hours) { h in
                        VStack(spacing: 8) {
                            Text(h.time.formatted(Date.FormatStyle(timeZone: f.timeZone).hour()))
                                .font(.caption.weight(.semibold))
                            Image(systemName: h.condition.symbolName(isDay: h.isDay)).symbolRenderingMode(.multicolor).frame(height: 24)
                            if let pp = h.precipProbability, pp >= 20 {
                                Text("\(Int(pp))%").font(.caption2).foregroundStyle(.cyan)
                            }
                            Text(settings.units.temperature(h.temperatureC)).font(.headline)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(14)
        .glassCard()
    }

    /// Aviation layers: wind (surface + 850 hPa ≈ 5,000 ft), cloud layers, visibility.
    private func aviation(_ f: WeatherForecast) -> some View {
        let u = settings.units
        let c = f.current
        let h = f.upcomingHours(count: 1).first
        return VStack(alignment: .leading, spacing: 10) {
            Label("Aviation", systemImage: "airplane.circle").font(.caption.weight(.semibold)).opacity(0.8)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                windTile("Surface wind", dir: c?.windDirDeg, kt: c?.windKt, gust: c?.gustKt)
                windTile("Wind 850 hPa", dir: h?.wind850DirDeg, kt: h?.wind850Kt, gust: nil)
                StatTile(title: "Visibility", value: c?.visibilityM.map { $0 >= 10_000 ? "10+ km" : String(format: "%.1f km", $0 / 1000) } ?? "—", symbol: "eye")
                StatTile(title: "Pressure", value: c?.pressureHPa.map { "\(Int($0)) hPa" } ?? "—", symbol: "gauge.with.dots.needle.33percent")
            }
            if let h {
                HStack(spacing: 10) {
                    cloudBar("Low", h.cloudLow)
                    cloudBar("Mid", h.cloudMid)
                    cloudBar("High", h.cloudHigh)
                }
            }
            Text("Wind speeds shown in \(u.speed.label == "kt" ? "knots" : u.speed.label).").font(.caption2).opacity(0.6)
        }
        .padding(14)
        .glassCard()
    }

    private func windTile(_ title: String, dir: Double?, kt: Double?, gust: Double?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.caption2.weight(.semibold)).textCase(.uppercase).opacity(0.7)
                Text(settings.units.speed(kt)).font(.title3.weight(.semibold))
                if let gust { Text("G \(settings.units.speed(gust))").font(.caption).opacity(0.8) }
            }
            Spacer()
            if let dir {
                Image(systemName: "location.north.fill")
                    .rotationEffect(.degrees(dir + 180)) // wind FROM dir -> arrow points downwind
                    .font(.title2)
            }
        }
        .padding(12)
        .glassCard(cornerRadius: 18)
    }

    private func cloudBar(_ label: String, _ value: Double?) -> some View {
        VStack(spacing: 6) {
            GeometryReader { g in
                ZStack(alignment: .bottom) {
                    Capsule().fill(.white.opacity(0.15))
                    Capsule().fill(.white.opacity(0.75)).frame(height: g.size.height * CGFloat((value ?? 0) / 100))
                }
            }
            .frame(height: 60)
            Text("\(label) \(Int(value ?? 0))%").font(.caption2)
        }
        .frame(maxWidth: .infinity)
    }

    private func daily(_ f: WeatherForecast) -> some View {
        let lo = f.daily.compactMap(\.minC).min() ?? 0
        let hi = f.daily.compactMap(\.maxC).max() ?? 1
        return VStack(alignment: .leading, spacing: 8) {
            Label("10-day forecast", systemImage: "calendar").font(.caption.weight(.semibold)).opacity(0.8)
            ForEach(f.daily) { d in
                HStack {
                    Text(d.date.formatted(Date.FormatStyle(timeZone: f.timeZone).weekday(.abbreviated)))
                        .frame(width: 44, alignment: .leading)
                    Image(systemName: d.condition.symbolName(isDay: true)).symbolRenderingMode(.multicolor).frame(width: 30)
                    Text(settings.units.temperature(d.minC)).frame(width: 38).opacity(0.7)
                    GeometryReader { g in
                        let w = g.size.width
                        let span = max(hi - lo, 1)
                        let x0 = w * CGFloat(((d.minC ?? lo) - lo) / span)
                        let x1 = w * CGFloat(((d.maxC ?? hi) - lo) / span)
                        ZStack(alignment: .leading) {
                            Capsule().fill(.white.opacity(0.15)).frame(height: 5)
                            Capsule().fill(LinearGradient(colors: [.cyan, .yellow, .orange], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(5, x1 - x0), height: 5).offset(x: x0)
                        }
                        .frame(maxHeight: .infinity)
                    }
                    Text(settings.units.temperature(d.maxC)).frame(width: 38)
                }
                .font(.subheadline.weight(.medium))
                .frame(height: 30)
            }
        }
        .padding(14)
        .glassCard()
    }
}

struct METARCard: View {
    let metar: METARReport
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("METAR \(metar.icaoId)", systemImage: "antenna.radiowaves.left.and.right")
                    .font(.caption.weight(.semibold)).opacity(0.8)
                Spacer()
                Text(metar.flightCategory.rawValue)
                    .font(.caption.bold())
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(color.opacity(0.85), in: Capsule())
            }
            if let name = metar.name { Text(name).font(.headline) }
            Text(metar.rawOb).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
            HStack {
                Text("Wind \(metar.windDescription)")
                Spacer()
                if let c = metar.ceilingFt { Text("Ceiling \(c) ft") }
                if let obs = metar.observed { Text(obs, style: .relative) + Text(" ago") }
            }
            .font(.caption).opacity(0.85)
        }
        .padding(14)
        .glassCard()
    }

    private var color: Color {
        switch metar.flightCategory {
        case .VFR: return .green
        case .MVFR: return .blue
        case .IFR: return .red
        case .LIFR: return .purple
        case .unknown: return .gray
        }
    }
}
