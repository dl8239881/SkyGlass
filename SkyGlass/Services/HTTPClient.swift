import Foundation

enum APIError: LocalizedError, Equatable {
    case offline
    case http(Int)
    case rateLimited(retryAfter: TimeInterval?)
    case unauthorized
    case decoding(String)
    case transport(String)
    case timedOut

    var errorDescription: String? {
        switch self {
        case .offline: return "You're offline."
        case .http(let c): return "Server error (\(c))."
        case .rateLimited: return "Rate limited by the data source — slowing down."
        case .unauthorized: return "This source needs an API key."
        case .decoding: return "Unexpected data from the server."
        case .transport(let m): return m
        case .timedOut: return "Request timed out."
        }
    }

    var retryAfter: TimeInterval? { if case .rateLimited(let r) = self { return r }; return nil }
}

/// Thin async wrapper around URLSession with consistent errors, logging and a contact User-Agent
/// (planespotters.net requires one with a contact URL; others appreciate it).
struct HTTPClient: Sendable {
    static let userAgent = "SkyGlass/1.0 (iOS; +https://github.com/dl8239881/SkyGlass)"

    static let shared = HTTPClient(session: {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 15
        c.waitsForConnectivity = false
        c.httpAdditionalHeaders = ["User-Agent": HTTPClient.userAgent, "Accept": "application/json"]
        c.urlCache = URLCache(memoryCapacity: 8_000_000, diskCapacity: 30_000_000)
        return URLSession(configuration: c)
    }())

    /// Memory-only session for planespotters images (their terms forbid storing image binaries).
    static let ephemeral = HTTPClient(session: {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 15
        c.urlCache = nil
        c.httpAdditionalHeaders = ["User-Agent": HTTPClient.userAgent]
        return URLSession(configuration: c)
    }())

    let session: URLSession

    /// Hard ceiling so a stalled socket cannot leave the UI on a spinner.
    /// The work runs off the caller's actor: URLSession completions queued back onto the
    /// main actor (where the stores live) can otherwise sit forever while the map is busy.
    func data(_ request: URLRequest) async throws -> Data {
        var request = request
        request.timeoutInterval = 15
        let session = self.session
        return try await withThrowingTaskGroup(of: Data.self) { group in
            group.addTask {
                try await HTTPClient.load(session: session, request: request)
            }
            group.addTask {
                try await Task.sleep(for: .seconds(15))
                throw APIError.timedOut
            }
            do {
                guard let first = try await group.next() else { throw APIError.transport("Empty response") }
                group.cancelAll()
                return first
            } catch {
                group.cancelAll()
                throw error
            }
        }
    }

    private static func load(session: URLSession, request: URLRequest) async throws -> Data {
        let start = Date()
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw APIError.transport("No HTTP response") }
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            Log.network.debug("\(request.httpMethod ?? "GET", privacy: .public) \(request.url?.host() ?? "?", privacy: .public) -> \(http.statusCode) in \(ms) ms")
            switch http.statusCode {
            case 200..<300: return data
            case 401, 403: throw APIError.unauthorized
            case 429:
                let ra = PollingPolicy.parseRetryAfter(http.value(forHTTPHeaderField: "Retry-After"))
                    ?? PollingPolicy.parseRetryAfter(http.value(forHTTPHeaderField: "X-Rate-Limit-Retry-After-Seconds"))
                throw APIError.rateLimited(retryAfter: ra)
            default: throw APIError.http(http.statusCode)
            }
        } catch let e as APIError {
            throw e
        } catch let e as URLError {
            switch e.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: throw APIError.offline
            case .cancelled: throw CancellationError()
            case .timedOut: throw APIError.timedOut
            default: throw APIError.transport(e.localizedDescription)
            }
        }
    }

    func get<T: Decodable>(_ type: T.Type, from url: URL, headers: [String: String] = [:]) async throws -> T {
        var req = URLRequest(url: url)
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        let data = try await data(req)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            Log.network.error("Decode \(String(describing: T.self), privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            throw APIError.decoding(error.localizedDescription)
        }
    }
}
