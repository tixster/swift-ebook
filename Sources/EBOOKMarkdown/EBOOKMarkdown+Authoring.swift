public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EBOOKMarkdown {
    public init(data: Data, fallbackTitle: String = "Book") throws {
        guard let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        self.init(parsing: text, fallbackTitle: fallbackTitle)
    }

    public init(contentsOf url: URL) throws {
        if try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeDirectory {
            try self.init(directory: url)
        } else {
            try self.init(files: [url])
        }
    }

    public func data() -> Data { Data(markdown().utf8) }
    public func write(to url: URL) throws { try data().write(to: url, options: .atomic) }

    public init(metadata: PublicationMetadata, chapters: [BookChapter]) throws {
        self.init()
        self.metadata = metadata
        for chapter in BookChapter.assigningIDs(chapters) { try append(Chapter(chapter)) }
    }

    public init(title: String, language: LanguageTag, authors: [String] = [], chapters: [BookChapter]) throws {
        try self.init(metadata: .init(title: title, authors: authors, language: language), chapters: chapters)
    }

    private mutating func append(_ chapter: Chapter) throws {
        if let id = chapter.id, !PublicationXML.isNCName(id) || chapters.contains(where: { $0.id == id }) {
            throw BookAssetError.invalidChapter(id)
        }
        chapters.append(chapter)
    }

    public func addingChapter(_ chapter: Chapter) throws -> Self {
        var copy = self
        try copy.append(chapter)
        return copy
    }

    public func addingChapter(_ chapter: BookChapter) throws -> Self {
        try addingChapter(Chapter(chapter))
    }

    public func addingChapter(id: String? = nil, title: String, markdown: String) throws -> Self {
        try addingChapter(Chapter(id: id, title: title, markdown: markdown))
    }

    public func addingChapter(
        id: String? = nil,
        title: String,
        includeTitleHeading: Bool = true,
        blocks: [BookBlock]
    ) throws -> Self {
        try addingChapter(BookChapter(id: id, title: title, includeTitleHeading: includeTitleHeading, blocks: blocks))
    }

    public func addingChapter(
        id: String? = nil,
        title: String,
        includeTitleHeading: Bool = true,
        @BookBlockBuilder blocks: () -> [BookBlock]
    ) throws -> Self {
        try addingChapter(id: id, title: title, includeTitleHeading: includeTitleHeading, blocks: blocks())
    }

    public func addingIllustration(
        data: Data,
        mediaType: PublicationMediaType? = nil,
        to chapterID: String,
        alternativeText: String = "",
        attributes: [String: String] = [:]
    ) throws -> Self {
        guard let index = chapters.firstIndex(where: { $0.id == chapterID }) else {
            throw BookAssetError.invalidChapter(chapterID)
        }
        var copy = self
        copy.chapters[index].content.append(
            try Node(
                .image(
                    data: data,
                    mediaType: mediaType,
                    alternativeText: alternativeText,
                    attributes: attributes
                )
            )
        )
        return copy
    }

    public func settingCover(
        data: Data,
        mediaType: PublicationMediaType? = nil,
        attributes: [String: String] = [:]
    ) throws -> Self {
        guard let detected = PublicationMediaType.detect(from: data), detected.isImage,
            mediaType == nil || mediaType == detected
        else { throw BookAssetError.invalidResource("cover") }
        var copy = self
        copy.coverPath = nil
        copy.coverData = data
        copy.coverAttributes = attributes
        return copy
    }

    public final class Builder {
        private var book: EBOOKMarkdown
        public init(editing book: EBOOKMarkdown = .init()) { self.book = book }
        public convenience init(metadata: PublicationMetadata) {
            self.init()
            book.metadata = metadata
        }
        public convenience init(title: String, authors: [String] = [], language: LanguageTag = "und") {
            self.init(metadata: .init(title: title, authors: authors, language: language))
        }

        @discardableResult public func addChapter(_ chapter: Chapter) throws -> Self {
            try book.append(chapter)
            return self
        }
        @discardableResult public func addChapter(_ chapter: BookChapter) throws -> Self {
            try addChapter(Chapter(chapter))
        }
        @discardableResult public func addChapter(id: String? = nil, title: String, markdown: String) throws -> Self {
            try addChapter(Chapter(id: id, title: title, markdown: markdown))
        }
        @discardableResult public func addChapter(
            id: String? = nil,
            title: String,
            includeTitleHeading: Bool = true,
            blocks: [BookBlock]
        ) throws -> Self {
            try addChapter(BookChapter(id: id, title: title, includeTitleHeading: includeTitleHeading, blocks: blocks))
        }
        @discardableResult public func addChapter(
            id: String? = nil,
            title: String,
            includeTitleHeading: Bool = true,
            @BookBlockBuilder blocks: () -> [BookBlock]
        ) throws -> Self {
            try addChapter(id: id, title: title, includeTitleHeading: includeTitleHeading, blocks: blocks())
        }
        @discardableResult public func addIllustration(
            data: Data,
            mediaType: PublicationMediaType? = nil,
            to chapterID: String,
            alternativeText: String = "",
            attributes: [String: String] = [:]
        ) throws -> Self {
            book = try book.addingIllustration(
                data: data,
                mediaType: mediaType,
                to: chapterID,
                alternativeText: alternativeText,
                attributes: attributes
            )
            return self
        }

        @discardableResult public func setCover(
            data: Data,
            mediaType: PublicationMediaType? = nil,
            attributes: [String: String] = [:]
        ) throws -> Self {
            book = try book.settingCover(data: data, mediaType: mediaType, attributes: attributes)
            return self
        }

        public func build() -> EBOOKMarkdown { book }
    }
}

extension EBOOKMarkdown.Chapter {
    public init(id: String? = nil, title: String, markdown: String) {
        let parsed = EBOOKMarkdown(parsing: markdown)
        self.init(title: title, content: parsed.chapters.flatMap(\.content))
        self.id = id
        insertTitleIfNeeded()
    }

    private mutating func insertTitleIfNeeded() {
        if includeTitleHeading, !title.isEmpty, content.first?.element?.name != "h1" {
            content.insert(.element(.init("h1", text: title)), at: 0)
        }
    }

    public init(_ chapter: BookChapter) throws {
        self.init(title: chapter.title, content: try chapter.blocks.map(EBOOKMarkdown.Node.init))
        id = chapter.id
        includeTitleHeading = chapter.includeTitleHeading
        insertTitleIfNeeded()
    }
}

extension EBOOKMarkdown.Node {
    private static func inline(_ content: [RichText]) throws -> [Self] {
        try content.map { item in
            switch item {
            case let .text(text): return .text(text)
            case let .noteReference(reference): throw NoteError.requiresBookContext(reference.note.id)
            case let .element(element):
                let name: String
                switch element.kind {
                case .bold: name = "strong"
                case .italic: name = "em"
                case .link: name = "a"
                case .strikethrough: name = "del"
                case .lineBreak: name = "br"
                case .code: name = "code"
                case .image: name = "img"
                case .subscriptText: name = "sub"
                case .superscript: name = "sup"
                case .underline: name = "u"
                case .span: name = "span"
                case let .other(tag): name = tag
                }
                return .element(.init(name, attributes: element.attributes, children: try inline(element.children)))
            }
        }
    }

    fileprivate init(_ block: BookBlock) throws {
        func nodes(_ blocks: [BookBlock]) throws -> [Self] { try blocks.map(Self.init) }
        let value: EBOOKMarkdown.Element
        switch block {
        case let .attributed(inner, attributes):
            let node = try Self(inner)
            guard case var .element(element) = node else {
                self = node
                return
            }
            element.attributes.merge(attributes) { original, _ in original }
            value = element
        case let .heading(level, content):
            guard (1...6).contains(level) else { throw RichTextError.invalidHeadingLevel(level) }
            value = .init("h\(level)", children: try Self.inline(content))
        case let .paragraph(content): value = .init("p", children: try Self.inline(content))
        case let .quote(blocks): value = .init("blockquote", children: try nodes(blocks))
        case let .section(id, blocks):
            value = .init("section", attributes: id.map { ["id": $0] } ?? [:], children: try nodes(blocks))
        case let .list(ordered, items, start):
            value = .init(
                ordered ? "ol" : "ul",
                attributes: ordered ? ["start": String(start)] : [:],
                children: try items.map { .element(.init("li", children: try nodes($0))) }
            )
        case let .table(rows, caption):
            let body: [Self] = try rows.map { row in
                .element(
                    .init(
                        "tr",
                        children: try row.map {
                            .element(
                                .init(
                                    $0.isHeader ? "th" : "td",
                                    attributes: $0.attributes,
                                    children: try Self.inline($0.content)
                                )
                            )
                        }
                    )
                )
            }
            let table = EBOOKMarkdown.Element("table", children: body)
            value =
                caption.isEmpty
                ? table
                : .init("div", children: [.element(.init("p", children: try Self.inline(caption))), .element(table)])
        case let .poem(stanzas, title, authors):
            var lines: [Self] = []
            if !title.isEmpty { lines.append(.element(.init("h2", children: try Self.inline(title)))) }
            for stanza in stanzas {
                var verse: [Self] = []
                for line in stanza {
                    if !verse.isEmpty { verse.append(.element(.init("br"))) }
                    verse += try Self.inline(line.content)
                }
                lines.append(.element(.init("p", children: verse)))
            }
            for author in authors { lines.append(.element(.init("p", children: try Self.inline(author.content)))) }
            value = .init("div", children: lines)
        case let .code(text): value = .init("pre", children: [.element(.init("code", text: text))])
        case .separator: value = .init("hr")
        case let .embeddedImage(data, supplied, alt, attributes):
            guard let type = supplied ?? PublicationMediaType.detect(from: data), type.isImage, !data.isEmpty else {
                throw BookAssetError.invalidResource("image")
            }
            let src = "data:\(type.rawValue);base64," + data.base64EncodedString()
            try self.init(.attributedImage(source: src, alternativeText: alt, attributes: attributes))
            return
        case let .image(source, alt):
            try self.init(.attributedImage(source: source, alternativeText: alt, attributes: [:]))
            return
        case let .attributedImage(source, alt, attrs):
            guard !source.isEmpty else { throw BookAssetError.invalidResource("image") }
            var attributes = attrs
            attributes["src"] = source
            attributes["alt"] = alt
            value = .init("p", children: [.element(.init("img", attributes: attributes))])
        case .audio, .video, .attachment: throw BookAssetError.invalidResource("Unsupported Markdown attachment")
        }
        self = .element(value)
    }
}
