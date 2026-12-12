import Foundation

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

    public static let wav: Self = "audio/wav"
    public static let flac: Self = "audio/flac"
    public static let aac: Self = "audio/aac"
    public static let mp4Video: Self = "video/mp4"
    public static let webmVideo: Self = "video/webm"
    public static let oggVideo: Self = "video/ogg"
    public static let pdf: Self = "application/pdf"
    public static let html: Self = "text/html"
    public static let plainText: Self = "text/plain"
    public static let javascript: Self = "text/javascript"
    public static let heic: Self = "image/heic"
    public static let heif: Self = "image/heif"

    public var isImage: Bool { normalized.hasPrefix(MediaType.imagePrefix) }
    public var isAudio: Bool { normalized.hasPrefix("audio/") }
    public var isVideo: Bool { normalized.hasPrefix("video/") }
    public var isFont: Bool {
        let mime = normalized
        return mime.hasPrefix("font/") || MediaType.fonts.contains(mime)
    }
    public var isStylesheet: Bool { normalized == MediaType.css }
    public var isScript: Bool { ["text/javascript", "application/javascript"].contains(normalized) }
    /// Reading documents, excluding navigation metadata and generic XML files.
    public var isDocument: Bool {
        [MediaType.xhtml, MediaType.dtbook, "text/html", "text/plain", "application/pdf"].contains(normalized)
    }
}

extension PublicationMediaType {
    var normalized: String {
        rawValue.prefix(while: { $0 != ";" }).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Preferred file extension without a leading dot. Unknown MIME types return nil.
    public var fileExtension: String? {
        switch PublicationMediaType(rawValue: normalized) {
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
        case .mp4Audio: "m4a"
        case .oggAudio: "ogg"
        case .xhtml: "xhtml"
        case .xml: "xml"
        case .ncx: "ncx"
        case .smil: "smil"
        case .heic: "heic"
        case .heif: "heif"
        case .aac: "aac"
        case .oggVideo: "ogv"
        case .dtbook: "xml"
        case .html: "html"
        case .plainText: "txt"
        case .javascript, "application/javascript": "js"
        case .wav: "wav"
        case .flac: "flac"
        case .mp4Video: "mp4"
        case .webmVideo: "webm"
        case .pdf: "pdf"
        case "application/font-woff": "woff"
        case "application/font-woff2": "woff2"
        case "application/vnd.ms-opentype": "otf"
        default: nil
        }
    }
}
