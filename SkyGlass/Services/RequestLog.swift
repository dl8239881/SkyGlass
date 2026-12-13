import Foundation
import Observation

/// Last network error for each source, shown in Settings. Success clears that source.
@MainActor
@Observable
final class RequestLog {
    static let shared = RequestLog()

    struct Line: Identifiable, Equatable {
        let id = UUID()
        let date: Date
        let source: String
        let message: String
    }

    private(set) var lines: [Line] = []

    /// `message == nil` clears the source after a successful request.
    nonisolated static func record(source: String, message: String?) {
        let source = source
        let message = message
        Task { @MainActor in
            if let message {
                shared.lines.removeAll { $0.source == source }
                shared.lines.insert(Line(date: Date(), source: source, message: message), at: 0)
                if shared.lines.count > 40 { shared.lines.removeLast(shared.lines.count - 40) }
            } else {
                shared.lines.removeAll { $0.source == source }
            }
        }
    }
}
