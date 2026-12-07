public import EBOOKCore

extension EPUB {
    /// A group of resources declared by a top-level OPF `collection` element or one of its children.
    public struct PackageCollection: Equatable, Sendable {
        /// Base text direction declared by the OPF collection.
        public enum Direction: String, Sendable {
            /// Sets left-to-right base text direction.
            case ltr
            /// Sets right-to-left base text direction.
            case rtl
            /// Allows the reading system to choose.
            case auto
        }

        public struct Metadata: Equatable, Sendable {
            public let attributes: [String: String]
            public let entries: [MetadataEntry]

            /// Creates a `Metadata` value.
            ///
            /// - Parameters:
            ///   - entries: Entries belonging to this container, in publication order.
            ///   - attributes: Attributes to write on the element, keyed by qualified name.
            public init(entries: [MetadataEntry], attributes: [String: String] = [:]) {
                self.entries = entries
                self.attributes = attributes
            }
        }

        public struct Link: Equatable, Sendable {
            /// The reference as written, relative to the OPF package document.
            public let href: String
            public let relationships: [String]
            public let mediaType: String?
            public var publicationMediaType: PublicationMediaType? {
                mediaType.map(PublicationMediaType.init(rawValue:))
            }
            public let id: String?

            /// Creates a `Link` value.
            ///
            /// - Parameters:
            ///   - href: Link target, resolved relative to the containing document when relative.
            ///   - relationships: Relationship tokens describing the linked resource.
            ///   - mediaType: MIME type of the content or resource.
            ///   - id: Identifier used to address this item.
            public init(href: String, relationships: [String] = [], mediaType: PublicationMediaType, id: String? = nil)
            {
                self.init(
                    href: href,
                    relationships: relationships,
                    mediaType: mediaType.rawValue,
                    id: id
                )
            }

            /// Creates a `Link` value.
            ///
            /// - Parameters:
            ///   - href: Link target, resolved relative to the containing document when relative.
            ///   - relationships: Relationship tokens describing the linked resource.
            ///   - mediaType: MIME type of the content or resource.
            ///   - id: Identifier used to address this item.
            public init(href: String, relationships: [String] = [], mediaType: String? = nil, id: String? = nil) {
                self.href = href
                self.relationships = relationships
                self.mediaType = mediaType
                self.id = id
            }
        }

        public let roles: [String]
        public let id: String?
        public let language: String?
        public let direction: Direction?
        public let metadata: Metadata?
        public let children: [PackageCollection]
        public let links: [Link]

        /// Creates a `PackageCollection` value.
        ///
        /// - Parameters:
        ///   - roles: Vocabulary terms describing the contributor, landmark, or collection roles.
        ///   - id: Identifier used to address this item.
        ///   - language: Language tag for the publication or content.
        ///   - direction: Base text direction for the collection.
        ///   - metadata: Bibliographic or package metadata to store.
        ///   - children: Nested elements or entries in document order.
        ///   - links: Resource links that belong to the collection.
        public init(
            roles: [String],
            id: String? = nil,
            language: LanguageTag,
            direction: Direction? = nil,
            metadata: Metadata? = nil,
            children: [PackageCollection] = [],
            links: [Link] = []
        ) {
            self.init(
                roles: roles,
                id: id,
                language: language.rawValue,
                direction: direction,
                metadata: metadata,
                children: children,
                links: links
            )
        }

        /// Creates a `PackageCollection` value.
        ///
        /// - Parameters:
        ///   - roles: Vocabulary terms describing the contributor, landmark, or collection roles.
        ///   - id: Identifier used to address this item.
        ///   - language: Language tag for the publication or content.
        ///   - direction: Base text direction for the collection.
        ///   - metadata: Bibliographic or package metadata to store.
        ///   - children: Nested elements or entries in document order.
        ///   - links: Resource links that belong to the collection.
        public init(
            roles: [String],
            id: String? = nil,
            language: String? = nil,
            direction: Direction? = nil,
            metadata: Metadata? = nil,
            children: [PackageCollection] = [],
            links: [Link] = []
        ) {
            self.roles = roles
            self.id = id
            self.language = language
            self.direction = direction
            self.metadata = metadata
            self.children = children
            self.links = links
        }
    }
}
