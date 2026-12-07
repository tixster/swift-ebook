public import EBOOKCore

extension FB2 {
    public struct Resource: Equatable, Sendable {
        public let id: String
        public let mediaType: String
        public var publicationMediaType: PublicationMediaType { .init(rawValue: mediaType) }
    }

    public enum Container: Sendable {
        case xml
        case zip
    }
}
