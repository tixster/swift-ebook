public import EBOOKCore

extension EPUB {
    /// Dublin Core elements recognized by the EPUB metadata API.
    public enum DublinCoreField: String, Sendable {
        /// The name of the publication.
        case title
        /// The person or organization primarily responsible for the work.
        case creator
        /// A topic or classification describing the resource.
        case subject
        /// A description of the resource.
        case description
        /// The person or organization that published the resource.
        case publisher
        /// A person or organization that contributed to the work.
        case contributor
        /// A date associated with the resource.
        case date
        /// The nature or genre of the resource.
        case type
        /// The file format or physical medium of the resource.
        case format
        /// An identifier for the resource.
        case identifier
        /// A resource from which this resource was derived.
        case source
        /// The language of the resource.
        case language
        /// A related resource.
        case relation
        /// The geographic, temporal, or jurisdictional scope of the resource.
        case coverage
        /// Information about rights in the resource.
        case rights
    }

    /// An ordered OPF metadata entry, including custom and legacy vocabulary terms.
    public struct MetadataEntry: Equatable, Sendable {
        /// Identifies the type of `EPUB.MetadataEntry`.
        public enum Kind: Equatable, Sendable {
            /// An entry identified by a Dublin Core field.
            case dublinCore(DublinCoreField)
            /// A metadata property identified by a vocabulary term.
            case property(String)
            /// An EPUB 2 metadata entry expressed as a name and content value.
            case legacy(String)
            /// An OPF link metadata entry.
            case link
            /// A metadata element outside the recognized Dublin Core and OPF kinds.
            case element
        }

        /// Content that can be stored in `EPUB.MetadataEntry`.
        public enum Content: Equatable, Sendable {
            /// A run of text.
            case text(String)
            /// A structured element and its contents.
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

        /// Creates a `MetadataEntry` value.
        ///
        /// - Parameters:
        ///   - name: Name of the element, metadata term, or contributor.
        ///   - namespace: Namespace URI of the XML element.
        ///   - attributes: Attributes to write on the element, keyed by qualified name.
        ///   - content: Content to store, in document order when supplied as an array.
        public init(name: String, namespace: String? = nil, attributes: [String: String] = [:], content: [Content] = [])
        {
            self.name = name
            self.namespace = namespace
            self.attributes = attributes
            self.content = content
        }

        /// - Parameters:
        ///   - field: Dublin Core field to look up or write.
        ///   - value: Value to encode or store.
        ///   - attributes: Attributes to write on the element, keyed by qualified name.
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
        ///
        /// - Parameters:
        ///   - identifier: Publication identifier to store in the package or document metadata.
        ///   - attributes: Attributes to write on the element, keyed by qualified name.
        public static func identifier(_ identifier: PublicationIdentifier, attributes: [String: String] = [:]) -> Self {
            .dublinCore(.identifier, identifier.rawValue, attributes: attributes)
        }

        /// - Parameters:
        ///   - language: Language tag for the publication or content.
        ///   - attributes: Attributes to write on the element, keyed by qualified name.
        public static func language(_ language: LanguageTag, attributes: [String: String] = [:]) -> Self {
            .dublinCore(.language, language.rawValue, attributes: attributes)
        }

        /// - Parameters:
        ///   - href: Link target, resolved relative to the containing document when relative.
        ///   - relationships: Relationship tokens describing the linked resource.
        ///   - mediaType: MIME type of the content or resource.
        ///   - attributes: Attributes to write on the element, keyed by qualified name.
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

        /// - Parameters:
        ///   - name: Name of the element, metadata term, or contributor.
        ///   - value: Value to encode or store.
        ///   - attributes: Attributes to write on the element, keyed by qualified name.
        public static func property(_ name: String, _ value: String, attributes: [String: String] = [:]) -> Self {
            .init(
                name: "meta",
                namespace: EPUBMetadataMarkup.opf,
                attributes: attributes.merging(["property": name]) { _, name in name },
                content: [.text(value)]
            )
        }

        /// - Parameters:
        ///   - name: Name of the element, metadata term, or contributor.
        ///   - value: Value to encode or store.
        public static func legacy(_ name: String, _ value: String) -> Self {
            .init(name: "meta", namespace: EPUBMetadataMarkup.opf, attributes: ["name": name, "content": value])
        }

        /// - Parameters:
        ///   - href: Link target, resolved relative to the containing document when relative.
        ///   - relationships: Relationship tokens describing the linked resource.
        ///   - attributes: Attributes to write on the element, keyed by qualified name.
        public static func link(href: String, relationships: [String], attributes: [String: String] = [:]) -> Self {
            .init(
                name: "link",
                namespace: EPUBMetadataMarkup.opf,
                attributes: attributes.merging([
                    MarkupAttribute.href.rawValue: href, "rel": relationships.joined(separator: " "),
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
                    if let property = attributes[.property] { return .property(property) }
                    if let name = attributes[.name] { return .legacy(name) }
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
            if case .legacy = kind { return attributes[.content] ?? "" }
            return text
        }

        public var link: Link? {
            guard kind == .link, let href = attributes[.href] else { return nil }
            return Link(
                href: href,
                relationships: tokens(attributes[.rel]),
                mediaType: attributes[.mediaType],
                properties: tokens(attributes[.properties]),
                refines: refines
            )
        }

        private func tokens(_ value: String?) -> [String] {
            value?.split(whereSeparator: \.isWhitespace).map(String.init) ?? []
        }

        public var id: String? { attributes[.id] }
        public var language: String? { attributes[.xmlLang] }
        public var refines: String? { attributes[.refines] }
        public var scheme: String? { attributes[.scheme] }
    }

    public struct PackageMetadata: Equatable, Sendable {
        public let prefixes: String?
        public let attributes: [String: String]
        public let entries: [MetadataEntry]

        /// - Parameters:
        ///   - field: Dublin Core field to look up or write.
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
        /// Identifies the type of `EPUB.Contributor`.
        public enum Kind: String, Sendable {
            /// The person or organization primarily responsible for the work.
            case creator
            /// A person or organization that contributed to the work.
            case contributor
        }

        public struct Role: Equatable, Sendable {
            public static let author = Self("aut")
            public static let illustrator = Self("ill")
            public static let translator = Self("trl")
            public static let editor = Self("edt")
            public static let narrator = Self("nrt")

            public let code: String
            public let scheme: String?

            /// Creates a `Role` value.
            ///
            /// - Parameters:
            ///   - code: Vocabulary code to store.
            ///   - scheme: Vocabulary or encoding scheme for the supplied role code.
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

        /// Creates a `Contributor` value.
        ///
        /// - Parameters:
        ///   - name: Name of the element, metadata term, or contributor.
        ///   - kind: Variant controlling how the element or metadata is represented.
        ///   - roles: Vocabulary terms describing the contributor, landmark, or collection roles.
        ///   - fileAs: Name form to use for sorting.
        ///   - language: Language tag for the publication or content.
        ///   - id: Identifier used to address this item.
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

            /// Creates a `Kind` value.
            ///
            /// - Parameters:
            ///   - rawValue: Serialized value to represent.
            public init(rawValue: String) { self.rawValue = rawValue }
        }

        public let name: String
        public let kind: Kind?
        /// The OPF group position. EPUB 3 supports values such as "2.1" for volume 2, issue 1.
        public let position: String?
        public let identifier: String?
        public let id: String?
        public let parentID: String?

        /// Creates a `Collection` value.
        ///
        /// - Parameters:
        ///   - name: Name of the element, metadata term, or contributor.
        ///   - kind: Variant controlling how the element or metadata is represented.
        ///   - position: Position of the publication within the collection.
        ///   - identifier: Publication identifier to store in the package or document metadata.
        ///   - id: Identifier used to address this item.
        ///   - parentID: Identifier of the parent collection.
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
