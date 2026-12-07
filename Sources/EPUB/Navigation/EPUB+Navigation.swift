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

        public init(type: String, title: String? = nil, href: String) {
            self.type = type
            self.title = title
            self.href = href
        }
    }
}
