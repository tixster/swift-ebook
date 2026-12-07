import EBOOKCore

enum XHTMLStructureMarkup {
    private typealias Element = PublicationXML.Element
    private typealias Document = EPUB.XHTMLDocument
    private typealias List = Document.List
    private typealias Table = Document.Table

    static func block(for element: PublicationXML.Element) -> EPUB.XHTMLDocument.Block? {
        if let kind = List.Kind(rawValue: element.localName) { return .list(readList(element, kind: kind)) }
        if element.localName == "table" { return .table(readTable(element)) }
        return nil
    }

    private static func readList(_ element: Element, kind: List.Kind) -> List {
        let parts = children(of: element).compactMap { child -> List.Part? in
            if kind == .description, child.localName == "div" {
                return .group(children(of: child).compactMap(readItem), attributes: child.attributes)
            }
            return readItem(child).map(List.Part.item)
        }
        return List(kind, parts: parts, attributes: element.attributes)
    }

    private static func readItem(_ element: Element) -> List.Item? {
        guard let kind = List.Item.Kind(rawValue: element.localName) else { return nil }
        return .init(kind, content: readFlow(element), attributes: element.attributes)
    }

    private static func readTable(_ element: Element) -> Table {
        let parts = children(of: element).compactMap { child -> Table.Part? in
            switch child.localName {
            case "caption":
                return .caption(readFlow(child), attributes: child.attributes)
            case "col":
                return .column(attributes: child.attributes)
            case "colgroup":
                let columns = children(of: child).filter { $0.localName == "col" }.map(\.attributes)
                return .columnGroup(columns, attributes: child.attributes)
            case "tr":
                return .row(readRow(child))
            default:
                guard let kind = Table.Section.Kind(rawValue: child.localName) else { return nil }
                let rows = children(of: child).filter { $0.localName == "tr" }.map(readRow)
                return .section(.init(kind, rows: rows, attributes: child.attributes))
            }
        }
        return Table(parts: parts, attributes: element.attributes)
    }

    private static func readRow(_ element: Element) -> Table.Row {
        let cells = children(of: element).compactMap { cell -> Table.Cell? in
            guard let kind = Table.Cell.Kind(rawValue: cell.localName) else { return nil }
            return .init(kind, content: readFlow(cell), attributes: cell.attributes)
        }
        return .init(cells: cells, attributes: element.attributes)
    }

    private static func children(of element: Element) -> [Element] {
        element.elements.filter { $0.namespace == XHTMLTextMarkup.namespace }
    }

    private static func readFlow(_ element: Element) -> [Document.Flow] {
        var content: [Document.Flow] = []
        var pending: [PublicationXML.Node] = []
        func flushInline() {
            let inline = XHTMLTextMarkup.read(pending)
            if !inline.isEmpty { content.append(.inline(inline)) }
            pending.removeAll(keepingCapacity: true)
        }
        for child in element.children {
            if case let .element(element) = child, let block = Document.contentBlock(for: element) {
                flushInline()
                content.append(.block(block))
            } else {
                pending.append(child)
            }
        }
        flushInline()
        return content
    }

    // Use the existing rich-text tree to render XHTML and resolve typed notes through nested content.
    static func node(for list: EPUB.XHTMLDocument.List, version: EPUB.Version) throws -> RichText {
        let directItems = list.parts.compactMap { part -> List.Item? in
            if case let .item(item) = part { return item }
            return nil
        }
        let grouped = directItems.count != list.parts.count
        let valid: Bool
        switch list.kind {
        case .ordered, .unordered:
            valid = !grouped && directItems.allSatisfy { $0.kind == .item }
        case .description where grouped:
            valid = version == .epub3 && directItems.isEmpty
        case .description:
            valid =
                directItems.allSatisfy { $0.kind != .item }
                && (version == .epub2 || directItems.isEmpty || isDescription(directItems))
        }
        guard valid, version == .epub3 || !list.parts.isEmpty else {
            throw Document.Failure.invalidStructure(list.kind.rawValue)
        }

        let parts = try list.parts.map { part in
            switch part {
            case let .item(item):
                return try node(for: item, version: version)
            case let .group(items, attributes):
                guard isDescription(items),
                    items.drop(while: { $0.kind == .term }).allSatisfy({ $0.kind == .description })
                else {
                    throw Document.Failure.invalidStructure("dl/div")
                }
                return try element(
                    "div",
                    attributes: attributes,
                    content: items.map { try node(for: $0, version: version) }
                )
            }
        }
        return element(list.kind.rawValue, attributes: list.attributes, content: parts)
    }

    private static func isDescription(_ items: [List.Item]) -> Bool {
        items.first?.kind == .term && items.last?.kind == .description
    }

    private static func node(for item: List.Item, version: EPUB.Version) throws -> RichText {
        try element(
            item.kind.rawValue,
            attributes: item.attributes,
            content: nodes(for: item.content, version: version)
        )
    }

    static func node(for table: EPUB.XHTMLDocument.Table, version: EPUB.Version) throws -> RichText {
        let tags = table.parts.map(\.tag)
        let order: [String] =
            version == .epub2
            ? ["caption", "col", "colgroup", "thead", "tfoot", "tbody", "tr"]
            : ["caption", "colgroup", "thead", "tbody", "tr", "tfoot"]
        let tagSet = Set(tags)
        guard tags == order.flatMap({ tag in tags.filter { $0 == tag } }),
            ["caption", "thead", "tfoot"].allSatisfy({ tag in tags.filter({ $0 == tag }).count <= 1 }),
            !(tagSet.contains("col") && tagSet.contains("colgroup")),
            !(tagSet.contains("tbody") && tagSet.contains("tr"))
        else {
            throw Document.Failure.invalidStructure("table")
        }
        if version == .epub2 && !tagSet.contains("tbody") {
            guard tagSet.contains("tr"), tagSet.isDisjoint(with: ["thead", "tfoot"]) else {
                throw Document.Failure.invalidStructure("table")
            }
        }

        let parts = try table.parts.map { part in
            switch part {
            case let .caption(content, attributes):
                return try element("caption", attributes: attributes, content: nodes(for: content, version: version))
            case let .column(attributes):
                return element("col", attributes: attributes)
            case let .columnGroup(columns, attributes):
                return element(
                    "colgroup",
                    attributes: attributes,
                    content: columns.map { element("col", attributes: $0) }
                )
            case let .section(section):
                guard version == .epub3 || !section.rows.isEmpty else {
                    throw Document.Failure.invalidStructure(section.kind.rawValue)
                }
                let rows = try section.rows.map { try node(for: $0, version: version) }
                return element(section.kind.rawValue, attributes: section.attributes, content: rows)
            case let .row(row):
                return try node(for: row, version: version)
            }
        }
        return element("table", attributes: table.attributes, content: parts)
    }

    private static func node(for row: Table.Row, version: EPUB.Version) throws -> RichText {
        guard version == .epub3 || !row.cells.isEmpty else { throw Document.Failure.invalidStructure("tr") }
        let cells = try row.cells.map { cell in
            try element(
                cell.kind.rawValue,
                attributes: cell.attributes,
                content: nodes(for: cell.content, version: version)
            )
        }
        return element("tr", attributes: row.attributes, content: cells)
    }

    private static func nodes(for flow: [Document.Flow], version: EPUB.Version) throws -> [RichText] {
        try flow.flatMap { entry in
            switch entry {
            case let .inline(content): content
            case let .block(block): [try Document.node(for: block, version: version, wrapImage: false)]
            }
        }
    }

    static func element(_ name: String, attributes: [String: String], content: [RichText] = []) -> RichText {
        .element(.init(.other(name), children: content, attributes: attributes))
    }
}

private extension EPUB.XHTMLDocument.Table.Part {
    var tag: String {
        switch self {
        case .caption: "caption"
        case .column: "col"
        case .columnGroup: "colgroup"
        case .section(let section): section.kind.rawValue
        case .row: "tr"
        }
    }
}
