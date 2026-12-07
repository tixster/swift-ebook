public import EBOOKCore

extension EPUB {
    public enum DublinCoreField: String, Sendable {
        case title, creator, subject, description, publisher, contributor, date, type
        case format, identifier, source, language, relation, coverage, rights
    }

    /// An ordered OPF metadata entry, including custom and legacy vocabulary terms.
    public struct MetadataEntry: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case dublinCore(DublinCoreField)
            case property(String)
            case legacy(String)
            case link
            case element
        }

        public enum Content: Equatable, Sendable {
            case text(String)
            case element(MetadataEntry)
        }

        public struct Link: Equatable, Sendable {
            public let href: String
            public let relationships: [String]
            public let mediaType: String?
            public var publicationMediaType: PublicationMediaType? {
                mediaType.map(PublicationMediaType.init(rawValue:))
            }
            public let properties: [String]
            public let refines: String?
        }

        public let name: String
        public let namespace: String?
        public let attributes: [String: String]
        public let content: [Content]

        public init(name: String, namespace: String? = nil, attributes: [String: String] = [:], content: [Content] = [])
        {
            self.name = name
            self.namespace = namespace
            self.attributes = attributes
            self.content = content
        }

        public static func dublinCore(
            _ field: DublinCoreField,
            _ value: String,
            attributes: [String: String] = [:]
        ) -> Self {
            .init(
                name: "dc:" + field.rawValue,
                namespace: EPUBMetadataMarkup.dc,
                attributes: attributes,
                content: [.text(value)]
            )
        }

        /// An additional bibliographic identifier for the package.
        public static func identifier(_ identifier: PublicationIdentifier, attributes: [String: String] = [:]) -> Self {
            .dublinCore(.identifier, identifier.rawValue, attributes: attributes)
        }

        public static func language(_ language: LanguageTag, attributes: [String: String] = [:]) -> Self {
            .dublinCore(.language, language.rawValue, attributes: attributes)
        }

        public static func link(
            href: String,
            relationships: [String],
            mediaType: PublicationMediaType,
            attributes: [String: String] = [:]
        ) -> Self {
            link(
                href: href,
                relationships: relationships,
                attributes: attributes.merging(["media-type": mediaType.rawValue]) { _, type in type }
            )
        }

        public static func property(_ name: String, _ value: String, attributes: [String: String] = [:]) -> Self {
            .init(
                name: "meta",
                namespace: EPUBMetadataMarkup.opf,
                attributes: attributes.merging(["property": name]) { _, name in name },
                content: [.text(value)]
            )
        }

        public static func legacy(_ name: String, _ value: String) -> Self {
            .init(name: "meta", namespace: EPUBMetadataMarkup.opf, attributes: ["name": name, "content": value])
        }

        public static func link(href: String, relationships: [String], attributes: [String: String] = [:]) -> Self {
            .init(
                name: "link",
                namespace: EPUBMetadataMarkup.opf,
                attributes: attributes.merging([
                    "href": href, "rel": relationships.joined(separator: " "),
                ]) { _, value in value }
            )
        }

        public var kind: Kind {
            let localName = name.split(separator: ":").last.map(String.init) ?? name
            if namespace == EPUBMetadataMarkup.dc, let field = DublinCoreField(rawValue: localName) {
                return .dublinCore(field)
            }
            if namespace == EPUBMetadataMarkup.opf {
                if localName == "link" { return .link }
                if localName == "meta" {
                    if let property = attributes["property"] { return .property(property) }
                    if let name = attributes["name"] { return .legacy(name) }
                }
            }
            return .element
        }

        public var text: String {
            content.map { child in
                switch child {
                case let .text(value): value
                case let .element(element): element.text
                }
            }.joined()
        }

        public var value: String {
            if case .legacy = kind { return attributes["content"] ?? "" }
            return text
        }

        public var link: Link? {
            guard kind == .link, let href = attributes["href"] else { return nil }
            return Link(
                href: href,
                relationships: tokens(attributes["rel"]),
                mediaType: attributes["media-type"],
                properties: tokens(attributes["properties"]),
                refines: refines
            )
        }

        private func tokens(_ value: String?) -> [String] {
            value?.split(whereSeparator: \.isWhitespace).map(String.init) ?? []
        }

        public var id: String? { attributes["id"] }
        public var language: String? { attributes["xml:lang"] }
        public var refines: String? { attributes["refines"] }
        public var scheme: String? { attributes["scheme"] }
    }

    public struct PackageMetadata: Equatable, Sendable {
        public let prefixes: String?
        public let attributes: [String: String]
        public let entries: [MetadataEntry]

        public func values(for field: DublinCoreField) -> [MetadataEntry] {
            entries.flatMap { entry -> [MetadataEntry] in
                if entry.kind == .dublinCore(field) { return [entry] }
                if entry.namespace == EPUBMetadataMarkup.opf, entry.name.split(separator: ":").last == "dc-metadata" {
                    return entry.content.compactMap { child in
                        guard case let .element(value) = child, value.kind == .dublinCore(field) else { return nil }
                        return value
                    }
                }
                return []
            }
        }
    }

    public struct Contributor: Equatable, Sendable {
        public enum Kind: String, Sendable {
            case creator, contributor
        }

        public struct Role: Equatable, Sendable {
            public static let author = Self("aut")
            public static let illustrator = Self("ill")
            public static let translator = Self("trl")
            public static let editor = Self("edt")
            public static let narrator = Self("nrt")

            public let code: String
            public let scheme: String?

            public init(_ code: String, scheme: String? = "marc:relators") {
                self.code = code
                self.scheme = scheme
            }
        }

        public let name: String
        public let kind: Kind
        public let roles: [Role]
        public let fileAs: String?
        public let language: String?
        public let id: String?

        public init(
            name: String,
            kind: Kind = .contributor,
            roles: [Role] = [],
            fileAs: String? = nil,
            language: String? = nil,
            id: String? = nil
        ) {
            self.name = name
            self.kind = kind
            self.roles = roles
            self.fileAs = fileAs
            self.language = language
            self.id = id
        }
    }

    public struct Collection: Equatable, Sendable {
        public struct Kind: RawRepresentable, Equatable, Sendable {
            public static let series = Self(rawValue: "series")
            public static let set = Self(rawValue: "set")
            public let rawValue: String

            public init(rawValue: String) { self.rawValue = rawValue }
        }

        public let name: String
        public let kind: Kind?
        /// The OPF group position. EPUB 3 supports values such as "2.1" for volume 2, issue 1.
        public let position: String?
        public let identifier: String?
        public let id: String?
        public let parentID: String?

        public init(
            name: String,
            kind: Kind? = .series,
            position: String? = nil,
            identifier: String? = nil,
            id: String? = nil,
            parentID: String? = nil
        ) {
            self.name = name
            self.kind = kind
            self.position = position
            self.identifier = identifier
            self.id = id
            self.parentID = parentID
        }
    }
}
