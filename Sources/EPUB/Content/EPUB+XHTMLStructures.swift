public import EBOOKCore

extension EPUB.XHTMLDocument {
    /// Mixed content of a list item, table caption or cell, in document order.
    public enum Flow: Equatable, Sendable {
        case inline([RichText])
        case block(Block)
    }

    public struct List: Equatable, Sendable {
        public enum Kind: String, Sendable {
            case ordered = "ol"
            case unordered = "ul"
            case description = "dl"
        }

        public enum Part: Equatable, Sendable {
            case item(Item)
            /// A group of terms and descriptions wrapped in a `div` in EPUB 3.
            case group([Item], attributes: [String: String] = [:])
        }

        public struct Item: Equatable, Sendable {
            public enum Kind: String, Sendable {
                case item = "li"
                case term = "dt"
                case description = "dd"
            }

            public var kind: Kind
            public var content: [Flow]
            public var attributes: [String: String]

            public init(_ kind: Kind = .item, content: [Flow], attributes: [String: String] = [:]) {
                self.kind = kind
                self.content = content
                self.attributes = attributes
            }
        }

        public var kind: Kind
        public var parts: [Part]
        public var attributes: [String: String]

        public init(_ kind: Kind, parts: [Part], attributes: [String: String] = [:]) {
            self.kind = kind
            self.parts = parts
            self.attributes = attributes
        }

        public init(_ kind: Kind, items: [Item], attributes: [String: String] = [:]) {
            self.init(kind, parts: items.map(Part.item), attributes: attributes)
        }
    }

    public struct Table: Equatable, Sendable {
        public enum Part: Equatable, Sendable {
            case caption([Flow], attributes: [String: String] = [:])
            case column(attributes: [String: String] = [:])
            case columnGroup([[String: String]], attributes: [String: String] = [:])
            case section(Section)
            case row(Row)
        }

        public struct Section: Equatable, Sendable {
            public enum Kind: String, Sendable {
                case head = "thead"
                case body = "tbody"
                case foot = "tfoot"
            }

            public var kind: Kind
            public var rows: [Row]
            public var attributes: [String: String]

            public init(_ kind: Kind, rows: [Row], attributes: [String: String] = [:]) {
                self.kind = kind
                self.rows = rows
                self.attributes = attributes
            }
        }

        public struct Row: Equatable, Sendable {
            public var cells: [Cell]
            public var attributes: [String: String]

            public init(cells: [Cell], attributes: [String: String] = [:]) {
                self.cells = cells
                self.attributes = attributes
            }
        }

        public struct Cell: Equatable, Sendable {
            public enum Kind: String, Sendable {
                case header = "th"
                case data = "td"
            }

            public var kind: Kind
            public var content: [Flow]
            public var attributes: [String: String]

            public var columnSpan: Int? {
                get { attributes["colspan"].flatMap(Int.init) }
                set { attributes["colspan"] = newValue.map(String.init) }
            }

            public var rowSpan: Int? {
                get { attributes["rowspan"].flatMap(Int.init) }
                set { attributes["rowspan"] = newValue.map(String.init) }
            }

            public init(
                _ kind: Kind = .data,
                content: [Flow],
                columnSpan: Int? = nil,
                rowSpan: Int? = nil,
                attributes: [String: String] = [:]
            ) {
                self.kind = kind
                self.content = content
                self.attributes = attributes
                if let columnSpan { self.columnSpan = columnSpan }
                if let rowSpan { self.rowSpan = rowSpan }
            }
        }

        /// Table children in XHTML document order.
        public var parts: [Part]
        public var attributes: [String: String]

        public init(parts: [Part], attributes: [String: String] = [:]) {
            self.parts = parts
            self.attributes = attributes
        }

        public init(rows: [Row], attributes: [String: String] = [:]) {
            self.init(parts: rows.map(Part.row), attributes: attributes)
        }
    }
}
