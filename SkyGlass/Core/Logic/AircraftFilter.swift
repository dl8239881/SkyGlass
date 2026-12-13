import Foundation

public struct AircraftFilter: Hashable, Codable, Sendable {
    public var minAltitudeFt: Int = 0
    public var maxAltitudeFt: Int = 60_000
    public var typeQuery: String = ""
    public var militaryOnly = false
    public var emergencyOnly = false
    public var hideGround = false
    public var helicoptersOnly = false

    public init() {}

    public var isActive: Bool {
        minAltitudeFt > 0 || maxAltitudeFt < 60_000 || !typeQuery.isEmpty || militaryOnly || emergencyOnly || hideGround || helicoptersOnly
    }

    public func matches(_ a: Aircraft) -> Bool {
        if hideGround && a.onGround { return false }
        if militaryOnly && !a.isMilitary { return false }
        if emergencyOnly && !a.isEmergency { return false }
        if helicoptersOnly && a.category != "A7" { return false }
        if !a.onGround, let alt = a.altitudeFt {
            if alt < minAltitudeFt || alt > maxAltitudeFt { return false }
        } else if a.onGround && minAltitudeFt > 0 {
            return false
        }
        let q = typeQuery.trimmingCharacters(in: .whitespaces).uppercased()
        if !q.isEmpty {
            let codes = q.split(whereSeparator: { $0 == "," || $0 == " " }).map(String.init)
            let type = (a.typeCode ?? "").uppercased()
            let desc = (a.typeDescription ?? "").uppercased()
            if !codes.contains(where: { type.hasPrefix($0) || desc.contains($0) }) { return false }
        }
        return true
    }
}

public enum AircraftSearch {
    public enum Kind: Sendable, Equatable { case hex(String), registration(String), callsign(String) }

    /// Guess what a query is, so remote lookup can use the right endpoint.
    public static func classify(_ raw: String) -> Kind? {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard q.count >= 2 else { return nil }
        let hexSet = CharacterSet(charactersIn: "0123456789ABCDEF")
        if q.count == 6, q.unicodeScalars.allSatisfy({ hexSet.contains($0) }), q.contains(where: { $0.isNumber }) {
            return .hex(q.lowercased())
        }
        if q.contains("-") { return .registration(q) }
        // US N-numbers: N + digit
        if q.hasPrefix("N"), q.count <= 6, q.dropFirst().first?.isNumber == true { return .registration(q) }
        return .callsign(q.replacingOccurrences(of: " ", with: ""))
    }

    /// Local match on loaded aircraft.
    public static func matches(_ a: Aircraft, query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces).uppercased()
        guard !q.isEmpty else { return true }
        return a.hex.uppercased().hasPrefix(q)
            || (a.callsign?.uppercased().contains(q) ?? false)
            || (a.registration?.uppercased().replacingOccurrences(of: "-", with: "")
                    .contains(q.replacingOccurrences(of: "-", with: "")) ?? false)
            || (a.typeCode?.uppercased() == q)
    }
}
