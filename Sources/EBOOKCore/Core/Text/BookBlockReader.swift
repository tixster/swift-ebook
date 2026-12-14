/// The two XML representations share one block traversal without serializing an intermediate document.
package protocol BlockMarkup {
    var tag: MarkupTag { get }
    var attributes: [String: String] { get }
    var elements: [Self] { get }
    var text: String { get }
    var linkTarget: String? { get }
    func visitContent(text: (String) -> Void, element: (Self) -> Void)
}

extension PublicationXML.Element: BlockMarkup {
    package var linkTarget: String? { attributes[.href] ?? attribute(.href, in: XMLNamespace.xlink) }
    package func visitContent(text: (String) -> Void, element: (PublicationXML.Element) -> Void) {
        for child in children {
            switch child {
            case let .element(value): element(value)
            case let .text(value): text(value)
            case .comment, .processingInstruction: break
            }
        }
    }
}

extension BlockMarkup {
    private var visible: Bool {
        (!tag.excludesText || (tag == .style && attributes[.name] != nil)) && attributes[.hidden] == nil
            && attributes[.ariaHidden] != "true"
    }

    private func hasClass(_ name: String) -> Bool {
        attributes[.class]?.split(whereSeparator: \.isWhitespace).contains(Substring(name)) == true
    }

    private var imageSource: String? { attributes[.src] ?? linkTarget }

    private var inlineContent: [RichText] {
        var result: [RichText] = []
        visitContent(
            text: { result.append(.text($0)) },
            element: {
                if $0.visible { result.append($0.inlineNode) }
            }
        )
        return result
    }

    private var inlineNode: RichText {
        let kind: RichText.Inline.Kind
        var attrs = attributes
        var role: RichText.Inline.LinkRole?
        switch tag {
        case .strong, .b: kind = .bold
        case .emphasis, .em, .i: kind = .italic
        case .u: kind = .underline
        case .strikethrough, .s, .strike, .del: kind = .strikethrough
        case .sub: kind = .subscriptText
        case .sup: kind = .superscript
        case .code: kind = .code
        case .span, .style: kind = .span
        case .br: kind = .lineBreak
        case .img, .image:
            kind = .image
            attrs[.src] = imageSource
        case .a:
            kind = .link
            attrs[.href] = linkTarget
            let tokens = attrs[.epubType]?.split(whereSeparator: \.isWhitespace) ?? []
            if tokens.contains("noteref") || attrs[.type] == "note" || attrs[.role] == "doc-noteref" {
                role = .noteReference
            }
            if tokens.contains("backlink") || attrs[.role] == "doc-backlink" { role = .backlink }
        default: kind = .other(tag.rawValue)
        }
        return .element(.init(kind, children: inlineContent, attributes: attrs, linkRole: role))
    }

    package func bookBlocks(level: Int = 1) -> [BookBlock] {
        guard visible else { return [] }
        var result: [BookBlock] = []
        var run: [RichText] = []
        func flush() {
            if run.contains(where: { !$0.plainText.allSatisfy(\.isWhitespace) || isImage($0) }) {
                result.append(.paragraph(run))
            }
            run.removeAll(keepingCapacity: true)
        }
        func isImage(_ node: RichText) -> Bool {
            if case let .element(item) = node { return item.kind == .image }
            return false
        }
        visitContent(
            text: { run.append(.text($0)) },
            element: { node in
                guard node.visible else { return }
                func append(_ block: BookBlock) {
                    var attributes = node.attributes.filter { $0.key != "xmlns" && !$0.key.hasPrefix("xmlns:") }
                    switch block {
                    case .section:
                        attributes.removeValue(forKey: "id")
                        attributes.removeValue(forKey: "xml:id")
                    case .list: attributes.removeValue(forKey: "start")
                    case .poem, .separator:
                        let reserved = node.tag == .div && node.hasClass("poem") ? "poem" : "empty-line"
                        if let names = attributes["class"] {
                            let extra = names.split(whereSeparator: \.isWhitespace).filter { $0 != reserved }
                            attributes["class"] = extra.isEmpty ? nil : extra.joined(separator: " ")
                        }
                    default: break
                    }
                    result.append(block.attributes(attributes))
                }
                if let heading = node.tag.headingLevel {
                    flush()
                    append(.heading(level: heading, text: node.inlineContent))
                    return
                }
                switch node.tag {
                case .p, .v, .textAuthor, .address, .figcaption, .dt, .dd:
                    flush()
                    append(.paragraph(node.inlineContent))
                case .title, .subtitle:
                    flush()
                    let parts = node.elements.filter { $0.tag == .p }
                    let headings = parts.isEmpty ? [node] : parts
                    for heading in headings {
                        result.append(
                            .heading(
                                level: min(6, level + (node.tag == .subtitle ? 1 : 0)),
                                text: heading.inlineContent
                            )
                        )
                    }
                case .image, .img:
                    flush()
                    if let source = node.imageSource {
                        if node.tag == .img {
                            result.append(.image(source: source, attributes: node.attributes))
                        } else {
                            result.append(.image(source: source, alternativeText: node.attributes[.alt] ?? ""))
                        }
                    }
                case .section:
                    flush()
                    append(
                        .section(
                            id: node.attributes[.id] ?? node.attributes[.xmlID],
                            blocks: node.bookBlocks(level: level + 1)
                        )
                    )
                case .blockquote, .cite, .epigraph:
                    flush()
                    append(.quote(node.bookBlocks(level: level)))
                case .pre:
                    flush()
                    append(.code(node.text))
                case .ol, .ul, .menu:
                    flush()
                    let items = node.elements.filter { $0.tag == .li && $0.visible }.map { $0.bookBlocks(level: level) }
                    append(
                        .list(
                            ordered: node.tag == .ol,
                            items: items,
                            start: node.attributes[.start].flatMap(Int.init) ?? 1
                        )
                    )
                case .table:
                    flush()
                    let rows = node.elements.flatMap { [.thead, .tbody, .tfoot].contains($0.tag) ? $0.elements : [$0] }
                        .filter { $0.tag == .tr && $0.visible }.map { row in
                            row.elements.filter { [.td, .th].contains($0.tag) && $0.visible }.map {
                                BookBlock.Cell($0.inlineContent, isHeader: $0.tag == .th, attributes: $0.attributes)
                            }
                        }
                    append(
                        .table(rows: rows, caption: node.elements.first { $0.tag == .caption }?.inlineContent ?? [])
                    )
                case .poem,
                    .div where node.hasClass("poem"):
                    flush()
                    let stanzas = node.elements.filter { $0.tag == .stanza || $0.hasClass("stanza") }.map { stanza in
                        stanza.elements.filter { $0.tag == .v || $0.hasClass("verse") }.map {
                            TextBlock(content: $0.inlineContent)
                        }
                    }
                    let authors = node.elements.filter {
                        $0.tag == .textAuthor || $0.hasClass(MarkupTag.textAuthor.rawValue)
                    }
                    .map { TextBlock(content: $0.inlineContent) }
                    let title = node.elements.first { $0.tag == .title || $0.tag == .header }
                    append(
                        .poem(
                            stanzas: stanzas,
                            title: title?.elements.first?.inlineContent ?? title?.inlineContent ?? [],
                            authors: authors
                        )
                    )
                case .hr, .emptyLine,
                    .div where node.hasClass(MarkupTag.emptyLine.rawValue):
                    flush()
                    append(.separator)
                case .div, .header, .footer, .main, .article, .aside, .figure, .dl, .body, .nav, .details:
                    flush()
                    result += node.bookBlocks(level: level)
                default: run.append(node.inlineNode)
                }
            }
        )
        flush()
        return result
    }
}
