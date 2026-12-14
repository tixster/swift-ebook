public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EPUB {
    /// Builds a native publication from portable chapters, preserving chapter order.
    public init(
        version: Version = .epub3,
        title: String,
        language: LanguageTag,
        authors: [String] = [],
        chapters: [BookChapter],
        pathLayout: PathLayout = .init()
    ) throws {
        try self.init(
            version: version,
            title: title,
            language: language.rawValue,
            authors: authors,
            chapters: chapters,
            pathLayout: pathLayout
        )
    }

    public init(
        version: Version = .epub3,
        title: String,
        language: String,
        authors: [String] = [],
        chapters: [BookChapter],
        pathLayout: PathLayout = .init()
    ) throws {
        let builder = Builder(
            title: title,
            language: language,
            authors: authors,
            version: version,
            pathLayout: pathLayout
        )
        for chapter in BookChapter.assigningIDs(
            chapters,
            path: { pathLayout.path(pathLayout.chapters, XHTMLContentDocument.path(for: $0)) }
        ) {
            try builder.addChapter(chapter)
        }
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
        try edit { editor in
            let assets = editor.registry(for: self)
            let document = try Self.content(chapter, assets: assets, version: version)
            try editor.install(assets)
            let styles = resources.filter { automaticStyleIDs.contains($0.id) }.map(\.href)
            try editor.insertChapter(document, stylesheets: styles)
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
        try edit { editor in
            let assets = editor.registry(for: self)
            let file = try assets.register(
                data,
                type: mediaType,
                kind: .image,
                prefix: "\(chapterID)-image",
                label: alternativeText
            )
            try editor.install(assets)
            try editor.appendImage(file, in: chapterID, alt: alternativeText, attributes: attributes, book: self)
        }
    }

    /// Embeds a local resource without inserting a link. Identical bytes of the same type share a resource.
    public func addingResource(data: Data, mediaType: PublicationMediaType? = nil) throws -> Self {
        try edit { editor in
            let assets = editor.registry(for: self)
            _ = try assets.register(data, type: mediaType)
            try editor.install(assets)
        }
    }

    /// Registers the cover and updates the native cover references.
    public func settingCover(
        data: Data,
        mediaType: PublicationMediaType? = nil,
        attributes: [String: String] = [:]
    ) throws -> Self {
        try edit { editor in
            let assets = editor.registry(for: self)
            let file = try assets.register(data, type: mediaType, kind: .image, prefix: "cover")
            try editor.install(assets)
            try editor.designateCover(file, attributes: attributes, book: self)
        }
    }

    /// Links CSS to one chapter or to all reading chapters.
    public func addingStylesheet(_ css: String, to chapterID: String? = nil) throws -> Self {
        try installingStyle(to: chapterID) { _ in css }
    }

    /// Embeds a font and creates a stylesheet declaring the requested family.
    public func addingFont(
        data: Data,
        mediaType: PublicationMediaType? = nil,
        family: String,
        to chapterID: String? = nil
    ) throws -> Self {
        try installingStyle(to: chapterID) { try $0.fontCSS(data, type: mediaType, family: family) }
    }

    private func installingStyle(to chapterID: String?, css: (BookAssets) throws -> String) throws -> Self {
        var ids = automaticStyleIDs
        var result = try edit { editor in
            let assets = editor.registry(for: self)
            let style = try assets.register(Data(css(assets).utf8), type: .css)
            try editor.install(assets)
            let targets = chapterID.map { [$0] } ?? xhtmlReadingOrder.map(\.resourceID)
            for id in targets { try editor.linkStyle(style, in: id, book: self) }
            if chapterID == nil && !ids.contains(style.id) { ids.append(style.id) }
        }
        result.automaticStyleIDs = ids
        return result
    }

    fileprivate static func content(
        _ input: BookChapter,
        assets: BookAssets,
        version: Version
    ) throws -> XHTMLContentDocument {
        let id = input.id ?? assets.nextChapterID(path: assets.defaultEPUBPath)
        var document = XHTMLContentDocument(id: id, title: input.title, contentBlocks: [])
        let blocks = try assets.resolve(input.displayBlocks, id: id, binary: false, players: version == .epub3)
        document.portableContent = try blocks.map { try xhtml($0, version: version) }
        return document
    }

    private static func xhtml(_ block: BookBlock, version: Version) throws -> RichText {
        func tag(_ name: String, _ children: [RichText], _ attrs: [String: String] = [:]) -> RichText {
            .element(.init(.other(name), children: children, attributes: attrs))
        }
        func nodes(_ blocks: [BookBlock]) throws -> [RichText] {
            try blocks.map { try xhtml($0, version: version) }
        }
        func image(_ src: String, _ alt: String, _ attrs: [String: String]) -> RichText {
            var attrs = attrs
            attrs["src"] = src
            attrs["alt"] = alt
            return tag("p", [.element(.init(.image, attributes: attrs))])
        }
        switch block {
        case let .attributed(inner, attrs):
            let value = try xhtml(inner, version: version)
            guard case let .element(node) = value else { return value }
            return .element(
                .init(
                    node.kind,
                    children: node.children,
                    attributes: node.attributes.merging(attrs) { original, _ in original },
                    linkRole: node.linkRole
                )
            )
        case let .paragraph(text): return tag("p", text)
        case let .heading(level, text):
            guard (1...6).contains(level) else { throw RichTextError.invalidHeadingLevel(level) }
            return tag("h\(level)", text)
        case let .image(source, alt): return image(source, alt, [:])
        case let .attributedImage(source, alt, attrs): return image(source, alt, attrs)
        case let .section(id, children):
            return tag(version == .epub3 ? "section" : "div", try nodes(children), id.map { ["id": $0] } ?? [:])
        case let .quote(children): return tag("blockquote", try nodes(children))
        case let .list(ordered, items, start):
            return tag(
                ordered ? "ol" : "ul",
                try items.map { tag("li", try nodes($0)) },
                ordered && start != 1 ? ["start": String(start)] : [:]
            )
        case let .table(rows, caption):
            let cells = rows.map { row in
                tag("tr", row.map { tag($0.isHeader ? "th" : "td", $0.content, $0.attributes) })
            }
            return tag("table", (caption.isEmpty ? [] : [tag("caption", caption)]) + cells)
        case let .poem(stanzas, title, authors):
            let groups = stanzas.map { stanza in
                tag("div", stanza.map { tag("p", $0.content, $0.attributes) }, ["class": "stanza"])
            }
            let heading = title.isEmpty ? [] : [tag("h2", title)]
            return tag("div", heading + groups + authors.map { tag("p", $0.content, $0.attributes) }, ["class": "poem"])
        case let .code(value): return tag("pre", [tag("code", [.text(value)])])
        case .separator: return tag("hr", [])
        case .embeddedImage, .audio, .video, .attachment: throw BookAssetError.invalidResource("unresolved asset")
        }
    }
}

extension EPUB.Builder {
    func registry(includingChapters: Bool = true) -> BookAssets {
        let registry = BookAssets(layout: pathLayout)
        for document in contentDocuments where includingChapters { registry.reserve(document.id, path: document.path) }
        for item in assets {
            switch item.source {
            case let .file(path, bytes): registry.include(item.id, path: path, type: item.mediaType) { bytes }
            case .remote: registry.reserve(item.id)
            }
        }
        if let cover, cover.registeredID == nil { registry.reserve("cover-image", path: cover.path) }
        for overlay in mediaOverlays { registry.reserve(overlay.id) }
        for id in EPUBMetadataMarkup.identifiers(in: additionalMetadata) { registry.reserve(id) }
        for id in contributors.compactMap(\.id) + collections.compactMap(\.id) { registry.reserve(id) }
        return registry
    }

    private func install(_ registry: BookAssets) {
        for file in registry.additions {
            assets.append(.init(id: file.id, mediaType: file.type, source: .file(path: file.path, data: file.data)))
        }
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
        let registry = registry()
        let document = try EPUB.content(chapter, assets: registry, version: version)
        install(registry)
        return addContentDocument(document)
    }

    @discardableResult public func addIllustration(
        data: Data,
        mediaType: PublicationMediaType? = nil,
        to chapterID: String,
        alternativeText: String = "",
        attributes: [String: String] = [:]
    ) throws -> Self {
        guard let index = contentDocuments.firstIndex(where: { $0.id == chapterID }) else {
            throw BookAssetError.invalidChapter(chapterID)
        }
        let assets = registry()
        let input = BookChapter(
            id: chapterID,
            title: contentDocuments[index].title,
            includeTitleHeading: false,
            blocks: [
                .image(data: data, mediaType: mediaType, alternativeText: alternativeText, attributes: attributes)
            ]
        )
        let image = try EPUB.content(input, assets: assets, version: version)
        if let source = contentDocuments[index].sourceDocument {
            contentDocuments[index].sourceDocument = try source.appending(image.portableContent ?? [], version: version)
        } else {
            let previous = try EPUB.documentContent(contentDocuments[index], version: version)
            contentDocuments[index].portableContent = previous + (image.portableContent ?? [])
        }
        install(assets)
        return self
    }

    @discardableResult public func setCover(
        data: Data,
        mediaType: PublicationMediaType? = nil,
        attributes: [String: String] = [:]
    ) throws -> Self {
        let registry = registry()
        let file = try registry.register(data, type: mediaType, kind: .image, prefix: "cover")
        install(registry)
        var value = EPUB.Cover(path: file.path, mediaType: file.type, data: data, alternativeText: attributes["alt"])
        value.registeredID = file.id
        value.attributes = attributes
        return setCover(value)
    }

    @discardableResult public func addResource(data: Data, mediaType: PublicationMediaType? = nil) throws -> Self {
        let registry = registry()
        _ = try registry.register(data, type: mediaType)
        install(registry)
        return self
    }

    @discardableResult public func addStylesheet(css: String) throws -> Self {
        try installStyle(registry(), css: css)
    }

    @discardableResult public func addFont(
        data: Data,
        mediaType: PublicationMediaType? = nil,
        family: String
    ) throws -> Self {
        let registry = registry()
        return try installStyle(registry, css: registry.fontCSS(data, type: mediaType, family: family))
    }

    private func installStyle(_ registry: BookAssets, css: String) throws -> Self {
        let sheet = try registry.register(Data(css.utf8), type: .css)
        install(registry)
        let href = EPUBArchive.href(for: sheet.path)
        if !stylesheets.contains(href) { stylesheets.append(href) }
        return self
    }
}
