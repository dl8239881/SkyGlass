import SwiftUI
import MapKit

struct LiveMapView: View {
    @Environment(AircraftStore.self) private var store
    @Environment(SettingsStore.self) private var settings
    @Environment(LocationManager.self) private var location

    @State private var position: MapCameraPosition = .userLocation(fallback: .camera(
        MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: -31.95, longitude: 115.86), distance: 250_000, heading: 0, pitch: 0)))
    @State private var followHex: String?
    @State private var showSearch = false
    @State private var showFilters = false
    @State private var showRadar = false
    @State private var detailHex: String?
    @State private var lastCenter: CLLocationCoordinate2D?
    @State private var is3D = false

    var body: some View {
        ZStack(alignment: .top) {
            TimelineView(.periodic(from: .now, by: settings.smoothMotion ? 1 : 5)) { context in
                map(now: context.date)
            }
            .ignoresSafeArea(edges: .bottom)

            topBar
            loadError
        }
        .overlay(alignment: .bottomTrailing) { controls.padding(.trailing, 14).padding(.bottom, 24) }
        .overlay(alignment: .bottomLeading) {
            VStack(alignment: .leading, spacing: 8) {
                if let f = followHex, let a = store.aircraft[f] { followChip(a) }
                AltitudeLegend()
            }
            .padding(.leading, 14).padding(.bottom, 24)
        }
        .sheet(item: Binding(get: { detailHex.map(IdentifiedHex.init) }, set: { detailHex = $0?.id })) { item in
            FlightDetailSheet(hex: item.id, onFollow: { follow($0) })
                .presentationDetents([.fraction(0.42), .large])
                .presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.42)))
                .presentationBackground(.clear)
        }
        .sheet(isPresented: $showSearch) {
            SearchView { a in
                showSearch = false
                select(a, recenter: true)
            }
        }
        .sheet(isPresented: $showFilters) { FilterSheet().presentationDetents([.medium, .large]) }
        .fullScreenCover(isPresented: $showRadar) {
            RadarScreen(center: lastCenter ?? location.location?.coordinate ?? CLLocationCoordinate2D(latitude: -31.95, longitude: 115.86))
        }
        .onAppear {
            location.request()
            // Don't wait for the map camera. A just-opened map of Australia is centred
            // on the continent, not on the phone, so the first query missed Perth.
            store.noteUserLocation(location.point ?? GeoPoint(latitude: -31.95, longitude: 115.86))
            store.start()
        }
        .onChange(of: location.location) { _, loc in
            if let loc { store.noteUserLocation(GeoPoint(loc.coordinate)) }
        }
        .onChange(of: store.selectedHex) { _, hex in if hex != nil { detailHex = hex } }
        .task(id: followHex) { await followLoop() }
    }

    // MARK: Map

    @MapContentBuilder
    private func mapContent(now: Date) -> some MapContent {
        UserAnnotation()
        if settings.showTrails, let sel = store.selectedHex {
            let trail = store.trail(for: sel).map { $0.position.coordinate }
            if trail.count > 1 {
                MapPolyline(coordinates: trail)
                    .stroke(.cyan.gradient, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
        }
        ForEach(store.visible) { a in
            if let p = settings.smoothMotion ? a.predictedPosition(at: now) : a.position {
                Annotation(settings.showLabels ? a.displayCallsign : "", coordinate: p.coordinate, anchor: .center) {
                    AircraftMarker(aircraft: a, selected: a.hex == store.selectedHex, mapHeading: 0)
                        .onTapGesture { select(a, recenter: false) }
                }
                .annotationTitles(settings.showLabels ? .automatic : .hidden)
            }
        }
    }

    private func map(now: Date) -> some View {
        Map(position: $position) { mapContent(now: now) }
            .mapStyle(mapStyle)
            .mapControls {
                MapCompass()
                MapScaleView()
                MapPitchToggle()
                MapUserLocationButton()
            }
            .onMapCameraChange(frequency: .onEnd) { ctx in
                lastCenter = ctx.region.center
                store.updateViewport(center: GeoPoint(ctx.region.center),
                                     latitudeDelta: ctx.region.span.latitudeDelta,
                                     longitudeDelta: ctx.region.span.longitudeDelta)
            }
    }

    private var mapStyle: MapStyle {
        switch settings.mapStyle {
        case .standard: return .standard(elevation: .realistic, pointsOfInterest: .excludingAll)
        case .hybrid: return .hybrid(elevation: .realistic, pointsOfInterest: .excludingAll)
        case .imagery: return .imagery(elevation: .realistic)
        }
    }

    // MARK: Chrome

    private var topBar: some View {
        GlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                Button { showSearch = true } label: {
                    HStack {
                        Image(systemName: "magnifyingglass")
                        Text("Search flight, reg, hex").foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 16).frame(height: 46)
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassCapsule(interactive: true)

                statusPill
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
        }
    }

    private var statusPill: some View {
        let (text, color): (String, Color) = {
            switch store.state {
            case .idle: return ("—", .secondary)
            case .loading: return ("Loading", .secondary)
            case .live: return ("\(store.visible.count)", .green)
            case .stale: return ("Stale", .orange)
            case .failed: return ("Retry", .red)
            }
        }()
        return Button { store.refreshNow() } label: {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(text).font(.subheadline.weight(.semibold)).monospacedDigit()
            }
            .padding(.horizontal, 14).frame(height: 46)
        }
        .buttonStyle(.plain)
        .glassCapsule(interactive: true)
        .accessibilityLabel("Data status \(text). Tap to refresh.")
    }

    @ViewBuilder
    private var loadError: some View {
        if case .failed(let msg) = store.state {
            Button { store.refreshNow() } label: {
                Label(msg, systemImage: "arrow.clockwise")
                    .font(.footnote.weight(.semibold))
                    .lineLimit(2)
                    .padding(.horizontal, 14).padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .glassCapsule(tint: .red)
            .padding(.horizontal, 24)
            .padding(.top, 62)
        }
    }

    private var controls: some View {
        GlassGroup(spacing: 10) {
            VStack(spacing: 10) {
                GlassIconButton(systemName: "line.3.horizontal.decrease", isOn: settings.filter.isActive) { showFilters = true }
                GlassIconButton(systemName: "cloud.rain", isOn: false) { showRadar = true }
                GlassIconButton(systemName: is3D ? "view.2d" : "view.3d", isOn: is3D) { toggle3D() }
            }
        }
    }

    private func followChip(_ a: Aircraft) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "scope")
            Text("Following \(a.displayCallsign)").font(.footnote.weight(.semibold))
            Button { followHex = nil } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .glassCapsule(tint: .cyan)
    }

    // MARK: Actions

    private func select(_ a: Aircraft, recenter: Bool) {
        store.selectedHex = a.hex
        detailHex = a.hex
        if recenter, let p = a.position {
            withAnimation(.smooth(duration: 1.2)) {
                position = .camera(MapCamera(centerCoordinate: p.coordinate, distance: 60_000, heading: 0, pitch: is3D ? 60 : 0))
            }
        }
    }

    private func follow(_ hex: String) {
        followHex = hex
        is3D = true
    }

    private func toggle3D() {
        is3D.toggle()
        // The live camera may be framed on the whole continent. Pitching that view
        // leaves the terrain looking flat and the user nowhere near the 3D camera.
        let center = location.location?.coordinate
            ?? lastCenter
            ?? CLLocationCoordinate2D(latitude: -31.95, longitude: 115.86)
        withAnimation(.smooth(duration: 1)) {
            position = .camera(MapCamera(centerCoordinate: center,
                                         distance: is3D ? 40_000 : 140_000,
                                         heading: 0,
                                         pitch: is3D ? 58 : 0))
        }
    }

    /// Chase camera behind the followed aircraft, pitched for a 3D view over realistic terrain.
    private func followLoop() async {
        while let hex = followHex, !Task.isCancelled {
            if let a = store.aircraft[hex], let p = a.predictedPosition(at: Date()) {
                let alt = Double(a.altitudeFt ?? 0) * 0.3048
                let distance = max(3_000, min(40_000, alt * 1.6 + 4_000))
                withAnimation(.linear(duration: 1)) {
                    position = .camera(MapCamera(centerCoordinate: p.coordinate, distance: distance,
                                                 heading: a.directionDeg ?? 0, pitch: 70))
                }
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }
}

struct IdentifiedHex: Identifiable { let id: String }

/// Heading-rotated aircraft icon coloured by altitude.
struct AircraftMarker: View {
    let aircraft: Aircraft
    var selected: Bool
    var mapHeading: Double

    var body: some View {
        let color = Color.altitude(aircraft)
        ZStack {
            if selected {
                Circle().fill(color.opacity(0.25)).frame(width: 44, height: 44)
                Circle().strokeBorder(color, lineWidth: 2).frame(width: 44, height: 44)
            }
            if aircraft.isEmergency {
                Circle().stroke(Color.red.opacity(0.7), lineWidth: 2).frame(width: 36, height: 36)
            }
            Image(systemName: symbol)
                .font(.system(size: selected ? 24 : 18, weight: .bold))
                .foregroundStyle(color)
                .shadow(color: .black.opacity(0.55), radius: 1.5, y: 1)
                // SF "airplane" points east (90°), so rotate by track - 90.
                .rotationEffect(.degrees((aircraft.directionDeg ?? 90) - 90 - mapHeading))
        }
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel("\(aircraft.displayCallsign), \(aircraft.altitudeFt.map { "\($0) feet" } ?? "altitude unknown")")
    }

    private var symbol: String {
        aircraft.category == "A7" ? "fanblades.fill" : "airplane"
    }
}
