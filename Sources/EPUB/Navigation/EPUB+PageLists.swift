extension EPUB {
    public struct PageList: Equatable, Sendable {
        public let title: String?
        public let pages: [PageReference]

        /// Creates a `PageList` value.
        ///
        /// - Parameters:
        ///   - title: Title of the publication or content item.
        ///   - pages: Page references in navigation order.
        public init(title: String? = nil, pages: [PageReference]) {
            self.title = title
            self.pages = pages
        }

        /// - Parameters:
        ///   - label: Human-readable label displayed for the entry.
        public func page(labeled label: String) -> PageReference? {
            pages.first { $0.label == label }
        }
    }

    public struct PageReference: Equatable, Sendable {
        public struct NCX: Equatable, Sendable {
            /// Identifies the type of `EPUB.PageReference.NCX`.
            public enum Kind: String, Sendable {
                /// A page in the front matter.
                case front
                /// A page in the main body of the publication.
                case normal
                /// A page outside the standard front-matter or body sequence.
                case special
            }

            public let kind: Kind
            /// A positive integer in decimal notation, when provided by the NCX.
            public let value: String?
            public let id: String?

            /// Creates a `NCX` value.
            ///
            /// - Parameters:
            ///   - kind: Variant controlling how the element or metadata is represented.
            ///   - value: Value to encode or store.
            ///   - id: Identifier used to address this item.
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

        /// Creates a `PageReference` value.
        ///
        /// - Parameters:
        ///   - label: Human-readable label displayed for the entry.
        ///   - href: Link target, resolved relative to the containing document when relative.
        ///   - ncx: EPUB 2 metadata for this page-list entry.
        public init(label: String, href: String, ncx: NCX? = nil) {
            self.label = label
            self.href = href
            self.ncx = ncx
        }
    }
}
