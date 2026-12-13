import SwiftUI

struct SearchView: View {
    var onSelect: (Aircraft) -> Void
    @Environment(AircraftStore.self) private var store
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [Aircraft] = []
    @State private var searching = false

    var body: some View {
        NavigationStack {
            List {
                if results.isEmpty && !query.isEmpty && !searching {
                    ContentUnavailableView.search(text: query)
                }
                ForEach(results) { a in
                    Button { onSelect(a) } label: {
                        HStack {
                            Image(systemName: "airplane").foregroundStyle(Color.altitude(a))
                                .rotationEffect(.degrees((a.directionDeg ?? 90) - 90))
                            VStack(alignment: .leading) {
                                Text(a.displayCallsign).font(.headline)
                                Text([a.registration, a.typeCode, a.hex.uppercased()].compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(settings.units.altitude(a.altitudeFt, onGround: a.onGround)).font(.caption).monospacedDigit()
                        }
                    }
                }
            }
            .overlay { if searching { ProgressView() } }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Callsign, registration or hex")
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            .task(id: query) {
                guard query.count >= 2 else { results = []; return }
                try? await Task.sleep(for: .milliseconds(350)) // debounce
                guard !Task.isCancelled else { return }
                searching = true
                results = await store.search(query)
                searching = false
            }
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
    }
}

struct FilterSheet: View {
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var s = settings
        NavigationStack {
            Form {
                Section("Altitude") {
                    Stepper("Min \(s.filter.minAltitudeFt) ft", value: $s.filter.minAltitudeFt, in: 0...50_000, step: 1000)
                    Stepper("Max \(s.filter.maxAltitudeFt) ft", value: $s.filter.maxAltitudeFt, in: 1000...60_000, step: 1000)
                    Toggle("Hide aircraft on ground", isOn: $s.filter.hideGround)
                }
                Section {
                    TextField("e.g. A320, B738, A35", text: $s.filter.typeQuery)
                        .textInputAutocapitalization(.characters)
                } header: { Text("Aircraft type") } footer: { Text("Comma-separated ICAO type codes or prefixes.") }
                Section("Special") {
                    Toggle("Military only", isOn: $s.filter.militaryOnly)
                    Toggle("Emergency squawks only (7500/7600/7700)", isOn: $s.filter.emergencyOnly)
                    Toggle("Helicopters only", isOn: $s.filter.helicoptersOnly)
                }
                Section { Button("Reset filters", role: .destructive) { s.filter = AircraftFilter() } }
            }
            .navigationTitle("Filters")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
