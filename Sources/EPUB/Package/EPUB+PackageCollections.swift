public import EBOOKCore

extension EPUB {
    /// A group of resources declared by a top-level OPF `collection` element or one of its children.
    public struct PackageCollection: Equatable, Sendable {
        public enum Direction: String, Sendable {
            case ltr, rtl, auto
        }

        public struct Metadata: Equatable, Sendable {
            public let attributes: [String: String]
            public let entries: [MetadataEntry]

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

            public init(href: String, relationships: [String] = [], mediaType: PublicationMediaType, id: String? = nil)
            {
                self.init(
                    href: href,
                    relationships: relationships,
                    mediaType: mediaType.rawValue,
                    id: id
                )
            }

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
