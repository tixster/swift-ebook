extension EPUB {
    public struct Landmarks: Equatable, Sendable {
        public let title: String?
        public let entries: [Landmark]
        public let isHidden: Bool
        /// Vocabulary declarations from the XHTML document's `epub:prefix` attribute.
        public let prefixes: String?

        /// Creates a `Landmarks` value.
        ///
        /// - Parameters:
        ///   - title: Title of the publication or content item.
        ///   - entries: Entries belonging to this container, in publication order.
        ///   - isHidden: Whether the landmarks navigation is hidden in the visible document.
        ///   - prefixes: Vocabulary prefixes and their namespace URIs.
        public init(title: String? = nil, entries: [Landmark], isHidden: Bool = false, prefixes: String? = nil) {
            self.title = title
            self.entries = entries
            self.isHidden = isHidden
            self.prefixes = prefixes
        }
    }

    public struct Landmark: Equatable, Sendable {
        public struct Role: RawRepresentable, Hashable, Sendable {
            public static let cover = Self(rawValue: "cover")
            public static let bodyMatter = Self(rawValue: "bodymatter")
            public static let frontMatter = Self(rawValue: "frontmatter")
            public static let backMatter = Self(rawValue: "backmatter")
            public static let tableOfContents = Self(rawValue: EPUBNavigationType.contents)
            public static let listOfIllustrations = Self(rawValue: "loi")
            public static let glossary = Self(rawValue: "glossary")
            public static let index = Self(rawValue: "index")

            public let rawValue: String
            /// Creates a `Role` value.
            ///
            /// - Parameters:
            ///   - rawValue: Serialized value to represent.
            public init(rawValue: String) { self.rawValue = rawValue }
        }

        public let label: String
        /// The original URL relative to the navigation document. A grouping label has no URL.
        public let href: String?
        public let roles: [Role]
        public let children: [Landmark]

        /// Creates a `Landmark` value.
        ///
        /// - Parameters:
        ///   - label: Human-readable label displayed for the entry.
        ///   - href: Link target, resolved relative to the containing document when relative.
        ///   - roles: Vocabulary terms describing the contributor, landmark, or collection roles.
        ///   - children: Nested elements or entries in document order.
        public init(label: String, href: String?, roles: [Role] = [], children: [Landmark] = []) {
            self.label = label
            self.href = href
            self.roles = roles
            self.children = children
        }
    }
}
