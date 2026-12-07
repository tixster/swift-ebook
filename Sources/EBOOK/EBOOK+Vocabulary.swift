public import EBOOKCore

extension EBOOK {
    public typealias MediaType = PublicationMediaType

    /// An EPUB manifest property. Other vocabularies can use their qualified names.
    public struct ManifestProperty: RawRepresentable, Hashable, Sendable, ExpressibleByStringLiteral {
        public let rawValue: String

        /// Creates a `ManifestProperty` value.
        ///
        /// - Parameters:
        ///   - rawValue: Serialized value to represent.
        public init(rawValue: String) { self.rawValue = rawValue }
        /// Creates a `ManifestProperty` value.
        ///
        /// - Parameters:
        ///   - value: Value to encode or store.
        public init(stringLiteral value: String) { self.init(rawValue: value) }

        public static let navigation: Self = "nav"
        public static let coverImage: Self = "cover-image"
        public static let mathML: Self = "mathml"
        public static let remoteResources: Self = "remote-resources"
        public static let scripted: Self = "scripted"
        public static let svg: Self = "svg"
    }

    /// The document’s role in the publication’s reading sequence.
    public enum ReadingOrder: Sendable {
        /// A document in the main reading order.
        case linear
        /// A spine document outside the main reading sequence.
        case nonLinear
        /// A document that is not included in the spine.
        case outsideReadingOrder

        init(isLinear: Bool?) {
            switch isLinear {
            case true?: self = .linear
            case false?: self = .nonLinear
            case nil: self = .outsideReadingOrder
            }
        }

        var isLinear: Bool? {
            switch self {
            case .linear: true
            case .nonLinear: false
            case .outsideReadingOrder: nil
            }
        }
    }
}

extension PublicationMediaType {
    var fileExtension: String? {
        switch self {
        case .png: "png"
        case .jpeg: "jpg"
        case .gif: "gif"
        case .svg: "svg"
        case .webp: "webp"
        case .avif: "avif"
        case .bmp: "bmp"
        case .tiff: "tiff"
        case .trueType: "ttf"
        case .openType: "otf"
        case .woff: "woff"
        case .woff2: "woff2"
        case .css: "css"
        case .mp3: "mp3"
        default: nil
        }
    }
}
