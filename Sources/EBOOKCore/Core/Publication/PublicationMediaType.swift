/// A MIME type. Custom and legacy values are kept as they appear in the publication.
public struct PublicationMediaType: RawRepresentable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String

    /// Creates a `PublicationMediaType` value.
    ///
    /// - Parameters:
    ///   - rawValue: Serialized value to represent.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// Creates a `PublicationMediaType` value.
    ///
    /// - Parameters:
    ///   - value: Value to encode or store.
    public init(stringLiteral value: String) { self.init(rawValue: value) }

    public static let xhtml = Self(rawValue: MediaType.xhtml)
    public static let css = Self(rawValue: MediaType.css)
    public static let xml = Self(rawValue: MediaType.xml)
    public static let ncx = Self(rawValue: MediaType.ncx)
    public static let dtbook = Self(rawValue: MediaType.dtbook)
    public static let smil = Self(rawValue: MediaType.smil)
    public static let png = Self(rawValue: MediaType.png)
    public static let jpeg: Self = "image/jpeg"
    public static let gif: Self = "image/gif"
    public static let svg = Self(rawValue: MediaType.svg)
    public static let webp: Self = "image/webp"
    public static let avif: Self = "image/avif"
    public static let bmp: Self = "image/bmp"
    public static let tiff: Self = "image/tiff"
    public static let trueType = Self(rawValue: MediaType.trueType)
    public static let openType: Self = "font/otf"
    public static let woff: Self = "font/woff"
    public static let woff2: Self = "font/woff2"
    public static let mp3 = Self(rawValue: MediaType.mp3)
    public static let mp4Audio = Self(rawValue: MediaType.mp4Audio)
    public static let oggAudio = Self(rawValue: MediaType.oggAudio)

    public var isImage: Bool { rawValue.lowercased().hasPrefix(MediaType.imagePrefix) }
}
