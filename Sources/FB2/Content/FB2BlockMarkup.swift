import EBOOKCore

extension PublicationXML.Element {
    var fb2Children: [PublicationXML.Element] { elements.filter { $0.namespace == FB2TextMarkup.namespace } }
}

/// Maps native FB2 blocks without flattening their inline text or nested blocks.
enum FB2BlockMarkup {
    typealias Element = PublicationXML.Element

    static func trimXMLWhitespace(_ value: String) -> String {
        let bytes = value.utf8
        func isSpace(_ byte: UInt8) -> Bool { byte == 32 || byte == 9 || byte == 10 || byte == 13 }
        guard let first = bytes.firstIndex(where: { !isSpace($0) }),
            let last = bytes.lastIndex(where: { !isSpace($0) })
        else { return "" }
        return String(decoding: bytes[first...last], as: UTF8.self)
    }

    static func sectionBlocks(in section: Element) -> [Element] {
        let names: Set<String> = ["p", "image", "subtitle", "poem", "cite", "table", "empty-line"]
        return section.fb2Children.filter { names.contains($0.localName) }
    }

    static func sectionBlock(_ element: Element) -> FB2.Section.Block? {
        switch element.localName {
        case "p": .richParagraph(FB2TextMarkup.read(element), attributes: textAttributes(element))
        case "image": .imageReference(imageReference(element))
        case "subtitle": .subtitle(text(element))
        case "poem": .poem(poem(element))
        case "cite": .citation(citation(element))
        case "table": .table(table(element))
        case "empty-line": .emptyLine
        default: nil
        }
    }

    static func imageReference(_ element: Element) -> FB2.ImageReference {
        .init(
            href: element.attribute("href", in: FB2TextMarkup.xlink) ?? "",
            id: element.attributes["id"],
            alternativeText: element.attributes["alt"],
            title: element.attributes["title"],
            linkType: element.attribute("type", in: FB2TextMarkup.xlink)
        )
    }

    private static func poem(_ element: Element) -> FB2.Poem {
        let children = element.fb2Children
        let parts = children.compactMap { child -> FB2.Poem.Part? in
            switch child.localName {
            case "subtitle": .subtitle(text(child))
            case "stanza":
                .stanza(
                    .init(
                        verses: child.all("v", in: FB2TextMarkup.namespace).map(text),
                        title: title(child.first("title", in: FB2TextMarkup.namespace)),
                        subtitle: child.first("subtitle", in: FB2TextMarkup.namespace).map(text),
                        language: child.attributes["xml:lang"]
                    )
                )
            default: nil
            }
        }
        let date = element.first("date", in: FB2TextMarkup.namespace).map {
            FB2.Poem.WritingDate($0.text, value: $0.attributes["value"], language: $0.attributes["xml:lang"])
        }
        return .init(
            parts: parts,
            id: element.attributes["id"],
            language: element.attributes["xml:lang"],
            title: title(element.first("title", in: FB2TextMarkup.namespace)),
            epigraphs: children.filter { $0.localName == "epigraph" }.map(epigraph),
            authors: authors(element),
            date: date
        )
    }

    private static func citation(_ element: Element) -> FB2.Citation {
        let blocks = element.fb2Children.compactMap { child -> FB2.Citation.Block? in
            switch child.localName {
            case "p": .paragraph(text(child))
            case "poem": .poem(poem(child))
            case "subtitle": .subtitle(text(child))
            case "table": .table(table(child))
            case "empty-line": .emptyLine
            default: nil
            }
        }
        return .init(
            blocks: blocks,
            id: element.attributes["id"],
            language: element.attributes["xml:lang"],
            authors: authors(element)
        )
    }

    private static func table(_ element: Element) -> FB2.Table {
        let rows = element.all("tr", in: FB2TextMarkup.namespace).map { row in
            let cells = row.fb2Children.compactMap { cell -> FB2.Table.Cell? in
                guard cell.localName == "th" || cell.localName == "td" else { return nil }
                let attributes = cell.attributes
                return .init(
                    cell.localName == "th" ? .header : .data,
                    text: text(cell),
                    columnSpan: attributes["colspan"].flatMap(FB2.Table.Span.init(rawValue:)),
                    rowSpan: attributes["rowspan"].flatMap(FB2.Table.Span.init(rawValue:)),
                    alignment: attributes["align"].flatMap(alignment),
                    verticalAlignment: attributes["valign"].flatMap(verticalAlignment)
                )
            }
            return FB2.Table.Row(cells: cells, alignment: row.attributes["align"].flatMap(alignment))
        }
        return .init(rows: rows, id: element.attributes["id"], style: element.attributes["style"])
    }

    static func title(_ element: Element?) -> FB2.BlockTitle? {
        guard let element else { return nil }
        let lines = element.fb2Children.compactMap { child -> FB2.BlockTitle.Line? in
            switch child.localName {
            case "p": .paragraph(text(child))
            case "empty-line": .emptyLine
            default: nil
            }
        }
        return .init(lines, language: element.attributes["xml:lang"])
    }

    static func epigraph(_ element: Element) -> FB2.Epigraph {
        let blocks = element.fb2Children.compactMap { child -> FB2.Epigraph.Block? in
            switch child.localName {
            case "p": .paragraph(text(child))
            case "poem": .poem(poem(child))
            case "cite": .citation(citation(child))
            case "empty-line": .emptyLine
            default: nil
            }
        }
        return .init(blocks: blocks, id: element.attributes["id"], authors: authors(element))
    }

    private static func authors(_ element: Element) -> [TextBlock] {
        element.all("text-author", in: FB2TextMarkup.namespace).map(text)
    }

    private static func text(_ element: Element) -> TextBlock {
        TextBlock(content: FB2TextMarkup.read(element), attributes: textAttributes(element))
    }

    private static func textAttributes(_ element: Element) -> [String: String] {
        [
            "id": element.attributes["id"], "style": element.attributes["style"],
            "xml:lang": element.attributes["xml:lang"],
        ]
        .compactMapValues { $0 }
    }

    static func alignment(_ value: String) -> FB2.Table.Alignment? {
        .init(rawValue: trimXMLWhitespace(value))
    }

    static func verticalAlignment(_ value: String) -> FB2.Table.VerticalAlignment? {
        .init(rawValue: trimXMLWhitespace(value))
    }
}
