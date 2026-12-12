/// A qualified XML attribute key. Namespace-aware readers also resolve aliases by URI.
public struct MarkupAttribute: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let id = Self(rawValue: "id")
    public static let name = Self(rawValue: "name")
    public static let `class` = Self(rawValue: "class")
    public static let type = Self(rawValue: "type")
    public static let title = Self(rawValue: "title")
    public static let value = Self(rawValue: "value")
    public static let role = Self(rawValue: "role")
    public static let style = Self(rawValue: "style")
    public static let lang = Self(rawValue: "lang")
    public static let dir = Self(rawValue: "dir")
    public static let hidden = Self(rawValue: "hidden")
    public static let width = Self(rawValue: "width")
    public static let height = Self(rawValue: "height")

    public static let href = Self(rawValue: "href")
    public static let src = Self(rawValue: "src")
    public static let srcset = Self(rawValue: "srcset")
    public static let poster = Self(rawValue: "poster")
    public static let alt = Self(rawValue: "alt")
    public static let rel = Self(rawValue: "rel")
    public static let data = Self(rawValue: "data")
    public static let longdesc = Self(rawValue: "longdesc")
    public static let cite = Self(rawValue: "cite")
    public static let target = Self(rawValue: "target")
    public static let media = Self(rawValue: "media")

    public static let xmlns = Self(rawValue: "xmlns")
    public static let xmlnsEpub = Self(rawValue: "xmlns:epub")
    public static let xmlnsXlink = Self(rawValue: "xmlns:xlink")
    public static let xmlLang = Self(rawValue: "xml:lang")
    public static let xmlID = Self(rawValue: "xml:id")
    public static let xmlBase = Self(rawValue: "xml:base")
    public static let xmlSpace = Self(rawValue: "xml:space")
    public static let xlinkHref = Self(rawValue: "xlink:href")
    public static let xlinkType = Self(rawValue: "xlink:type")
    public static let epubType = Self(rawValue: "epub:type")
    public static let epubPrefix = Self(rawValue: "epub:prefix")
    public static let epubTextref = Self(rawValue: "epub:textref")
    public static let ariaLabel = Self(rawValue: "aria-label")
    public static let ariaHidden = Self(rawValue: "aria-hidden")

    public static let align = Self(rawValue: "align")
    public static let valign = Self(rawValue: "valign")
    public static let colSpan = Self(rawValue: "colspan")
    public static let rowSpan = Self(rawValue: "rowspan")
    public static let start = Self(rawValue: "start")
    public static let reversed = Self(rawValue: "reversed")
    public static let datetime = Self(rawValue: "datetime")
    public static let viewBox = Self(rawValue: "viewBox")

    public static let property = Self(rawValue: "property")
    public static let refines = Self(rawValue: "refines")
    public static let mediaType = Self(rawValue: "media-type")
    public static let idRef = Self(rawValue: "idref")
    public static let linear = Self(rawValue: "linear")
    public static let content = Self(rawValue: "content")
    public static let uniqueIdentifier = Self(rawValue: "unique-identifier")
    public static let prefix = Self(rawValue: "prefix")
    public static let infoType = Self(rawValue: "info-type")
    public static let contentType = Self(rawValue: "content-type")
    public static let toc = Self(rawValue: "toc")
    public static let scheme = Self(rawValue: "scheme")
    public static let properties = Self(rawValue: "properties")
    public static let version = Self(rawValue: "version")
    public static let number = Self(rawValue: "number")

    public static let clipEnd = Self(rawValue: "clipEnd")
    public static let clipBegin = Self(rawValue: "clipBegin")
    public static let requiredNamespace = Self(rawValue: "required-namespace")
    public static let requiredModules = Self(rawValue: "required-modules")
    public static let playOrder = Self(rawValue: "playOrder")
    public static let pageProgressionDirection = Self(rawValue: "page-progression-direction")
    public static let opfRole = Self(rawValue: "opf:role")
    public static let opfFileAs = Self(rawValue: "opf:file-as")
    public static let mediaOverlay = Self(rawValue: "media-overlay")
    public static let fullPath = Self(rawValue: "full-path")
    public static let fileAs = Self(rawValue: "file-as")
    public static let fallbackStyle = Self(rawValue: "fallback-style")
    public static let fallback = Self(rawValue: "fallback")

    package static let identifiers: [Self] = [.id, .xmlID]
    package static let linkKeys = [href, src, poster, data, cite, longdesc].map(\.rawValue)
}

extension Dictionary where Key == String, Value == String {
    /// Typed access preserves the string-keyed dictionary and arbitrary extension attributes.
    public subscript(_ attribute: MarkupAttribute) -> String? {
        get { self[attribute.rawValue] }
        set { self[attribute.rawValue] = newValue }
    }
}

extension PublicationXML.Element {
    package func attribute(_ name: MarkupAttribute, in namespace: String) -> String? {
        attribute(name.rawValue, in: namespace)
    }

    package func qualifiedAttributeName(_ name: MarkupAttribute, in namespace: String) -> String? {
        qualifiedAttributeName(name.rawValue, in: namespace)
    }
}

extension RichTextXML {
    package static func requireAttribute(_ name: MarkupAttribute, in attributes: [String: String], tag: String) throws {
        try requireAttribute(name.rawValue, in: attributes, tag: tag)
    }
}
