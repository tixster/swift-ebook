extension EPUB {
    /// The contents hierarchy and the resource it was read from.
    public struct TableOfContents: Equatable, Sendable {
        public let items: [NavigationItem]
        public let source: Resource
        /// Issues detected while selecting the source, including recovery through an EPUB 3 NCX.
        public let diagnostics: [Diagnostic]
    }

    public struct NavigationItem: Equatable, Sendable {
        public let title: String
        /// The original href from the XHTML or NCX source.
        public let href: String?
        /// The resolved local destination, when the entry has a local link that can be resolved.
        public let target: NavigationTarget?
        public let children: [NavigationItem]
    }

    /// A local navigation destination. The fragment identifies a location within the resource.
    public struct NavigationTarget: Equatable, Sendable {
        /// The decoded, archive-relative path.
        public let path: String
        /// The manifest resource at this path, if declared.
        public let resource: Resource?
        /// The decoded fragment without the leading `#`, when present.
        public let fragment: String?
    }

    public struct GuideReference: Equatable, Sendable {
        public let type: String
        public let title: String?
        /// The original href, relative to the OPF package document.
        public let href: String

        /// Creates a `GuideReference` value.
        ///
        /// - Parameters:
        ///   - type: Vocabulary term describing the entry’s type.
        ///   - title: Title of the publication or content item.
        ///   - href: Link target, resolved relative to the containing document when relative.
        public init(type: String, title: String? = nil, href: String) {
            self.type = type
            self.title = title
            self.href = href
        }
    }
}
