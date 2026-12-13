import SwiftUI

/// Flighty-style detail sheet.
struct FlightDetailSheet: View {
    let hex: String
    var onFollow: (String) -> Void

    @Environment(AircraftStore.self) private var store
    @Environment(SettingsStore.self) private var settings
    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss

    @State private var route: FlightRoute?
    @State private var info: AircraftInfo?
    @State private var photo: PlanespottersPhoto?
    @State private var photoImage: UIImage?
    @State private var show3D = false
    @State private var showCard = false

    var body: some View {
        Group {
            if let a = store.aircraft[hex] {
                content(a)
            } else {
                ContentUnavailableView("Aircraft out of range", systemImage: "airplane.circle",
                                       description: Text("No recent position for \(hex.uppercased())."))
            }
        }
        .background(.ultraThinMaterial)
        .task(id: hex) { await enrich() }
        .onDisappear { if store.selectedHex == hex { store.selectedHex = nil } }
        .sheet(isPresented: $show3D) {
            if let a = store.aircraft[hex] { Aircraft3DScreen(hex: a.hex) }
        }
        .sheet(isPresented: $showCard) {
            if let a = store.aircraft[hex] { FlightCardEditor(aircraft: a, route: route) }
        }
    }

    private func content(_ a: Aircraft) -> some View {
        let u = settings.units
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header(a)
                if let route, let p = a.position { routeCard(route, aircraft: a, at: p) }
                actions(a)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    StatTile(title: "Altitude", value: u.altitude(a.altitudeFt, onGround: a.onGround), symbol: "arrow.up.to.line")
                    StatTile(title: "Speed", value: u.speed(a.groundSpeedKt), symbol: "speedometer")
                    StatTile(title: "Vertical", value: u.verticalRate(a.verticalRateFpm), symbol: "arrow.up.arrow.down")
                    StatTile(title: "Track", value: a.directionDeg.map { "\(Int($0))° \(Geo.compassPoint($0))" } ?? "—", symbol: "location.north.line")
                    StatTile(title: "Squawk", value: a.squawk ?? "—", symbol: a.isEmergency ? "exclamationmark.triangle.fill" : "number")
                    StatTile(title: "Type", value: a.typeCode ?? info?.icaoType ?? "—", symbol: "airplane")
                    if let m = a.mach { StatTile(title: "Mach", value: String(format: "%.2f", m)) }
                    if let w = a.windSpeedKt, let d = a.windDirectionDeg { StatTile(title: "Wind", value: "\(Int(d))°/\(Int(w))kt") }
                    if let t = a.outsideAirTempC { StatTile(title: "OAT", value: u.temperature(t)) }
                }
                if let alert = a.squawkAlert {
                    Label(alert.title, systemImage: "exclamationmark.triangle.fill")
                        .font(.headline).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding()
                        .glassCard(tint: .red)
                }
                photoCard
                detailsList(a)
            }
            .padding(16)
        }
    }

    private func header(_ a: Aircraft) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(a.displayCallsign).font(.system(.largeTitle, design: .rounded).weight(.bold))
                Text([route?.airlineName, a.typeDescription ?? info?.type, a.registration].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            Circle().fill(Color.altitude(a)).frame(width: 12, height: 12).padding(.top, 14)
        }
    }

    private func routeCard(_ r: FlightRoute, aircraft a: Aircraft, at p: GeoPoint) -> some View {
        let progress = r.progress(at: p)
        let eta = r.eta(from: p, groundSpeedKt: a.groundSpeedKt)
        return VStack(spacing: 12) {
            HStack {
                airport(r.origin, alignment: .leading)
                Spacer()
                Image(systemName: "airplane").font(.title2).foregroundStyle(.cyan)
                Spacer()
                airport(r.destination, alignment: .trailing)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15)).frame(height: 6)
                    Capsule().fill(LinearGradient(colors: [.cyan, .blue], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, geo.size.width * progress), height: 6)
                    Image(systemName: "airplane")
                        .font(.caption.weight(.bold))
                        .offset(x: max(0, geo.size.width * progress - 8))
                }
            }
            .frame(height: 16)
            HStack {
                Text("\(settings.units.distance(Geo.distanceNM(r.origin.location, p))) flown")
                Spacer()
                if let eta { Text("ETA \(eta.formatted(date: .omitted, time: .shortened))") }
                Spacer()
                Text("\(settings.units.distance(r.remainingNM(from: p))) to go")
            }
            .font(.caption).foregroundStyle(.secondary)
            if !r.isPlausible(for: p) {
                Label("Route from database may not match this flight", systemImage: "questionmark.circle")
                    .font(.caption2).foregroundStyle(.orange)
            }
        }
        .padding(16)
        .glassCard()
    }

    private func airport(_ ap: AirportInfo, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(ap.code).font(.system(.title, design: .rounded).weight(.heavy))
            Text(ap.city).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    private func actions(_ a: Aircraft) -> some View {
        GlassGroup(spacing: 8) {
            HStack(spacing: 8) {
                Button { onFollow(a.hex) } label: { Label("Follow", systemImage: "scope") }
                    .glassButton(prominent: true)
                Button { show3D = true } label: { Label("3D", systemImage: "cube.transparent") }
                    .glassButton()
                Button { library.toggleTracked(a) } label: {
                    Label("Track", systemImage: library.isTracked(a.hex) ? "bell.fill" : "bell")
                }
                .glassButton()
                Button { library.toggleFavorite(a) } label: {
                    Image(systemName: library.isFavorite(a.hex) ? "star.fill" : "star")
                }
                .glassButton()
                Button { showCard = true } label: { Image(systemName: "ticket") }
                    .glassButton()
                    .accessibilityLabel("Create novelty flight card")
            }
            .labelStyle(.titleAndIcon)
            .font(.subheadline.weight(.semibold))
        }
    }

    @ViewBuilder private var photoCard: some View {
        if let photo {
            // planespotters.net terms: photographer credit visible next to the image, tap opens their page.
            Link(destination: photo.link) {
                VStack(alignment: .leading, spacing: 6) {
                    Group {
                        if let img = photoImage {
                            Image(uiImage: img).resizable().scaledToFill()
                        } else {
                            Rectangle().fill(.gray.opacity(0.2)).overlay(ProgressView())
                        }
                    }
                    .frame(height: 190).frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    Text("© \(photo.photographer) · planespotters.net")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .task(id: photo.id) { photoImage = await EnrichmentService.shared.image(at: photo.bestImage.src) }
        }
    }

    private func detailsList(_ a: Aircraft) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            row("ICAO hex", a.hex.uppercased())
            row("Registration", a.registration ?? info?.registration ?? "—")
            row("Operator", info?.owner ?? route?.airlineName ?? "—")
            row("Manufacturer", info?.manufacturer ?? "—")
            row("Category", a.category ?? "—")
            if a.isMilitary { row("Flags", "Military") }
            if let c = a.originCountry { row("Country", c) }
            row("Source", a.source.displayName)
            row("Position age", "\(Int(Date().timeIntervalSince(a.positionTimestamp))) s")
        }
        .font(.subheadline)
        .padding(16)
        .glassCard()
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k).foregroundStyle(.secondary); Spacer(); Text(v).monospaced() }
    }

    private static func route(for callsign: String?) async -> FlightRoute? {
        guard let callsign, !callsign.isEmpty else { return nil }
        return await EnrichmentService.shared.route(for: callsign)
    }

    private func enrich() async {
        guard let a = store.aircraft[hex] else { return }
        async let r = Self.route(for: a.callsign)
        async let i = EnrichmentService.shared.aircraftInfo(hex: a.hex)
        async let p = EnrichmentService.shared.photo(hex: a.hex, registration: a.registration)
        route = await r
        info = await i
        photo = await p
    }
}
