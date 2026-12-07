extension EPUB {
    public struct NavigationItem: Equatable, Sendable {
        public let title: String
        /// The original href, relative to the navigation document when it is not absolute.
        public let href: String?
        public let children: [NavigationItem]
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
