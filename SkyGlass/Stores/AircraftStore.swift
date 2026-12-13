import Foundation
import Observation

/// Central live-traffic model: viewport-based polling with backoff, source fallback,
/// track trails, tracked-flight polling and event notifications.
@MainActor
@Observable
final class AircraftStore {
    enum LoadState: Equatable { case idle, loading, live, stale(String), failed(String) }

    private(set) var aircraft: [String: Aircraft] = [:]
    private(set) var state: LoadState = .idle
    private(set) var lastUpdated: Date?
    private(set) var activeSource: DataSourceKind
    private(set) var history = TrackHistory()
    var selectedHex: String?

    private let settings: SettingsStore
    private let library: LibraryStore
    private var policy: PollingPolicy
    private var viewport: ViewportQuery?
    private var lastFetchedViewport: ViewportQuery?
    private var pollTask: Task<Void, Never>?
    private var trackedTask: Task<Void, Never>?
    private var isActive = true
    private var wakeRequested = false

    init(settings: SettingsStore, library: LibraryStore) {
        self.settings = settings
        self.library = library
        self.policy = PollingPolicy(baseInterval: settings.refreshInterval)
        self.activeSource = settings.dataSource
    }

    // MARK: Derived

    var selected: Aircraft? { selectedHex.flatMap { aircraft[$0] } }

    var visible: [Aircraft] {
        let f = settings.filter
        let list = aircraft.values.filter { f.matches($0) }
        guard list.count > settings.maxAircraftOnMap, let c = viewport?.center else { return Array(list) }
        // Keep the nearest N to the viewport centre (plus selected/emergencies) for map performance.
        let keep = list.sorted { a, b in
            if a.isEmergency != b.isEmergency { return a.isEmergency }
            return Geo.distanceM(a.position ?? c, c) < Geo.distanceM(b.position ?? c, c)
        }
        var out = Array(keep.prefix(settings.maxAircraftOnMap))
        if let s = selected, !out.contains(where: { $0.hex == s.hex }) { out.append(s) }
        return out
    }

    func trail(for hex: String) -> [TrackPoint] { history.trail(for: hex) }

    // MARK: Lifecycle

    func setActive(_ active: Bool) {
        isActive = active
        if active { start(); wake() } else { pollTask?.cancel(); pollTask = nil }
    }

    func start() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in await self?.pollLoop() }
        if trackedTask == nil { trackedTask = Task { [weak self] in await self?.trackedLoop() } }
    }

    func updateViewport(center: GeoPoint, latitudeDelta: Double, longitudeDelta: Double) {
        let r = Geo.viewportRadiusNM(center: center, latitudeDelta: latitudeDelta, longitudeDelta: longitudeDelta,
                                     maxNM: settings.dataSource.maxRadiusNM)
        let q = ViewportQuery(center: center, radiusNM: r)
        viewport = q
        if q.needsRefetch(comparedTo: lastFetchedViewport) { wake() }
        start()
    }

    func refreshNow() { wake() }

    private func wake() { wakeRequested = true }

    /// Interruptible sleep: returns early when the viewport changes or the user pulls to refresh.
    private func sleep(_ seconds: TimeInterval) async {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end && !wakeRequested && !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(250))
        }
        wakeRequested = false
    }

    // MARK: Polling

    private func pollLoop() async {
        while !Task.isCancelled {
            if isActive, let q = viewport {
                await fetch(q)
            }
            policy.baseInterval = settings.refreshInterval
            let delay = policy.nextDelay(source: activeSource)
            await sleep(viewport == nil ? 1 : delay)
        }
    }

    private func fetch(_ q: ViewportQuery) async {
        if aircraft.isEmpty { state = .loading }
        let chain = settings.autoFallback
            ? ProviderFactory.fallbackChain(primary: settings.dataSource, hasAirplanesLiveKey: !settings.airplanesLiveKey.isEmpty)
            : [settings.dataSource]
        var lastError: Error?
        for kind in chain {
            let provider = ProviderFactory.make(kind, airplanesLiveKey: settings.airplanesLiveKey)
            do {
                let list = try await provider.aircraft(around: q.center, radiusNM: q.requestRadius)
                apply(list, query: q)
                activeSource = kind
                policy.recordSuccess()
                lastFetchedViewport = q
                state = .live
                lastUpdated = Date()
                Log.aircraft.debug("\(list.count) aircraft from \(kind.displayName, privacy: .public)")
                return
            } catch is CancellationError {
                return
            } catch {
                lastError = error
                Log.aircraft.error("\(kind.displayName, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                if case APIError.offline = error { break }
            }
        }
        policy.recordFailure(retryAfter: (lastError as? APIError)?.retryAfter)
        let message = (lastError as? LocalizedError)?.errorDescription ?? "Couldn't load aircraft."
        state = aircraft.isEmpty ? .failed(message) : .stale(message)
    }

    private func apply(_ list: [Aircraft], query: ViewportQuery) {
        var next: [String: Aircraft] = [:]
        next.reserveCapacity(list.count)
        let tracked = library.trackedHexes
        for a in list {
            if tracked.contains(a.hex) || settings.notifyEmergenciesNearby {
                for e in FlightEventDetector.events(previous: aircraft[a.hex], current: a) {
                    if tracked.contains(a.hex) || { if case .emergency = e { return true }; return false }() {
                        NotificationManager.shared.notify(event: e, aircraft: a)
                    }
                }
            }
            next[a.hex] = a
        }
        // Keep the selected aircraft briefly if it drops out of the viewport response.
        if let s = selectedHex, next[s] == nil, let old = aircraft[s], Date().timeIntervalSince(old.positionTimestamp) < 60 {
            next[s] = old
        }
        aircraft = next
        history.record(list)
        history.prune(olderThan: Date().addingTimeInterval(-1800))
    }

    /// Tracked flights may be outside the viewport: look them up by hex every 30 s.
    private func trackedLoop() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(30))
            guard isActive else { continue }
            let missing = library.tracked.map(\.hex).filter { aircraft[$0] == nil }
            guard !missing.isEmpty else { continue }
            let provider = ADSBv2Provider(kind: .adsbLol)
            for hex in missing.prefix(10) {
                guard let a = try? await provider.lookup(.hex(hex)).first else { continue }
                for e in FlightEventDetector.events(previous: trackedCache[hex], current: a) {
                    NotificationManager.shared.notify(event: e, aircraft: a)
                }
                trackedCache[hex] = a
            }
        }
    }
    private var trackedCache: [String: Aircraft] = [:]

    // MARK: Search

    func search(_ text: String) async -> [Aircraft] {
        let local = aircraft.values.filter { AircraftSearch.matches($0, query: text) }
        if !local.isEmpty { return local.sorted { $0.displayCallsign < $1.displayCallsign } }
        guard let kind = AircraftSearch.classify(text) else { return [] }
        let provider = ProviderFactory.make(settings.dataSource == .openSky ? .adsbLol : settings.dataSource,
                                            airplanesLiveKey: settings.airplanesLiveKey)
        do {
            let found = try await provider.lookup(kind)
            for a in found { aircraft[a.hex] = a }
            return found
        } catch {
            Log.aircraft.notice("remote search failed: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    /// Fetch a single aircraft globally (e.g. from Tracked tab) and select it.
    func focus(hex: String) async -> Aircraft? {
        if let a = aircraft[hex] { selectedHex = hex; return a }
        guard let a = try? await ADSBv2Provider(kind: .adsbLol).lookup(.hex(hex)).first else { return nil }
        aircraft[a.hex] = a
        selectedHex = a.hex
        return a
    }
}
