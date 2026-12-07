public import EBOOKCore

extension FB2 {
    public struct BlockTitle: Equatable, Sendable {
        /// A line in a formatted FictionBook title.
        public enum Line: Equatable, Sendable {
            /// A paragraph of content.
            case paragraph(TextBlock)
            /// An explicit blank line.
            case emptyLine
        }

        public var lines: [Line]
        public var language: String?

        /// Creates a `BlockTitle` value.
        ///
        /// - Parameters:
        ///   - lines: Lines in the formatted title.
        ///   - language: Language tag for the publication or content.
        public init(_ lines: [Line], language: String? = nil) {
            self.lines = lines
            self.language = language
        }
    }

    public struct Poem: Equatable, Sendable {
        /// A component that can appear in `FB2.Poem`.
        public enum Part: Equatable, Sendable {
            /// A subtitle within the surrounding content.
            case subtitle(TextBlock)
            /// A group of verse lines in a poem.
            case stanza(Stanza)
        }

        public struct Stanza: Equatable, Sendable {
            public var title: BlockTitle?
            public var subtitle: TextBlock?
            /// Individual verse lines, each with its own inline formatting and attributes.
            public var verses: [TextBlock]
            public var language: String?

            /// Creates a `Stanza` value.
            ///
            /// - Parameters:
            ///   - verses: Verse lines in stanza order.
            ///   - title: Title of the publication or content item.
            ///   - subtitle: Subtitle displayed with the stanza.
            ///   - language: Language tag for the publication or content.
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

        /// Creates a `Poem` value.
        ///
        /// - Parameters:
        ///   - parts: Ordered structural components of the value.
        ///   - id: Identifier used to address this item.
        ///   - language: Language tag for the publication or content.
        ///   - title: Title of the publication or content item.
        ///   - epigraphs: Epigraphs that precede the content.
        ///   - authors: Publication or section authors in display order.
        ///   - date: Date recorded for the title, document, or poem.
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
        /// A block of content supported by `FB2.Epigraph`.
        public enum Block: Equatable, Sendable {
            /// A paragraph of content.
            case paragraph(TextBlock)
            /// A poem in the surrounding content.
            case poem(Poem)
            /// A quoted passage in the surrounding content.
            case citation(Citation)
            /// An explicit blank line.
            case emptyLine
        }

        public var id: String?
        public var blocks: [Block]
        public var authors: [TextBlock]

        /// Creates a `Epigraph` value.
        ///
        /// - Parameters:
        ///   - blocks: Content blocks in reading order.
        ///   - id: Identifier used to address this item.
        ///   - authors: Publication or section authors in display order.
        public init(blocks: [Block], id: String? = nil, authors: [TextBlock] = []) {
            self.blocks = blocks
            self.id = id
            self.authors = authors
        }
    }

    public struct Citation: Equatable, Sendable {
        /// A block of content supported by `FB2.Citation`.
        public enum Block: Equatable, Sendable {
            /// A paragraph of content.
            case paragraph(TextBlock)
            /// A poem in the surrounding content.
            case poem(Poem)
            /// A subtitle within the surrounding content.
            case subtitle(TextBlock)
            /// A table in the surrounding content.
            case table(Table)
            /// An explicit blank line.
            case emptyLine
        }

        public var id: String?
        public var language: String?
        public var blocks: [Block]
        public var authors: [TextBlock]

        /// Creates a `Citation` value.
        ///
        /// - Parameters:
        ///   - blocks: Content blocks in reading order.
        ///   - id: Identifier used to address this item.
        ///   - language: Language tag for the publication or content.
        ///   - authors: Publication or section authors in display order.
        public init(blocks: [Block], id: String? = nil, language: String? = nil, authors: [TextBlock] = []) {
            self.blocks = blocks
            self.id = id
            self.language = language
            self.authors = authors
        }
    }

    public struct Table: Equatable, Sendable {
        /// Horizontal alignment of FictionBook table content.
        public enum Alignment: String, Equatable, Sendable {
            /// Aligns or places the content on the left.
            case left
            /// Centers the content.
            case center
            /// Aligns or places the content on the right.
            case right
        }

        /// Vertical alignment of FictionBook table content.
        public enum VerticalAlignment: String, Equatable, Sendable {
            /// Aligns content to the top of the cell.
            case top
            /// Centers content vertically within the cell.
            case middle
            /// Aligns content to the bottom of the cell.
            case bottom
        }

        /// An XML Schema integer, with no machine-word limit on the value stored in the book.
        public struct Span: RawRepresentable, Equatable, Sendable, ExpressibleByIntegerLiteral {
            public let rawValue: String

            /// Creates a `Span` value.
            ///
            /// - Parameters:
            ///   - rawValue: Serialized value to represent.
            public init?(rawValue: String) {
                let value = FB2BlockMarkup.trimXMLWhitespace(rawValue)
                let bytes = value.utf8
                let digits = bytes.first == 43 || bytes.first == 45 ? bytes.dropFirst() : bytes[...]
                guard !digits.isEmpty, digits.allSatisfy({ (48...57).contains($0) }) else { return nil }
                self.rawValue = value
            }

            /// Creates a `Span` value.
            ///
            /// - Parameters:
            ///   - value: Value to encode or store.
            public init(_ value: Int) {
                self.rawValue = String(value)
            }

            /// Creates a `Span` value.
            ///
            /// - Parameters:
            ///   - value: Value to encode or store.
            public init(integerLiteral value: Int) {
                self.init(value)
            }
        }

        public struct Cell: Equatable, Sendable {
            /// Identifies the type of `FB2.Table.Cell`.
            public enum Kind: Equatable, Sendable {
                /// A table header cell.
                case header
                /// A table data cell.
                case data
            }

            public var kind: Kind
            public var text: TextBlock
            public var columnSpan: Span?
            public var rowSpan: Span?
            public var alignment: Alignment?
            public var verticalAlignment: VerticalAlignment?

            /// Creates a `Cell` value.
            ///
            /// - Parameters:
            ///   - kind: Variant controlling how the element or metadata is represented.
            ///   - text: Text or textual reference carried by the element.
            ///   - columnSpan: Number of columns occupied by the cell.
            ///   - rowSpan: Number of rows occupied by the cell.
            ///   - alignment: Horizontal alignment override.
            ///   - verticalAlignment: Vertical positioning of content within the cell.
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

            /// Creates a `Row` value.
            ///
            /// - Parameters:
            ///   - cells: Cells in the order they appear in the row.
            ///   - alignment: Horizontal alignment override.
            public init(cells: [Cell], alignment: Alignment? = nil) {
                self.cells = cells
                self.alignment = alignment
            }
        }

        public var id: String?
        public var style: String?
        public var rows: [Row]

        /// Creates a `Table` value.
        ///
        /// - Parameters:
        ///   - rows: Table rows in display order.
        ///   - id: Identifier used to address this item.
        ///   - style: FictionBook style to apply to the table.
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

        /// Creates a `ImageReference` value.
        ///
        /// - Parameters:
        ///   - href: Link target, resolved relative to the containing document when relative.
        ///   - id: Identifier used to address this item.
        ///   - alternativeText: Text to use as an accessible alternative to the image.
        ///   - title: Title of the publication or content item.
        ///   - linkType: Link type recorded in the FictionBook XML.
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
