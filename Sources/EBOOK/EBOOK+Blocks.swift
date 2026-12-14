public import EBOOKCore

extension EBOOK.Element: BlockMarkup {
    package var linkTarget: String? {
        attributes[.href] ?? attributes[.xlinkHref] ?? linkedAttribute(MarkupAttribute.href.rawValue)
    }
    package func visitContent(text: (String) -> Void, element: (EBOOK.Element) -> Void) {
        for child in children {
            switch child {
            case let .element(value): element(value)
            case let .text(value): text(value)
            case .comment, .processingInstruction: break
            }
        }
    }
}

extension EBOOK.Document {
    /// Builds a standalone chapter. Adding it to a book resolves embedded resources.
    public init(
        id: String,
        title: String,
        path: String? = nil,
        language: String? = nil,
        readingOrder: EBOOK.ReadingOrder = .linear,
        includeTitleHeading: Bool = true,
        blocks: [BookBlock]
    ) throws {
        self.init(
            id: id,
            title: title,
            path: path,
            language: language,
            readingOrder: readingOrder,
            content: try BlockWriter.nodes(
                BookChapter(title: title, includeTitleHeading: includeTitleHeading, blocks: blocks).displayBlocks
            )
        )
        usesBodyTitle = true
    }

    /// A semantic projection of the current content, including nested sections and inline formatting.
    public var blocks: [BookBlock] { (root[child: .body] ?? root).bookBlocks() }

    /// Rebuilds the XHTML body from portable blocks. Original block attributes outside this model are discarded.
    public func replacingBlocks(_ blocks: [BookBlock]) throws -> Self {
        guard mediaType == .xhtml else { throw EBOOK.Failure.invalidDocument(id) }
        var copy = self
        copy.content = try BlockWriter.nodes(blocks)
        return copy
    }
}

extension EBOOK {
    public func addingChapter(
        id: String? = nil,
        title: String,
        path: String? = nil,
        language: String? = nil,
        readingOrder: EBOOK.ReadingOrder = .linear,
        includeTitleHeading: Bool = true,
        blocks: [BookBlock]
    ) throws -> Self {
        let id = id ?? nextChapterID(explicitPath: path)
        return try addingChapter(
            explicitPath: path,
            document:
                Document(
                    id: id,
                    title: title,
                    path: path,
                    language: language ?? metadata.language,
                    readingOrder: readingOrder,
                    includeTitleHeading: includeTitleHeading,
                    blocks: blocks
                )
        )
    }

    /// Authors a chapter using expressions, loops and conditionals.
    public func addingChapter(
        id: String? = nil,
        title: String,
        path: String? = nil,
        language: String? = nil,
        readingOrder: EBOOK.ReadingOrder = .linear,
        includeTitleHeading: Bool = true,
        @BookBlockBuilder blocks: () -> [BookBlock]
    ) throws -> Self {
        try addingChapter(
            id: id,
            title: title,
            path: path,
            language: language,
            readingOrder: readingOrder,
            includeTitleHeading: includeTitleHeading,
            blocks: blocks()
        )
    }
}

extension EBOOK.Builder {
    /// Authors a chapter using expressions, loops and conditionals.
    @discardableResult
    public func addChapter(
        id: String? = nil,
        title: String,
        path: String? = nil,
        language: String? = nil,
        readingOrder: EBOOK.ReadingOrder = .linear,
        includeTitleHeading: Bool = true,
        @BookBlockBuilder blocks: () -> [BookBlock]
    ) throws -> Self {
        try addChapter(
            id: id,
            title: title,
            path: path,
            language: language,
            readingOrder: readingOrder,
            includeTitleHeading: includeTitleHeading,
            blocks: blocks()
        )
    }
}

enum BlockWriter {
    typealias Node = EBOOK.Node
    typealias Element = EBOOK.Element

    static func nodes(_ blocks: [BookBlock]) throws -> [Node] {
        try blocks.map { .element(try element($0)) }
    }

    static func inline(_ content: [RichText], insideLink: Bool = false) throws -> [Node] {
        try content.map { item in
            switch item {
            case let .text(value): return .text(value)
            case let .noteReference(reference):
                guard !insideLink else { throw RichTextError.nestedLink }
                return .note(reference)
            case let .element(value):
                let tag: MarkupTag
                var attributes = value.attributes
                switch value.kind {
                case .bold: tag = .strong
                case .italic: tag = .em
                case .underline: tag = .u
                case .strikethrough: tag = .s
                case .subscriptText: tag = .sub
                case .superscript: tag = .sup
                case .span: tag = .span
                case .code: tag = .code
                case .lineBreak: tag = .br
                case .image:
                    tag = .img
                    try RichTextXML.requireAttribute(.src, in: attributes, tag: tag.rawValue)
                case .link:
                    guard !insideLink else { throw RichTextError.nestedLink }
                    tag = .a
                    try RichTextXML.requireAttribute(.href, in: attributes, tag: tag.rawValue)
                    if let role = value.linkRole {
                        attributes[.epubType] = role == .noteReference ? "noteref" : "backlink"
                    }
                case let .other(name):
                    guard PublicationXML.isQualifiedName(name) else { throw RichTextError.invalidElementName(name) }
                    tag = MarkupTag(rawValue: name)
                }
                if (tag == .img || tag == .br) && !value.children.isEmpty {
                    throw RichTextError.unexpectedChildren(tag.rawValue)
                }
                return .element(
                    Element(
                        tag,
                        attributes: attributes,
                        children: try inline(value.children, insideLink: insideLink || tag == .a)
                    )
                )
            }
        }
    }

    private static func element(_ block: BookBlock) throws -> Element {
        switch block {
        case let .attributed(inner, attrs):
            var node = try element(inner)
            let classes = attrs["class"]
            node.attributes.merge(attrs) { original, _ in original }
            if let classes { node = node.class(classes) }
            return node
        case let .paragraph(content): return Element(.p, children: try inline(content))
        case let .heading(level, content):
            guard (1...6).contains(level) else { throw RichTextError.invalidHeadingLevel(level) }
            return Element("h\(level)", children: try inline(content))
        case let .embeddedImage(data, mediaType, alt, attributes):
            return Element(asset: .image, data: data, mediaType: mediaType, label: alt, attributes: attributes)
        case let .audio(data, type, label): return Element(asset: .audio, data: data, mediaType: type, label: label)
        case let .video(data, type, label): return Element(asset: .video, data: data, mediaType: type, label: label)
        case let .attachment(data, type, label):
            return Element(asset: .attachment, data: data, mediaType: type, label: label)
        case let .attributedImage(source, alt, attributes):
            var image = try element(.image(source: source, alternativeText: alt))
            image.attributes.merge(attributes) { original, _ in original }
            return image
        case let .image(source, alt):
            guard !source.isEmpty else {
                throw RichTextError.missingAttribute(
                    element: MarkupTag.img.rawValue,
                    name: MarkupAttribute.src.rawValue
                )
            }
            return Element(.img, attributes: [.src: source, .alt: alt])
        case let .quote(content): return Element(.blockquote, children: try nodes(content))
        case let .section(id, content):
            var section = Element(.section, children: try nodes(content))
            section.attributes[.id] = id
            return section
        case let .list(ordered, items, start):
            var list = Element(
                ordered ? .ol : .ul,
                children: try items.map { .element(Element(.li, children: try nodes($0))) }
            )
            if ordered && start != 1 { list.attributes[.start] = String(start) }
            return list
        case let .table(rows, caption):
            var table = Element(.table)
            if !caption.isEmpty { table.children.append(.element(Element(.caption, children: try inline(caption)))) }
            for row in rows {
                let cells = try row.map { cell in
                    Node.element(
                        Element(
                            cell.isHeader ? .th : .td,
                            attributes: cell.attributes,
                            children: try inline(cell.content)
                        )
                    )
                }
                table.children.append(.element(Element(.tr, children: cells)))
            }
            return table
        case let .poem(stanzas, title, authors):
            var poem = Element(.div, attributes: [.class: MarkupTag.poem.rawValue])
            if !title.isEmpty {
                let heading = Element(.h2, children: try inline(title))
                poem.children.append(.element(Element(.header, children: [.element(heading)])))
            }
            for stanza in stanzas {
                var group = Element(.div, attributes: [.class: MarkupTag.stanza.rawValue])
                for line in stanza {
                    var verse = Element(.div, attributes: line.attributes, children: try inline(line.content))
                    verse.attributes[.class] = "verse"
                    group.children.append(.element(verse))
                }
                poem.children.append(.element(group))
            }
            for author in authors {
                var node = Element(.p, attributes: author.attributes, children: try inline(author.content))
                node.attributes[.class] = MarkupTag.textAuthor.rawValue
                poem.children.append(.element(node))
            }
            return poem
        case let .code(value): return Element(.pre, children: [.element(Element(.code, text: value))])
        case .separator: return Element(.hr)
        }
    }
}
