import SwiftUI
import CoreLocation

/// Planes near the user, sorted by distance, with bearing and elevation angle ("look up!").
struct OverheadView: View {
    @Environment(AircraftStore.self) private var store
    @Environment(LocationManager.self) private var location
    @Environment(SettingsStore.self) private var settings
    @State private var detailHex: String?

    struct Row: Identifiable {
        let aircraft: Aircraft
        let distanceNM: Double
        let bearing: Double
        let elevation: Double
        var id: String { aircraft.hex }
    }

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 2)) { ctx in
                content(now: ctx.date)
            }
            .navigationTitle("Overhead")
            .background(FluidBackground(family: .clear, isDay: true).opacity(0.5).ignoresSafeArea())
        }
        .onAppear {
            location.request()
            if let p = location.point { store.noteUserLocation(p) }
            else { store.noteUserLocation(GeoPoint(latitude: -31.95, longitude: 115.86)) }
        }
        .onChange(of: location.location) { _, loc in
            if let loc { store.noteUserLocation(GeoPoint(loc.coordinate)) }
        }
        .sheet(item: Binding(get: { detailHex.map(IdentifiedHex.init) }, set: { detailHex = $0?.id })) { item in
            FlightDetailSheet(hex: item.id, onFollow: { _ in }).presentationDetents([.medium, .large])
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        if !location.isAuthorized {
            ContentUnavailableView {
                Label("Location needed", systemImage: "location.slash")
            } description: {
                Text("Allow location access to see aircraft above you.")
            } actions: {
                Button("Allow") { location.request() }.glassButton(prominent: true)
            }
        } else if let me = location.point {
            let rows = rows(me: me, now: now)
            if rows.isEmpty {
                switch store.state {
                case .failed(let msg):
                    ContentUnavailableView {
                        Label("Couldn't load aircraft", systemImage: "airplane.circle")
                    } description: {
                        Text(msg)
                    } actions: {
                        Button("Retry") { store.refreshNow() }.glassButton(prominent: true)
                    }
                case .idle, .loading:
                    ProgressView("Looking overhead…")
                case .live, .stale:
                    ContentUnavailableView("Quiet skies", systemImage: "cloud", description: Text("No aircraft within 60 nm right now."))
                }
            } else {
                List(rows) { r in
                    Button { detailHex = r.id; store.selectedHex = r.id } label: { row(r) }
                        .listRowBackground(Color.clear)
                }
                .scrollContentBackground(.hidden)
                .refreshable { store.refreshNow() }
            }
        } else {
            ProgressView("Finding you…")
        }
    }

    private func rows(me: GeoPoint, now: Date) -> [Row] {
        store.aircraft.values.compactMap { a -> Row? in
            guard let p = a.predictedPosition(at: now) else { return nil }
            let d = Geo.distanceNM(me, p)
            guard d < 60 else { return nil }
            let altM = Double(a.altitudeGeomFt ?? a.altitudeFt ?? 0) * 0.3048
            return Row(aircraft: a, distanceNM: d, bearing: Geo.bearing(from: me, to: p),
                       elevation: Geo.elevationAngle(observer: me, target: p, targetAltM: altM))
        }
        .sorted { $0.distanceNM < $1.distanceNM }
        .prefix(60).map { $0 }
    }

    private func row(_ r: Row) -> some View {
        let u = settings.units
        let deviceHeading = location.heading?.trueHeading ?? 0
        return HStack(spacing: 14) {
            ZStack {
                Circle().fill(.ultraThinMaterial).frame(width: 52, height: 52)
                Image(systemName: "location.north.fill")
                    .font(.title3)
                    .foregroundStyle(Color.altitude(r.aircraft))
                    .rotationEffect(.degrees(r.bearing - deviceHeading))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(r.aircraft.displayCallsign).font(.headline)
                Text([r.aircraft.typeCode, u.altitude(r.aircraft.altitudeFt, onGround: r.aircraft.onGround)].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(u.distance(r.distanceNM)).font(.headline).monospacedDigit()
                Text("\(Geo.compassPoint(r.bearing)) · \(Int(r.elevation.rounded()))° up")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .glassCard(cornerRadius: 20)
    }
}
