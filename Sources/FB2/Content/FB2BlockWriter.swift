import EBOOKCore

extension FB2ContentWriter {
    mutating func formatted(_ text: TextBlock, as tag: MarkupTag) throws -> String {
        try paragraph(text.content, attributes: text.attributes, tag: tag)
    }

    mutating func poem(_ poem: FB2.Poem) throws -> String {
        var content = try poem.title.map { try title($0) } ?? ""
        content += try poem.epigraphs.map { try epigraph($0) }.joined()
        content += try poem.parts.map { part in
            switch part {
            case let .subtitle(text): try formatted(text, as: .subtitle)
            case let .stanza(stanza): try self.stanza(stanza)
            }
        }.joined()
        content += try authors(poem.authors)
        if let date = poem.date {
            let attributes = ["value": date.value, MarkupAttribute.xmlLang.rawValue: date.language].compactMapValues { $0 }
            content += try RichTextXML.element(
                .date,
                attributes: attributes,
                content: PublicationXML.escape(date.text)
            )
        }
        return try element("poem", id: poem.id, language: poem.language, content: content)
    }

    mutating func citation(_ citation: FB2.Citation) throws -> String {
        let content =
            try citation.blocks.map { block in
                switch block {
                case let .paragraph(text): try formatted(text, as: .p)
                case let .poem(poem): try self.poem(poem)
                case let .subtitle(text): try formatted(text, as: .subtitle)
                case let .table(table): try self.table(table)
                case .emptyLine: "<empty-line/>"
                }
            }.joined() + authors(citation.authors)
        return try element("cite", id: citation.id, language: citation.language, content: content)
    }

    mutating func table(_ table: FB2.Table) throws -> String {
        let content = try table.rows.map { row in
            let cells = try row.cells.map { cell in
                var attributes = cell.text.attributes
                attributes[.colSpan] = cell.columnSpan?.rawValue
                attributes[.rowSpan] = cell.rowSpan?.rawValue
                attributes[.align] = cell.alignment?.rawValue
                attributes[.valign] = cell.verticalAlignment?.rawValue
                return try paragraph(cell.text.content, attributes: attributes, tag: cell.kind == .header ? .th : .td)
            }.joined()
            let attributes = row.alignment.map { ["align": $0.rawValue] } ?? [:]
            return try RichTextXML.element(.tr, attributes: attributes, content: cells)
        }.joined()
        try registerIdentifier(table.id)
        let attributes = ["style": table.style, MarkupAttribute.id.rawValue: table.id].compactMapValues { $0 }
        return try RichTextXML.element(.table, attributes: attributes, content: content)
    }

    mutating func imageReference(_ image: FB2.ImageReference) throws -> String {
        try registerIdentifier(image.id)
        let attributes = [
            MarkupAttribute.xlinkHref.rawValue: image.href, MarkupAttribute.xlinkType.rawValue: image.linkType, MarkupAttribute.id.rawValue: image.id,
            MarkupAttribute.alt.rawValue: image.alternativeText, "title": image.title,
        ].compactMapValues { $0 }
        try RichTextXML.requireAttribute(.xlinkHref, in: attributes, tag: "image")
        return try RichTextXML.element(.image, attributes: attributes, content: nil)
    }

    private mutating func stanza(_ stanza: FB2.Poem.Stanza) throws -> String {
        var content = try stanza.title.map { try title($0) } ?? ""
        content += try stanza.subtitle.map { try formatted($0, as: .subtitle) } ?? ""
        content += try stanza.verses.map { try formatted($0, as: .v) }.joined()
        return try element("stanza", language: stanza.language, content: content)
    }

    mutating func title(_ title: FB2.BlockTitle) throws -> String {
        let content = try title.lines.map { line in
            switch line {
            case let .paragraph(text): try formatted(text, as: .p)
            case .emptyLine: "<empty-line/>"
            }
        }.joined()
        return try element("title", language: title.language, content: content)
    }

    mutating func epigraph(_ epigraph: FB2.Epigraph) throws -> String {
        let content =
            try epigraph.blocks.map { block in
                switch block {
                case let .paragraph(text): try formatted(text, as: .p)
                case let .poem(poem): try self.poem(poem)
                case let .citation(citation): try self.citation(citation)
                case .emptyLine: "<empty-line/>"
                }
            }.joined() + authors(epigraph.authors)
        return try element("epigraph", id: epigraph.id, content: content)
    }

    private mutating func authors(_ authors: [TextBlock]) throws -> String {
        try authors.map { try formatted($0, as: .textAuthor) }.joined()
    }

    private mutating func element(
        _ tag: String,
        id: String? = nil,
        language: String? = nil,
        content: String
    ) throws -> String {
        try registerIdentifier(id)
        let attributes = [MarkupAttribute.id.rawValue: id, MarkupAttribute.xmlLang.rawValue: language].compactMapValues { $0 }
        return try RichTextXML.element(tag, attributes: attributes, content: content)
    }
}

// Reserve authored anchors before a generated note, backlink or image needs an ID.
struct FB2ContentIdentifiers {
    private var structuralIDs: Set<String> = []
    private var text: [TextBlock] = []

    var ids: Set<String> { structuralIDs.union(NoteRegistry.identifiers(in: text)) }

    mutating func visit(_ body: FB2.Body) {
        visit(body.title)
        add(body.leadingImage?.id)
        for epigraph in body.epigraphs { visit(epigraph) }
        for section in body.sections { visit(section) }
    }

    mutating func visit(_ annotation: FB2.Annotation?) {
        guard let annotation else { return }
        add(annotation.id)
        visit(annotation.blocks)
    }

    private mutating func visit(_ section: FB2.Section) {
        add(section.id)
        visit(section.formattedTitle)
        add(section.leadingImage?.id)
        for epigraph in section.epigraphs { visit(epigraph) }
        visit(section.annotation)
        switch section.content {
        case let .sections(children):
            for child in children { visit(child) }
        case let .blocks(blocks): visit(blocks)
        }
    }

    private mutating func visit(_ blocks: [FB2.Section.Block]) {
        for block in blocks {
            switch block {
            case let .richParagraph(content, attributes):
                text.append(TextBlock(content: content, attributes: attributes))
            case let .imageReference(image): add(image.id)
            case let .subtitle(subtitle): text.append(subtitle)
            case let .poem(poem): visit(poem)
            case let .citation(citation): visit(citation)
            case let .table(table): visit(table)
            case .paragraph, .image, .emptyLine: break
            }
        }
    }

    private mutating func visit(_ poem: FB2.Poem) {
        add(poem.id)
        visit(poem.title)
        for epigraph in poem.epigraphs { visit(epigraph) }
        for part in poem.parts {
            switch part {
            case let .subtitle(subtitle): text.append(subtitle)
            case let .stanza(stanza):
                visit(stanza.title)
                if let subtitle = stanza.subtitle { text.append(subtitle) }
                text += stanza.verses
            }
        }
        text += poem.authors
    }

    private mutating func visit(_ epigraph: FB2.Epigraph) {
        add(epigraph.id)
        for block in epigraph.blocks {
            switch block {
            case let .paragraph(paragraph): text.append(paragraph)
            case let .poem(poem): visit(poem)
            case let .citation(citation): visit(citation)
            case .emptyLine: break
            }
        }
        text += epigraph.authors
    }

    private mutating func visit(_ citation: FB2.Citation) {
        add(citation.id)
        for block in citation.blocks {
            switch block {
            case let .paragraph(paragraph), let .subtitle(paragraph): text.append(paragraph)
            case let .poem(poem): visit(poem)
            case let .table(table): visit(table)
            case .emptyLine: break
            }
        }
        text += citation.authors
    }

    private mutating func visit(_ table: FB2.Table) {
        add(table.id)
        for row in table.rows { text += row.cells.map(\.text) }
    }

    private mutating func visit(_ title: FB2.BlockTitle?) {
        for line in title?.lines ?? [] {
            if case let .paragraph(paragraph) = line { text.append(paragraph) }
        }
    }

    private mutating func add(_ id: String?) {
        if let id { structuralIDs.insert(id) }
    }
}
