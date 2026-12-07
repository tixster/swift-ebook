public import EBOOKCore

extension FB2 {
    public struct BlockTitle: Equatable, Sendable {
        public enum Line: Equatable, Sendable {
            case paragraph(TextBlock)
            case emptyLine
        }

        public var lines: [Line]
        public var language: String?

        public init(_ lines: [Line], language: String? = nil) {
            self.lines = lines
            self.language = language
        }
    }

    public struct Poem: Equatable, Sendable {
        public enum Part: Equatable, Sendable {
            case subtitle(TextBlock)
            case stanza(Stanza)
        }

        public struct Stanza: Equatable, Sendable {
            public var title: BlockTitle?
            public var subtitle: TextBlock?
            /// Individual verse lines, each with its own inline formatting and attributes.
            public var verses: [TextBlock]
            public var language: String?

            public init(
                verses: [TextBlock],
                title: BlockTitle? = nil,
                subtitle: TextBlock? = nil,
                language: String? = nil
            ) {
                self.verses = verses
                self.title = title
                self.subtitle = subtitle
                self.language = language
            }
        }

        public typealias WritingDate = DateValue

        public var id: String?
        public var language: String?
        public var title: BlockTitle?
        public var epigraphs: [Epigraph]
        public var parts: [Part]
        public var authors: [TextBlock]
        public var date: WritingDate?

        public init(
            parts: [Part],
            id: String? = nil,
            language: String? = nil,
            title: BlockTitle? = nil,
            epigraphs: [Epigraph] = [],
            authors: [TextBlock] = [],
            date: WritingDate? = nil
        ) {
            self.parts = parts
            self.id = id
            self.language = language
            self.title = title
            self.epigraphs = epigraphs
            self.authors = authors
            self.date = date
        }
    }

    public struct Epigraph: Equatable, Sendable {
        public enum Block: Equatable, Sendable {
            case paragraph(TextBlock)
            case poem(Poem)
            case citation(Citation)
            case emptyLine
        }

        public var id: String?
        public var blocks: [Block]
        public var authors: [TextBlock]

        public init(blocks: [Block], id: String? = nil, authors: [TextBlock] = []) {
            self.blocks = blocks
            self.id = id
            self.authors = authors
        }
    }

    public struct Citation: Equatable, Sendable {
        public enum Block: Equatable, Sendable {
            case paragraph(TextBlock)
            case poem(Poem)
            case subtitle(TextBlock)
            case table(Table)
            case emptyLine
        }

        public var id: String?
        public var language: String?
        public var blocks: [Block]
        public var authors: [TextBlock]

        public init(blocks: [Block], id: String? = nil, language: String? = nil, authors: [TextBlock] = []) {
            self.blocks = blocks
            self.id = id
            self.language = language
            self.authors = authors
        }
    }

    public struct Table: Equatable, Sendable {
        public enum Alignment: String, Equatable, Sendable {
            case left, center, right
        }

        public enum VerticalAlignment: String, Equatable, Sendable {
            case top, middle, bottom
        }

        /// An XML Schema integer, with no machine-word limit on the value stored in the book.
        public struct Span: RawRepresentable, Equatable, Sendable, ExpressibleByIntegerLiteral {
            public let rawValue: String

            public init?(rawValue: String) {
                let value = FB2BlockMarkup.trimXMLWhitespace(rawValue)
                let bytes = value.utf8
                let digits = bytes.first == 43 || bytes.first == 45 ? bytes.dropFirst() : bytes[...]
                guard !digits.isEmpty, digits.allSatisfy({ (48...57).contains($0) }) else { return nil }
                self.rawValue = value
            }

            public init(_ value: Int) {
                self.rawValue = String(value)
            }

            public init(integerLiteral value: Int) {
                self.init(value)
            }
        }

        public struct Cell: Equatable, Sendable {
            public enum Kind: Equatable, Sendable {
                case header, data
            }

            public var kind: Kind
            public var text: TextBlock
            public var columnSpan: Span?
            public var rowSpan: Span?
            public var alignment: Alignment?
            public var verticalAlignment: VerticalAlignment?

            public init(
                _ kind: Kind = .data,
                text: TextBlock,
                columnSpan: Span? = nil,
                rowSpan: Span? = nil,
                alignment: Alignment? = nil,
                verticalAlignment: VerticalAlignment? = nil
            ) {
                self.kind = kind
                self.text = text
                self.columnSpan = columnSpan
                self.rowSpan = rowSpan
                self.alignment = alignment
                self.verticalAlignment = verticalAlignment
            }
        }

        public struct Row: Equatable, Sendable {
            public var cells: [Cell]
            public var alignment: Alignment?

            public init(cells: [Cell], alignment: Alignment? = nil) {
                self.cells = cells
                self.alignment = alignment
            }
        }

        public var id: String?
        public var style: String?
        public var rows: [Row]

        public init(rows: [Row], id: String? = nil, style: String? = nil) {
            self.rows = rows
            self.id = id
            self.style = style
        }
    }

    /// An image already identified by its link in the document or by a remote URL.
    public struct ImageReference: Equatable, Sendable {
        public var href: String
        public var id: String?
        public var alternativeText: String?
        public var title: String?
        public var linkType: String?

        public init(
            href: String,
            id: String? = nil,
            alternativeText: String? = nil,
            title: String? = nil,
            linkType: String? = nil
        ) {
            self.href = href
            self.id = id
            self.alternativeText = alternativeText
            self.title = title
            self.linkType = linkType
        }
    }
}
