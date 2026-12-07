public import EBOOKCore

extension EPUB.XHTMLDocument {
    /// Mixed content of a list item, table caption or cell, in document order.
    public enum Flow: Equatable, Sendable {
        /// Inline children within the current flow.
        case inline([RichText])
        /// Block-level children within the current flow.
        case block(Block)
    }

    public struct List: Equatable, Sendable {
        /// Identifies the type of `EPUB.XHTMLDocument.List`.
        public enum Kind: String, Sendable {
            /// A list with ordered items.
            case ordered = "ol"
            /// A list with unordered items.
            case unordered = "ul"
            /// A description list that associates terms with descriptions.
            case description = "dl"
        }

        /// A component that can appear in `EPUB.XHTMLDocument.List`.
        public enum Part: Equatable, Sendable {
            /// An individual list item.
            case item(Item)
            /// A group of terms and descriptions wrapped in a `div` in EPUB 3.
            case group([Item], attributes: [String: String] = [:])
        }

        public struct Item: Equatable, Sendable {
            /// Identifies the type of `EPUB.XHTMLDocument.List.Item`.
            public enum Kind: String, Sendable {
                /// An individual list item.
                case item = "li"
                /// A term in a description list.
                case term = "dt"
                /// A description associated with a term in a description list.
                case description = "dd"
            }

            public var kind: Kind
            public var content: [Flow]
            public var attributes: [String: String]

            /// Creates a `Item` value.
            ///
            /// - Parameters:
            ///   - kind: Variant controlling how the element or metadata is represented.
            ///   - content: Content to store, in document order when supplied as an array.
            ///   - attributes: Attributes to write on the element, keyed by qualified name.
            public init(_ kind: Kind = .item, content: [Flow], attributes: [String: String] = [:]) {
                self.kind = kind
                self.content = content
                self.attributes = attributes
            }
        }

        public var kind: Kind
        public var parts: [Part]
        public var attributes: [String: String]

        /// Creates a `List` value.
        ///
        /// - Parameters:
        ///   - kind: Variant controlling how the element or metadata is represented.
        ///   - parts: Ordered structural components of the value.
        ///   - attributes: Attributes to write on the element, keyed by qualified name.
        public init(_ kind: Kind, parts: [Part], attributes: [String: String] = [:]) {
            self.kind = kind
            self.parts = parts
            self.attributes = attributes
        }

        /// Creates a `List` value.
        ///
        /// - Parameters:
        ///   - kind: Variant controlling how the element or metadata is represented.
        ///   - items: List items in display order.
        ///   - attributes: Attributes to write on the element, keyed by qualified name.
        public init(_ kind: Kind, items: [Item], attributes: [String: String] = [:]) {
            self.init(kind, parts: items.map(Part.item), attributes: attributes)
        }
    }

    public struct Table: Equatable, Sendable {
        /// A component that can appear in `EPUB.XHTMLDocument.Table`.
        public enum Part: Equatable, Sendable {
            /// A caption attached to the table.
            case caption([Flow], attributes: [String: String] = [:])
            /// Attributes for a single table column.
            case column(attributes: [String: String] = [:])
            /// A group of table columns with shared attributes.
            case columnGroup([[String: String]], attributes: [String: String] = [:])
            /// A table section containing rows.
            case section(Section)
            /// A single table row.
            case row(Row)
        }

        public struct Section: Equatable, Sendable {
            /// Identifies the type of `EPUB.XHTMLDocument.Table.Section`.
            public enum Kind: String, Sendable {
                /// The header row group of a table.
                case head = "thead"
                /// A main row group of a table.
                case body = "tbody"
                /// The footer row group of a table.
                case foot = "tfoot"
            }

            public var kind: Kind
            public var rows: [Row]
            public var attributes: [String: String]

            /// Creates a `Section` value.
            ///
            /// - Parameters:
            ///   - kind: Variant controlling how the element or metadata is represented.
            ///   - rows: Table rows in display order.
            ///   - attributes: Attributes to write on the element, keyed by qualified name.
            public init(_ kind: Kind, rows: [Row], attributes: [String: String] = [:]) {
                self.kind = kind
                self.rows = rows
                self.attributes = attributes
            }
        }

        public struct Row: Equatable, Sendable {
            public var cells: [Cell]
            public var attributes: [String: String]

            /// Creates a `Row` value.
            ///
            /// - Parameters:
            ///   - cells: Cells in the order they appear in the row.
            ///   - attributes: Attributes to write on the element, keyed by qualified name.
            public init(cells: [Cell], attributes: [String: String] = [:]) {
                self.cells = cells
                self.attributes = attributes
            }
        }

        public struct Cell: Equatable, Sendable {
            /// Identifies the type of `EPUB.XHTMLDocument.Table.Cell`.
            public enum Kind: String, Sendable {
                /// A table header cell.
                case header = "th"
                /// A table data cell.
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

            /// Creates a `Cell` value.
            ///
            /// - Parameters:
            ///   - kind: Variant controlling how the element or metadata is represented.
            ///   - content: Content to store, in document order when supplied as an array.
            ///   - columnSpan: Number of columns occupied by the cell.
            ///   - rowSpan: Number of rows occupied by the cell.
            ///   - attributes: Attributes to write on the element, keyed by qualified name.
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

        /// Creates a `Table` value.
        ///
        /// - Parameters:
        ///   - parts: Ordered structural components of the value.
        ///   - attributes: Attributes to write on the element, keyed by qualified name.
        public init(parts: [Part], attributes: [String: String] = [:]) {
            self.parts = parts
            self.attributes = attributes
        }

        /// Creates a `Table` value.
        ///
        /// - Parameters:
        ///   - rows: Table rows in display order.
        ///   - attributes: Attributes to write on the element, keyed by qualified name.
        public init(rows: [Row], attributes: [String: String] = [:]) {
            self.init(parts: rows.map(Part.row), attributes: attributes)
        }
    }
}
