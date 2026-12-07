public import EBOOKCore

extension FB2 {
    public struct Resource: Equatable, Sendable {
        public let id: String
        public let mediaType: String
        public var publicationMediaType: PublicationMediaType { .init(rawValue: mediaType) }
    }

    /// Packaging for the FictionBook XML document.
    public enum Container: Sendable {
        /// A plain FictionBook XML file.
        case xml
        /// A ZIP archive containing a FictionBook XML file.
        case zip
    }
}
