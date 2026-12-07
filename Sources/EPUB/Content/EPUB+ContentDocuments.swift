public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EPUB {
    public struct XHTMLContentDocument: Sendable {
        /// An XML ID that also determines the document's stable path in the EPUB.
        public let id: String
        public let title: String
        public let navigationLabel: String
        public var blocks: [TextBlock] { contentBlocks.compactMap(\.textBlock) }
        public let contentBlocks: [XHTMLDocument.Block]
        public let isLinear: Bool
        fileprivate let includeTitleHeading: Bool

        public init(
            id: String,
            title: String,
            blocks: [TextBlock],
            isLinear: Bool = true,
            navigationLabel: String? = nil
        ) {
            self.init(
                id: id,
                title: title,
                contentBlocks: blocks.map(XHTMLDocument.Block.text),
                isLinear: isLinear,
                includeTitleHeading: true,
                navigationLabel: navigationLabel
            )
        }

        /// Uses the supplied blocks as the visible document content.
        /// Set `includeTitleHeading` to generate a heading when the first block is not a heading.
        public init(
            id: String,
            title: String,
            contentBlocks: [XHTMLDocument.Block],
            isLinear: Bool = true,
            includeTitleHeading: Bool = false,
            navigationLabel: String? = nil
        ) {
            self.id = id
            self.title = title
            self.navigationLabel = navigationLabel ?? title
            self.contentBlocks = contentBlocks
            self.isLinear = isLinear
            self.includeTitleHeading = includeTitleHeading
        }

        /// The generated document's relative URL.
        public var href: String { EPUBArchive.href(for: path) }

        var path: String { Self.path(for: id) }

        static func path(for id: String) -> String { "text-\(id).xhtml" }
    }

    public struct Cover: Sendable {
        /// The unescaped, root-relative path of the image in the EPUB.
        public let path: String
        public let mediaType: String
        public var publicationMediaType: PublicationMediaType { .init(rawValue: mediaType) }
        public let data: Data
        public let alternativeText: String?

        public init(path: String, mediaType: PublicationMediaType, data: Data, alternativeText: String? = nil) {
            self.init(
                path: path,
                mediaType: mediaType.rawValue,
                data: data,
                alternativeText: alternativeText
            )
        }

        public init(path: String, mediaType: String, data: Data, alternativeText: String? = nil) {
            self.path = path
            self.mediaType = mediaType
            self.data = data
            self.alternativeText = alternativeText
        }
    }

    /// Creates an EPUB from rich-text XHTML content documents, generates the table of contents, and optionally adds a cover page.
    ///
    /// XHTML content and cover documents are generated in the archive root. Links to images and stylesheets are
    /// relative to that root. Pass stylesheets and illustrations as `assets`. `contentsTitle` labels the
    /// EPUB 3 navigation document.
    public init(
        version: Version,
        title: String,
        language: LanguageTag,
        authors: [String] = [],
        contentDocuments: [XHTMLContentDocument],
        cover: Cover? = nil,
        assets: [Asset] = [],
        stylesheets: [String] = [],
        contentsTitle: String = "Contents",
        notesTitle: String = "Notes",
        identifier: PublicationIdentifier = .uuid(UUID()),
        modifiedAt: Date = .now,
        mediaOverlays: [MediaOverlay] = [],
        mediaOverlayMetadata: MediaOverlayMetadata = .init(),
        pageList: PageList? = nil,
        landmarks: Landmarks? = nil,
        contributors: [Contributor] = [],
        collections: [Collection] = [],
        additionalMetadata: [MetadataEntry] = [],
        packageCollections: [PackageCollection] = [],
        metadataPrefixes: String? = nil,
        rendition: Rendition = .init(),
        pageProgressionDirection: PageProgressionDirection? = nil
    ) throws {
        try self.init(
            version: version,
            title: title,
            language: language.rawValue,
            authors: authors,
            contentDocuments: contentDocuments,
            cover: cover,
            assets: assets,
            stylesheets: stylesheets,
            contentsTitle: contentsTitle,
            notesTitle: notesTitle,
            identifier: identifier.rawValue,
            modifiedAt: modifiedAt,
            mediaOverlays: mediaOverlays,
            mediaOverlayMetadata: mediaOverlayMetadata,
            pageList: pageList,
            landmarks: landmarks,
            contributors: contributors,
            collections: collections,
            additionalMetadata: additionalMetadata,
            packageCollections: packageCollections,
            metadataPrefixes: metadataPrefixes,
            rendition: rendition,
            pageProgressionDirection: pageProgressionDirection
        )
    }

    public init(
        version: Version,
        title: String,
        language: String,
        authors: [String] = [],
        contentDocuments: [XHTMLContentDocument],
        cover: Cover? = nil,
        assets: [Asset] = [],
        stylesheets: [String] = [],
        contentsTitle: String = "Contents",
        notesTitle: String = "Notes",
        identifier: String = "urn:uuid:\(UUID().uuidString.lowercased())",
        modifiedAt: Date = .now,
        mediaOverlays: [MediaOverlay] = [],
        mediaOverlayMetadata: MediaOverlayMetadata = .init(),
        pageList: PageList? = nil,
        landmarks: Landmarks? = nil,
        contributors: [Contributor] = [],
        collections: [Collection] = [],
        additionalMetadata: [MetadataEntry] = [],
        packageCollections: [PackageCollection] = [],
        metadataPrefixes: String? = nil,
        rendition: Rendition = .init(),
        pageProgressionDirection: PageProgressionDirection? = nil
    ) throws {
        guard !contentDocuments.isEmpty else { throw CreationError.missingField("contentDocuments") }
        guard version == .epub3 || landmarks == nil else { throw CreationError.landmarksRequireEPUB3 }
        guard contentDocuments.contains(where: \.isLinear) else {
            throw CreationError.invalidReadingOrder("contentDocuments")
        }
        if version == .epub3 && !contentsTitle.contains(where: { !$0.isWhitespace }) {
            throw CreationError.missingField("contentsTitle")
        }

        var documentIDs: Set<String> = []
        for document in contentDocuments {
            guard PublicationXML.isNCName(document.id) else { throw CreationError.invalidIdentifier(document.id) }
            guard documentIDs.insert(document.id).inserted else { throw CreationError.duplicateIdentifier(document.id) }
            guard document.title.contains(where: { !$0.isWhitespace }),
                document.navigationLabel.contains(where: { !$0.isWhitespace })
            else {
                throw CreationError.missingField("document \(document.id) title or navigation label")
            }
        }

        var ids = Set(assets.map(\.id)).union(documentIDs).union(mediaOverlays.map(\.id))
        let documentContent = try contentDocuments.map { try Self.documentContent($0, version: version) }
        var notes = EPUBNotes(documentContent: documentContent, assets: assets, cover: cover)
        let documentAssets = try zip(contentDocuments, documentContent).map { document, content in
            let xhtml = try Self.makeXHTML(
                document,
                content: notes.replacingReferences(in: content, from: document.href),
                language: language,
                stylesheets: stylesheets,
                version: version
            )
            return Asset(id: document.id, path: document.path, xhtml: xhtml)
        }
        let navigationID = Self.allocateID("navigation", used: &ids)
        let navigation = try Self.navigationAsset(
            id: navigationID,
            contentDocuments: contentDocuments,
            version: version,
            bookTitle: title,
            contentsTitle: contentsTitle,
            language: language,
            identifier: identifier,
            pageList: pageList,
            landmarks: landmarks
        )
        var readingOrder = contentDocuments.map { SpineItem(resourceID: $0.id, isLinear: $0.isLinear) }
        var resources = documentAssets + [navigation] + assets
        if !notes.isEmpty {
            guard notesTitle.contains(where: { !$0.isWhitespace }) else {
                throw CreationError.missingField("notesTitle")
            }
            let id = Self.allocateID("footnotes", used: &ids)
            resources.append(
                try notes.asset(
                    id: id,
                    title: notesTitle,
                    language: language,
                    stylesheets: stylesheets,
                    version: version
                )
            )
            readingOrder.append(SpineItem(resourceID: id, isLinear: false))
        }
        var guide: [GuideReference] = []
        var coverImageID: String?
        if let cover {
            let coverID = Self.allocateID("cover-image", used: &ids)
            let pageID = Self.allocateID("cover-page", used: &ids)
            let page = try Self.coverPage(cover, id: pageID, title: title, language: language, version: version)
            resources.append(
                Asset(id: coverID, mediaType: cover.publicationMediaType, source: .file(path: cover.path, data: cover.data))
            )
            resources.append(page)
            readingOrder.insert(SpineItem(resourceID: pageID), at: 0)
            coverImageID = coverID
            if version == .epub2 { guide.append(GuideReference(type: "cover", href: EPUBArchive.Path.coverPage)) }
        }
        try self.init(
            version: version,
            title: title,
            language: language,
            identifier: identifier,
            authors: authors,
            assets: resources,
            readingOrder: readingOrder,
            navigationID: navigationID,
            coverImageID: coverImageID,
            guide: guide,
            modifiedAt: modifiedAt,
            rendition: rendition,
            pageProgressionDirection: pageProgressionDirection,
            mediaOverlays: mediaOverlays,
            mediaOverlayMetadata: mediaOverlayMetadata,
            contributors: contributors,
            collections: collections,
            additionalMetadata: additionalMetadata,
            packageCollections: packageCollections,
            metadataPrefixes: metadataPrefixes
        )
    }
}

// MARK: - Private implementation

extension EPUB {
    static func documentContent(_ document: XHTMLContentDocument, version: Version) throws -> [RichText] {
        let blocks = document.contentBlocks
        let content: [XHTMLDocument.Block] =
            switch (document.includeTitleHeading, blocks.first?.textBlock?.kind) {
            case (false, _), (_, .heading?):
                blocks
            default:
                [.text(TextBlock(.heading(level: 1), content: [.text(document.title)]))] + blocks
            }
        return try content.map { try XHTMLDocument.node(for: $0, version: version) }
    }

    static func makeXHTML(
        _ document: XHTMLContentDocument,
        content: [RichText],
        language: String,
        stylesheets: [String],
        version: Version
    ) throws -> XHTMLDocument {
        try XHTMLDocument(
            title: document.title,
            language: language,
            body: XHTMLTextMarkup.write(content, version: version),
            stylesheets: stylesheets,
            version: version
        )
    }

    private static func coverPage(
        _ cover: Cover,
        id: String,
        title: String,
        language: String,
        version: Version
    ) throws -> Asset {
        let image = RichText.element(
            .init(
                .image,
                attributes: [
                    "src": EPUBArchive.href(for: cover.path), "alt": cover.alternativeText ?? title,
                ]
            )
        )
        let xhtml = try XHTMLDocument(
            title: title,
            language: language,
            blocks: [TextBlock(content: [image])],
            version: version
        )
        return Asset(id: id, path: EPUBArchive.Path.coverPage, xhtml: xhtml)
    }

    private static func allocateID(_ base: String, used: inout Set<String>) -> String {
        var id = base
        while !used.insert(id).inserted { id.append("-") }
        return id
    }

    private static func navigationAsset(
        id: String,
        contentDocuments: [XHTMLContentDocument],
        version: Version,
        bookTitle: String,
        contentsTitle: String,
        language: String,
        identifier: String,
        pageList: PageList?,
        landmarks: Landmarks?
    ) throws -> Asset {
        let lang = PublicationXML.escape(language, attribute: true)
        let pages = try EPUBPageListMarkup.write(pageList, version: version)
        switch version {
        case .epub2:
            let points = contentDocuments.enumerated().map { index, document in
                let href = PublicationXML.escape(document.href, attribute: true)
                let order = pageList == nil ? " playOrder=\"\(index + 1)\"" : ""
                return """
                    <navPoint id="point-\(PublicationXML.escape(document.id, attribute: true))"\(order)>
                    <navLabel><text>\(PublicationXML.escape(document.navigationLabel))</text></navLabel><content src="\(href)"/>
                    </navPoint>
                    """
            }.joined()
            let uid = PublicationXML.escape(identifier, attribute: true)
            let ncx = """
                <?xml version="1.0" encoding="UTF-8"?>
                <ncx xmlns="\(XMLNamespace.ncx)" version="2005-1" xml:lang="\(lang)">
                <head><meta name="dtb:uid" content="\(uid)"/><meta name="dtb:depth" content="1"/>
                <meta name="dtb:totalPageCount" content="\(pages.count)"/><meta name="dtb:maxPageNumber" content="\(pages.maxNumber)"/></head>
                <docTitle><text>\(PublicationXML.escape(bookTitle))</text></docTitle><navMap>\(points)</navMap>\(pages.markup)
                </ncx>
                """
            return Asset(id: id, mediaType: .ncx, source: .file(path: "toc.ncx", data: Data(ncx.utf8)))
        case .epub3:
            let title = PublicationXML.escape(contentsTitle)
            let landmarkSection = try landmarks.map(EPUBLandmarkMarkup.write) ?? ""
            let prefix =
                landmarks?.prefixes.map { " epub:prefix=\"\(PublicationXML.escape($0, attribute: true))\"" } ?? ""
            let links = contentDocuments.map { document in
                let href = PublicationXML.escape(document.href, attribute: true)
                return "<li><a href=\"\(href)\">\(PublicationXML.escape(document.navigationLabel))</a></li>"
            }.joined()
            let nav = """
                <?xml version="1.0" encoding="UTF-8"?>
                <html xmlns="\(XMLNamespace.xhtml)" xmlns:epub="\(XMLNamespace.epub)" xml:lang="\(lang)"\(prefix)>
                <head><title>\(title)</title></head>
                <body><nav epub:type="\(EPUBNavigationType.contents)"><h1>\(title)</h1><ol>\(links)</ol></nav>\(pages.markup)\(landmarkSection)</body>
                </html>
                """
            return Asset(id: id, path: "navigation.xhtml", xhtml: try XHTMLDocument(data: Data(nav.utf8)))
        }
    }
}
