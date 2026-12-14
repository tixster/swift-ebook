/// Bibliographic metadata shared by editable books, EPUB, and FictionBook.
public struct PublicationMetadata: Equatable, Sendable {
    /// Bibliographic fields use Dublin Core names and can have more than one value.
    public enum Field: String, CaseIterable, Sendable {
        /// The name of the publication.
        case title
        /// The language of the resource.
        case language
        /// An identifier for the resource.
        case identifier
        /// A topic or classification describing the resource.
        case subject
        /// A description of the resource.
        case description
        /// The person or organization that published the resource.
        case publisher
        /// A date associated with the resource.
        case date
        /// The nature or genre of the resource.
        case type
        /// The file format or physical medium of the resource.
        case format
        /// A resource from which this resource was derived.
        case source
        /// A related resource.
        case relation
        /// The geographic, temporal, or jurisdictional scope of the resource.
        case coverage
        /// Information about rights in the resource.
        case rights
    }

    public var fields: [Field: [String]]
    public var contributors: [Contributor]
    public var series: [Series]
    /// Ordered extension metadata, independent of any source package or XML description.
    public var additional: [MetadataEntry] = []
    /// Declared namespaces for qualified metadata terms.
    public var vocabularies: [String: String] = [:]

    /// Creates a `PublicationMetadata` value.
    ///
    /// - Parameters:
    ///   - title: Title of the publication or content item.
    ///   - authors: Publication or section authors in display order.
    ///   - language: Language tag for the publication or content.
    ///   - identifier: Primary publication identifier.
    public init(
        title: String? = nil,
        authors: [String] = [],
        language: LanguageTag,
        identifier: PublicationIdentifier? = nil
    ) {
        self.init(
            title: title,
            authors: authors,
            language: language.rawValue,
            identifier: identifier?.rawValue
        )
    }

    /// Creates a `PublicationMetadata` value.
    ///
    /// - Parameters:
    ///   - title: Title of the publication or content item.
    ///   - authors: Publication or section authors in display order.
    ///   - language: Language tag for the publication or content.
    ///   - identifier: Primary publication identifier.
    public init(
        title: String? = nil,
        authors: [String] = [],
        language: String? = nil,
        identifier: String? = nil
    ) {
        fields = [
            .title: title.map { [$0] },
            .language: language.map { [$0] },
            .identifier: identifier.map { [$0] },
        ].compactMapValues { $0 }
        contributors = authors.map { Contributor(name: $0) }
        series = []
    }

    /// Creates a `PublicationMetadata` value.
    ///
    /// - Parameters:
    ///   - title: Title of the publication or content item.
    ///   - authors: Publication or section authors in display order.
    ///   - identifier: Primary publication identifier.
    public init(title: String? = nil, authors: [String] = [], identifier: PublicationIdentifier) {
        self.init(title: title, authors: authors, identifier: identifier.rawValue)
    }

    /// - Parameters:
    ///   - field: Dublin Core field to look up or write.
    public subscript(field: Field) -> [String] {
        get { fields[field] ?? [] }
        set { fields[field] = newValue.isEmpty ? nil : newValue }
    }

    public var titles: [String] { self[.title] }
    public var languages: [String] { self[.language] }
    public var identifiers: [String] { self[.identifier] }

    public var title: String? {
        get { self[.title].first }
        set { setPrimary(.title, to: newValue) }
    }

    public var language: String? {
        get { self[.language].first }
        set { setPrimary(.language, to: newValue) }
    }

    public var identifier: String? {
        get { self[.identifier].first }
        set { setPrimary(.identifier, to: newValue) }
    }

    public var languageTags: [LanguageTag] { languages.map(LanguageTag.init(rawValue:)) }
    public var publicationIdentifiers: [PublicationIdentifier] {
        identifiers.map(PublicationIdentifier.init(rawValue:))
    }

    public var languageTag: LanguageTag? {
        get { language.map(LanguageTag.init(rawValue:)) }
        set { language = newValue?.rawValue }
    }

    public var publicationIdentifier: PublicationIdentifier? {
        get { identifier.map(PublicationIdentifier.init(rawValue:)) }
        set { identifier = newValue?.rawValue }
    }

    public var authors: [String] {
        get { contributors.filter { $0.roles.contains(.author) || ($0.isCreator && $0.roles.isEmpty) }.map(\.name) }
        set {
            var remaining = newValue[...]
            contributors = contributors.compactMap { contributor in
                guard contributor.roles.contains(.author) || (contributor.isCreator && contributor.roles.isEmpty)
                else { return contributor }
                guard let name = remaining.popFirst() else { return nil }
                var updated = contributor
                updated.name = name
                return updated
            }
            contributors += remaining.map { Contributor(name: $0) }
        }
    }

    private mutating func setPrimary(_ field: Field, to value: String?) {
        var values = self[field]
        if !values.isEmpty { values.removeFirst() }
        if let value { values.insert(value, at: 0) }
        self[field] = values
    }

    public struct Contributor: Codable, Equatable, Sendable {
        public struct Name: Codable, Equatable, Sendable {
            public var first: String?
            public var middle: String?
            public var last: String?
            public var nickname: String?

            /// Creates a `Name` value.
            ///
            /// - Parameters:
            ///   - first: Given name of the contributor.
            ///   - middle: Middle name of the contributor.
            ///   - last: Family name of the contributor.
            ///   - nickname: Nickname or pen name.
            public init(first: String? = nil, middle: String? = nil, last: String? = nil, nickname: String? = nil) {
                self.first = first
                self.middle = middle
                self.last = last
                self.nickname = nickname
            }

            package var displayName: String? {
                let parts = [first, middle, last].compactMap { $0 }.filter { !$0.isEmpty }
                return parts.isEmpty ? nickname : parts.joined(separator: " ")
            }
        }

        public var name: String
        /// Relator codes such as `aut`, `trl`, `ill`, `edt`, and `nrt`.
        public var roles: [Role]
        public var isCreator: Bool
        public var fileAs: String?
        public var language: String?
        public var nameComponents: Name?

        /// Creates a `Contributor` value.
        ///
        /// - Parameters:
        ///   - name: Name of the element, metadata term, or contributor.
        ///   - roles: Vocabulary terms describing the contributor, landmark, or collection roles.
        ///   - isCreator: Whether the contributor is recorded as a creator.
        ///   - fileAs: Name form to use for sorting.
        ///   - language: Language tag for the publication or content.
        ///   - nameComponents: Structured parts of the contributor’s name.
        public init(
            name: String,
            roles: [Role] = [.author],
            isCreator: Bool = true,
            fileAs: String? = nil,
            language: String? = nil,
            nameComponents: Name? = nil
        ) {
            self.name = name
            self.roles = roles
            self.isCreator = isCreator
            self.fileAs = fileAs
            self.language = language
            self.nameComponents = nameComponents
        }
    }

    public struct Series: Codable, Equatable, Sendable {
        public var name: String
        public var position: String?
        public var children: [Series]

        /// Creates a `Series` value.
        ///
        /// - Parameters:
        ///   - name: Name of the element, metadata term, or contributor.
        ///   - position: Position of the publication within the collection.
        ///   - children: Nested elements or entries in document order.
        public init(name: String, position: String? = nil, children: [Series] = []) {
            self.name = name
            self.position = position
            self.children = children
        }
    }

    public struct MetadataEntry: Codable, Equatable, Sendable {
        /// Identifies the type of `PublicationMetadata.MetadataEntry`.
        public enum Kind: String, Codable, Sendable {
            /// A format-specific metadata field without a standard property or link representation.
            case custom
            /// A metadata property identified by a vocabulary term.
            case property
            /// A metadata link to another resource.
            case link
        }

        public var kind: Kind
        public var name: String
        public var value: String
        public var attributes: [String: String]

        /// Creates a `MetadataEntry` value.
        ///
        /// - Parameters:
        ///   - name: Name of the element, metadata term, or contributor.
        ///   - value: Value to encode or store.
        ///   - kind: Variant controlling how the element or metadata is represented.
        ///   - attributes: Attributes to write on the element, keyed by qualified name.
        public init(_ name: String, value: String, kind: Kind = .custom, attributes: [String: String] = [:]) {
            self.name = name
            self.value = value
            self.kind = kind
            self.attributes = attributes
        }
    }
}

extension PublicationMetadata.Contributor {
    /// A relator code, with named values for common MARC roles.
    public struct Role: RawRepresentable, Codable, Hashable, Sendable, ExpressibleByStringLiteral {
        public let rawValue: String

        /// Creates a `Role` value.
        ///
        /// - Parameters:
        ///   - rawValue: Serialized value to represent.
        public init(rawValue: String) { self.rawValue = rawValue }
        /// Creates a `Role` value.
        ///
        /// - Parameters:
        ///   - value: Value to encode or store.
        public init(stringLiteral value: String) { self.init(rawValue: value) }

        public static let author: Self = "aut"
        public static let translator: Self = "trl"
        public static let illustrator: Self = "ill"
        public static let editor: Self = "edt"
        public static let narrator: Self = "nrt"
    }
}
