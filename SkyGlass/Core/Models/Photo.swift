import Foundation

/// planespotters.net public photo API (verified live Dec 2026).
/// Terms: show the photographer's name next to the photo, link the photo to "link" unchanged,
/// send a descriptive User-Agent with a contact URL, do not store image binaries on disk.
public struct PlanespottersResponse: Decodable, Sendable {
    public let photos: [PlanespottersPhoto]
}

public struct PlanespottersPhoto: Decodable, Hashable, Sendable, Identifiable {
    public struct Image: Decodable, Hashable, Sendable {
        public struct Size: Decodable, Hashable, Sendable { public let width: Int; public let height: Int }
        public let src: URL
        public let size: Size?
    }
    public let id: String
    public let thumbnail: Image
    public let thumbnail_large: Image?
    public let link: URL
    public let photographer: String

    public var bestImage: Image { thumbnail_large ?? thumbnail }
}
