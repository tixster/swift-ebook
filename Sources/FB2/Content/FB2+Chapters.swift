public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension FB2 {
    /// Builds a native FictionBook with one main-body section per chapter.
    public init(title: String, language: LanguageTag, authors: [Author], chapters: [BookChapter]) throws {
        try self.init(title: title, language: language.rawValue, authors: authors, chapters: chapters)
    }

    public init(title: String, language: String, authors: [Author], chapters: [BookChapter]) throws {
        let builder = Builder(title: title, language: language, authors: authors)
        for chapter in BookChapter.assigningIDs(chapters) { try builder.addChapter(chapter) }
        self = try builder.build()
    }

    public func addingChapter(
        id: String? = nil,
        title: String,
        includeTitleHeading: Bool = true,
        @BookBlockBuilder blocks: () -> [BookBlock]
    ) throws -> Self {
        try addingChapter(id: id, title: title, includeTitleHeading: includeTitleHeading, blocks: blocks())
    }

    public func addingChapter(
        id: String? = nil,
        title: String,
        includeTitleHeading: Bool = true,
        blocks: [BookBlock]
    ) throws -> Self {
        try addingChapter(.init(id: id, title: title, includeTitleHeading: includeTitleHeading, blocks: blocks))
    }

    /// Appends a chapter to a copy, resolving images, attachments and notes.
    public func addingChapter(_ chapter: BookChapter) throws -> Self {
        try withAssets { assets, editor in
            let section = try Self.section(chapter, assets: assets)
            try editor.install(assets)
            try editor.insertSection(section)
        }
    }

    /// Registers the cover and updates the native cover references.
    public func settingCover(
        data: Data,
        mediaType: PublicationMediaType? = nil,
        attributes: [String: String] = [:]
    ) throws -> Self {
        try withAssets { assets, editor in
            let reference = try Self.cover(data, mediaType, attributes, assets)
            try editor.install(assets)
            try editor.editMetadata { $0.titleInfo?.coverImages = [reference] }
        }
    }

    /// Appends an illustration to an existing chapter. The book supplies the image reference.
    public func addingIllustration(
        data: Data,
        mediaType: PublicationMediaType? = nil,
        to chapterID: String,
        alternativeText: String = "",
        attributes: [String: String] = [:]
    ) throws -> Self {
        try withAssets { assets, editor in
            let file = try assets.register(data, type: mediaType, kind: .image, prefix: "\(chapterID)-image")
            try editor.install(assets)
            let alt = alternativeText.isEmpty ? attributes["alt"] ?? "" : alternativeText
            try editor.appendImage(Self.imageParagraph(fragmentHref(file.id), alt, attributes), in: chapterID)
        }
    }

    /// Embeds a local resource without inserting a link. Identical bytes of the same type share a resource.
    public func addingResource(data: Data, mediaType: PublicationMediaType? = nil) throws -> Self {
        try withAssets { assets, editor in
            _ = try assets.register(data, type: mediaType)
            try editor.install(assets)
        }
    }

    /// Adds a publication-wide stylesheet.
    public func addingStylesheet(_ css: String) throws -> Self {
        try edit { try $0.installCSS(css) }
    }

    /// Embeds a font and creates a stylesheet declaring the requested family.
    public func addingFont(data: Data, mediaType: PublicationMediaType? = nil, family: String) throws -> Self {
        try withAssets { assets, editor in
            let css = try assets.fontCSS(data, type: mediaType, family: family, binary: true)
            try editor.install(assets)
            try editor.installCSS(css)
        }
    }

    private func withAssets(_ changes: (BookAssets, Editor) throws -> Void) throws -> Self {
        let assets = BookAssets()
        for item in resources {
            assets.include(item.id, path: item.id, type: item.publicationMediaType) { try resourceData(id: item.id) }
        }
        return try edit { editor in
            editor.reserveIDs(in: assets)
            try changes(assets, editor)
        }
    }

    fileprivate static func cover(
        _ data: Data,
        _ type: PublicationMediaType?,
        _ attributes: [String: String],
        _ assets: BookAssets
    ) throws -> ImageReference {
        let item = try assets.register(data, type: type, kind: .image, prefix: "cover")
        return .init(
            href: fragmentHref(item.id),
            alternativeText: attributes["alt"],
            linkType: attributes["xlink:type"]
        )
    }

    fileprivate static func section(_ chapter: BookChapter, assets: BookAssets) throws -> Section {
        let id = chapter.id ?? assets.nextChapterID()
        var blocks = try assets.resolve(chapter.displayBlocks, id: id, binary: true)
        var title: String?
        var formattedTitle: BlockTitle?
        if case let .heading(level, text) = blocks.first?.baseBlock {
            guard (1...6).contains(level) else { throw RichTextError.invalidHeadingLevel(level) }
            title = blocks.first?.plainText
            formattedTitle = BlockTitle([
                .paragraph(.init(content: text, attributes: blocks.first?.fb2Attributes ?? [:]))
            ])
            blocks.removeFirst()
        }
        return Section(id: id, title: title, content: try sectionContent(blocks), formattedTitle: formattedTitle)
    }

    private static func sectionContent(_ blocks: [BookBlock]) throws -> Section.Content {
        var sections: [Section] = []
        var prose: [Section.Block] = []
        func flush() {
            if prose.isEmpty { return }
            sections.append(.init(blocks: prose))
            prose = []
        }
        for block in blocks {
            if case let .section(anchor, children) = block.baseBlock {
                flush()
                sections.append(
                    Section(id: anchor ?? block.blockAttributes["id"], content: try sectionContent(children))
                )
            } else {
                prose += try nativeBlocks(block)
            }
        }
        if sections.isEmpty { return .blocks(prose.isEmpty ? [.emptyLine] : prose) }
        flush()
        return .sections(sections)
    }

    private static func nativeBlocks(_ block: BookBlock) throws -> [Section.Block] {
        switch block {
        case .attributed:
            var parts = try nativeBlocks(block.baseBlock)
            switch parts.first {
            case let .richParagraph(text, attrs):
                parts[0] = .richParagraph(
                    text,
                    attributes: attrs.merging(block.fb2Attributes) { original, _ in original }
                )
            case let .subtitle(line):
                let attrs = line.attributes.merging(block.fb2Attributes) { original, _ in original }
                parts[0] = .subtitle(.init(content: line.content, attributes: attrs))
            default: break
            }
            return parts
        case let .paragraph(text): return [.richParagraph(text)]
        case let .heading(level, text):
            guard (1...6).contains(level) else { throw RichTextError.invalidHeadingLevel(level) }
            return [.subtitle(.init(content: text))]
        case let .image(source, alt): return [imageParagraph(source, alt, [:])]
        case let .attributedImage(source, alt, attrs): return [imageParagraph(source, alt, attrs)]
        case .separator:
            return [.richParagraph([.text(BookBlock.fallbackRule)], attributes: ["style": "text-align: center"])]
        case let .code(value): return [.richParagraph([.element(.init(.code, children: [.text(value)]))])]
        case let .section(_, children): return try children.flatMap(nativeBlocks)
        case let .quote(children):
            let parts = try children.flatMap(nativeBlocks).flatMap { part -> [Citation.Block] in
                switch part {
                case let .richParagraph(text, attrs): return [.paragraph(.init(content: text, attributes: attrs))]
                case let .subtitle(line): return [.subtitle(line)]
                case let .table(table): return [.table(table)]
                case let .poem(poem): return [.poem(poem)]
                case let .citation(citation): return citation.blocks
                case let .paragraph(value): return [.paragraph(.init(content: [.text(value)]))]
                case .emptyLine: return [.emptyLine]
                case let .imageReference(reference):
                    return [.paragraph(.init(content: [.element(.init(.image, attributes: ["src": reference.href]))]))]
                case .image: throw CreationError.invalidMetadata("unresolved image")
                }
            }
            return [.citation(.init(blocks: parts))]
        case let .list(ordered, items, start):
            var result: [Section.Block] = []
            for (index, item) in items.enumerated() {
                let marker = ordered ? "\(start.addingReportingOverflow(index).partialValue). " : "• "
                var parts = try item.flatMap(nativeBlocks)
                if case let .richParagraph(text, attrs) = parts.first {
                    parts[0] = .richParagraph([.text(marker)] + text, attributes: attrs)
                } else {
                    parts.insert(.paragraph(marker), at: 0)
                }
                result += parts
            }
            return result
        case let .table(rows, caption):
            let table = Table(
                rows: rows.map { row in
                    .init(
                        cells: row.map {
                            .init(
                                $0.isHeader ? .header : .data,
                                text: .init(content: $0.content, attributes: $0.attributes)
                            )
                        }
                    )
                }
            )
            return caption.isEmpty ? [.table(table)] : [.richParagraph(caption), .table(table)]
        case let .poem(stanzas, title, authors):
            let heading: BlockTitle? = title.isEmpty ? nil : .init([.paragraph(.init(content: title))])
            return [.poem(.init(parts: stanzas.map { .stanza(.init(verses: $0)) }, title: heading, authors: authors))]
        case .embeddedImage, .audio, .video, .attachment: throw CreationError.invalidMetadata("unresolved asset")
        }
    }

    private static func imageParagraph(_ source: String, _ alt: String, _ attrs: [String: String]) -> Section.Block {
        var attributes = ["src": source, "alt": alt]
        attributes["xlink:type"] = attrs["xlink:type"]
        attributes["title"] = attrs["title"]
        let paragraph = attrs.filter { $0.key == "id" || $0.key == "xml:lang" }
        return .richParagraph([.element(.init(.image, attributes: attributes))], attributes: paragraph)
    }
}

extension FB2.Builder {
    private func registry() -> BookAssets {
        let assets = BookAssets()
        var ids = FB2ContentIdentifiers()
        ids.visit(body)
        if let notesBody { ids.visit(notesBody) }
        for id in ids.ids { assets.reserve(id) }
        for item in attachments {
            assets.include(item.id, path: item.id, type: item.publicationMediaType) { item.data }
        }
        return assets
    }

    private func install(_ assets: BookAssets) {
        for file in assets.additions { attachments.append(.init(id: file.id, mediaType: file.type, data: file.data)) }
    }

    @discardableResult public func addChapter(
        id: String? = nil,
        title: String,
        includeTitleHeading: Bool = true,
        @BookBlockBuilder blocks: () -> [BookBlock]
    ) throws -> Self {
        try addChapter(id: id, title: title, includeTitleHeading: includeTitleHeading, blocks: blocks())
    }

    @discardableResult public func addChapter(
        id: String? = nil,
        title: String,
        includeTitleHeading: Bool = true,
        blocks: [BookBlock]
    ) throws -> Self {
        try addChapter(.init(id: id, title: title, includeTitleHeading: includeTitleHeading, blocks: blocks))
    }

    @discardableResult public func addChapter(_ chapter: BookChapter) throws -> Self {
        let assets = registry()
        let section = try FB2.section(chapter, assets: assets)
        install(assets)
        return addSection(section)
    }

    @discardableResult public func addIllustration(
        data: Data,
        mediaType: PublicationMediaType? = nil,
        to chapterID: String,
        alternativeText: String = "",
        attributes: [String: String] = [:]
    ) throws -> Self {
        guard let index = body.sections.firstIndex(where: { $0.id == chapterID }) else {
            throw BookAssetError.invalidChapter(chapterID)
        }
        let assets = registry()
        let file = try assets.register(data, type: mediaType, kind: .image, prefix: "\(chapterID)-image")
        let alt = alternativeText.isEmpty ? attributes["alt"] ?? "" : alternativeText
        let image = FB2.imageParagraph(fragmentHref(file.id), alt, attributes)
        let old = body.sections[index]
        let content: FB2.Section.Content
        switch old.content {
        case let .blocks(blocks): content = .blocks(blocks + [image])
        case let .sections(children): content = .sections(children + [.init(blocks: [image])])
        }
        body.sections[index] = .init(
            id: old.id,
            title: old.title,
            content: content,
            formattedTitle: old.formattedTitle,
            language: old.language,
            epigraphs: old.epigraphs,
            leadingImage: old.leadingImage,
            annotation: old.annotation
        )
        install(assets)
        return self
    }

    @discardableResult public func setCover(
        data: Data,
        mediaType: PublicationMediaType? = nil,
        attributes: [String: String] = [:]
    ) throws -> Self {
        let assets = registry()
        let reference = try FB2.cover(data, mediaType, attributes, assets)
        install(assets)
        cover = nil
        description.titleInfo?.coverImages = [reference]
        return self
    }

    @discardableResult public func addResource(data: Data, mediaType: PublicationMediaType? = nil) throws -> Self {
        let assets = registry()
        _ = try assets.register(data, type: mediaType)
        install(assets)
        return self
    }

    @discardableResult public func addStylesheet(_ css: String) -> Self {
        if !stylesheets.contains(.css(css)) { stylesheets.append(.css(css)) }
        return self
    }

    @discardableResult public func addFont(
        data: Data,
        mediaType: PublicationMediaType? = nil,
        family: String
    ) throws -> Self {
        let assets = registry()
        let css = try assets.fontCSS(data, type: mediaType, family: family, binary: true)
        install(assets)
        return addStylesheet(css)
    }
}
