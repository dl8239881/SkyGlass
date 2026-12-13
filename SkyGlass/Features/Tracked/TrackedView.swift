import SwiftUI

struct TrackedView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(AircraftStore.self) private var store
    @State private var detailHex: String?
    @State private var loadingHex: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if library.tracked.isEmpty {
                        Text("Tap the bell on a flight to get notified when it lands or squawks an emergency.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(library.tracked) { row($0, symbol: "bell.fill") }
                        .onDelete { idx in idx.map { library.tracked[$0].hex }.forEach { library.remove(tracked: $0) } }
                } header: { Text("Tracked flights") }

                Section {
                    if library.favorites.isEmpty {
                        Text("Star aircraft to keep them here.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(library.favorites) { row($0, symbol: "star.fill") }
                        .onDelete { idx in idx.map { library.favorites[$0].hex }.forEach { library.remove(favorite: $0) } }
                } header: { Text("Favorites") }
            }
            .navigationTitle("Tracked")
            .sheet(item: Binding(get: { detailHex.map(IdentifiedHex.init) }, set: { detailHex = $0?.id })) { item in
                FlightDetailSheet(hex: item.id, onFollow: { _ in }).presentationDetents([.medium, .large])
            }
        }
    }

    private func row(_ f: SavedFlight, symbol: String) -> some View {
        Button {
            loadingHex = f.hex
            Task {
                if await store.focus(hex: f.hex) != nil { detailHex = f.hex }
                loadingHex = nil
            }
        } label: {
            HStack {
                Image(systemName: symbol).foregroundStyle(.yellow)
                VStack(alignment: .leading) {
                    Text(f.callsign ?? f.registration ?? f.hex.uppercased()).font(.headline)
                    Text([f.registration, f.typeCode, f.hex.uppercased()].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if loadingHex == f.hex { ProgressView() }
                else if store.aircraft[f.hex] != nil { Text("LIVE").font(.caption2.bold()).foregroundStyle(.green) }
            }
        }
    }
}
