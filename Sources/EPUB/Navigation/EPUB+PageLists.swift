extension EPUB {
    public struct PageList: Equatable, Sendable {
        public let title: String?
        public let pages: [PageReference]

        public init(title: String? = nil, pages: [PageReference]) {
            self.title = title
            self.pages = pages
        }

        public func page(labeled label: String) -> PageReference? {
            pages.first { $0.label == label }
        }
    }

    public struct PageReference: Equatable, Sendable {
        public struct NCX: Equatable, Sendable {
            public enum Kind: String, Sendable {
                case front, normal, special
            }

            public let kind: Kind
            /// A positive integer in decimal notation, when provided by the NCX.
            public let value: String?
            public let id: String?

            public init(kind: Kind, value: String? = nil, id: String? = nil) {
                self.kind = kind
                self.value = value
                self.id = id
            }
        }

        public let label: String
        /// A URL relative to the EPUB navigation document.
        public let href: String
        /// The page type, optional numeric value, and ID from an EPUB 2 NCX.
        public let ncx: NCX?

        public init(label: String, href: String, ncx: NCX? = nil) {
            self.label = label
            self.href = href
            self.ncx = ncx
        }
    }
}
