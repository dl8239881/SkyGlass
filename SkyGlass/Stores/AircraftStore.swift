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
    /// Aircraft from the on-screen map query. Kept separate so a continent-scale
    /// viewport cannot erase traffic around the user (and the other way around).
    private var mapAircraft: [String: Aircraft] = [:]
    private var nearbyAircraft: [String: Aircraft] = [:]
    private var userCenter: GeoPoint?
    private let nearbyRadiusNM = 90.0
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

    /// Always tracked separately from the map camera. A zoomed-out map of Australia
    /// is centred far from Perth, so the 250 nm viewport query never contained overhead traffic.
    func noteUserLocation(_ point: GeoPoint) {
        let moved = userCenter.map { Geo.distanceNM($0, point) } ?? .infinity
        userCenter = point
        if moved > 8 { wake() }
        start()
    }

    func refreshNow() {
        policy = PollingPolicy(baseInterval: settings.refreshInterval)
        lastFetchedViewport = nil
        wakeRequested = true
        if aircraft.isEmpty { state = .loading }
        pollTask?.cancel()
        pollTask = nil
        trackedTask?.cancel()
        trackedTask = nil
        start()
    }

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

    private enum Bucket { case nearby, map }

    private func pollLoop() async {
        while !Task.isCancelled {
            if isActive {
                if let u = userCenter {
                    let radius = min(nearbyRadiusNM, settings.dataSource.maxRadiusNM)
                    await fetch(ViewportQuery(center: u, radiusNM: radius), bucket: .nearby)
                }
                if Task.isCancelled { return }
                if let q = viewport, mapQueryIsDistinct(q) {
                    await fetch(q, bucket: .map)
                }
            }
            policy.baseInterval = settings.refreshInterval
            let delay = policy.nextDelay(source: activeSource)
            await sleep(userCenter == nil && viewport == nil ? 1 : delay)
        }
    }

    /// The on-screen camera often frames the whole continent. That query is not a
    /// substitute for a small disc around the phone.
    private func mapQueryIsDistinct(_ q: ViewportQuery) -> Bool {
        guard let user = userCenter else { return true }
        let close = Geo.distanceNM(q.center, user) < nearbyRadiusNM * 0.45
        let covered = q.radiusNM <= nearbyRadiusNM * 1.25
        return !(close && covered)
    }

    private func fetch(_ q: ViewportQuery, bucket: Bucket) async {
        if aircraft.isEmpty { state = .loading }
        let chain = settings.autoFallback
            ? ProviderFactory.fallbackChain(primary: settings.dataSource, hasAirplanesLiveKey: !settings.airplanesLiveKey.isEmpty)
            : [settings.dataSource]
        var firstFailure: String?
        var lastError: Error?
        for kind in chain {
            if Task.isCancelled { return }
            let provider = ProviderFactory.make(kind, airplanesLiveKey: settings.airplanesLiveKey)
            do {
                let list = try await provider.aircraft(around: q.center, radiusNM: q.requestRadius)
                store(list, bucket: bucket)
                activeSource = kind
                policy.recordSuccess()
                if bucket == .map { lastFetchedViewport = q }
                state = .live
                lastUpdated = Date()
                RequestLog.record(source: kind.displayName, message: nil)
                Log.aircraft.debug("\(list.count) aircraft from \(kind.displayName, privacy: .public)")
                return
            } catch is CancellationError {
                return
            } catch {
                lastError = error
                let why = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                if firstFailure == nil { firstFailure = "\(kind.displayName): \(why)" }
                RequestLog.record(source: kind.displayName, message: why)
                Log.aircraft.error("\(kind.displayName, privacy: .public) failed: \(why, privacy: .public)")
                if case APIError.offline = error { break }
            }
        }
        policy.recordFailure(retryAfter: (lastError as? APIError)?.retryAfter)
        let message = firstFailure ?? "Couldn't load aircraft."
        if aircraft.isEmpty {
            state = .failed(message)
        } else if bucket == .nearby {
            state = .stale(message)
        }
    }

    private func store(_ list: [Aircraft], bucket: Bucket) {
        var next: [String: Aircraft] = [:]
        next.reserveCapacity(list.count)
        let tracked = library.trackedHexes
        let previous = aircraft
        for a in list {
            if tracked.contains(a.hex) || settings.notifyEmergenciesNearby {
                for e in FlightEventDetector.events(previous: previous[a.hex], current: a) {
                    if tracked.contains(a.hex) || { if case .emergency = e { return true }; return false }() {
                        NotificationManager.shared.notify(event: e, aircraft: a)
                    }
                }
            }
            next[a.hex] = a
        }
        switch bucket {
        case .map: mapAircraft = next
        case .nearby: nearbyAircraft = next
        }
        var merged = mapAircraft
        for (hex, plane) in nearbyAircraft {
            if let existing = merged[hex], existing.positionTimestamp > plane.positionTimestamp { continue }
            merged[hex] = plane
        }
        if let s = selectedHex, merged[s] == nil, let old = previous[s], Date().timeIntervalSince(old.positionTimestamp) < 60 {
            merged[s] = old
        }
        aircraft = merged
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
