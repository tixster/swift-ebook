public import EBOOKCore

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

extension EPUB.XHTMLDocument {
    /// Prefer the XHTML title and then the first nonempty heading, including nested markup.
    package func chapterTitle(number: Int) -> String {
        func cleaned(_ text: String?) -> String? {
            guard let text else { return nil }
            let value = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return value.isEmpty ? nil : value
        }
        func text(_ element: BodyElement) -> String {
            element.children.map { node in
                switch node {
                case let .text(value): value
                case let .element(child): child.localName == "br" ? " " : text(child)
                }
            }.joined()
        }
        func heading(_ element: BodyElement) -> String? {
            if element.namespace == XMLNamespace.xhtml,
                MarkupTag(rawValue: element.localName).headingLevel != nil,
                let value = cleaned(text(element))
            {
                return value
            }
            for node in element.children {
                if case let .element(child) = node, let value = heading(child) { return value }
            }
            return nil
        }
        return cleaned(title) ?? heading(body) ?? "Chapter \(number)"
    }

    /// Keep the original bytes when the document needs no additional links.
    func linking(stylesheets hrefs: [String]) throws -> Self {
        var seen = Set(stylesheets)
        let additions = hrefs.filter { seen.insert($0).inserted }
        guard !additions.isEmpty else { return self }
        let xml = try PublicationXML(data: data)
        guard let head = xml.root.first(.head, in: XMLNamespace.xhtml) else {
            throw Failure.invalidStructure("head")
        }
        for href in additions {
            let markup = try RichTextXML.element(
                .link,
                attributes: [
                    "xmlns": XMLNamespace.xhtml, "rel": "stylesheet", "type": "text/css", "href": href,
                ],
                content: nil
            )
            try head.insertChild(PublicationXML(data: Data(markup.utf8)).root)
        }
        return try Self(data: xml.serialized())
    }

    func appending(_ content: [RichText], version: EPUB.Version) throws -> Self {
        let xml = try PublicationXML(data: data)
        guard let body = xml.root.first(.body, in: XMLNamespace.xhtml) else { throw Failure.missingHTMLBody }
        for node in content {
            let markup = try XHTMLTextMarkup.write([node], version: version)
            let fragment = "<body xmlns=\"\(XMLNamespace.xhtml)\">\(markup)</body>"
            let container = try PublicationXML(data: Data(fragment.utf8)).root
            for element in container.elements { try body.insertChild(element) }
        }
        return try Self(data: xml.serialized())
    }
}

extension EPUB {
    public init(
        version: Version = .epub3,
        title: String,
        language: LanguageTag,
        authors: [String] = [],
        xhtmlDocuments: [XHTMLDocument],
        pathLayout: PathLayout = .init()
    ) throws {
        try self.init(
            version: version,
            title: title,
            language: language.rawValue,
            authors: authors,
            xhtmlDocuments: xhtmlDocuments,
            pathLayout: pathLayout
        )
    }

    /// Builds a publication from complete XHTML documents in reading order.
    public init(
        version: Version = .epub3,
        title: String,
        language: String,
        authors: [String] = [],
        xhtmlDocuments: [XHTMLDocument],
        pathLayout: PathLayout = .init()
    ) throws {
        let builder = Builder(
            title: title,
            language: language,
            authors: authors,
            version: version,
            pathLayout: pathLayout
        )
        for document in xhtmlDocuments { builder.addChapter(document) }
        self = try builder.build()
    }

    /// Appends a complete XHTML document and updates the manifest, reading order and table of contents.
    public func addingChapter(
        _ document: XHTMLDocument,
        id: String? = nil,
        navigationLabel: String? = nil,
        isLinear: Bool = true
    ) throws -> Self {
        let styles = resources.filter { automaticStyleIDs.contains($0.id) }.map(\.href)
        return try edit { editor in
            try editor.insertXHTML(
                id: id,
                navigationLabel: navigationLabel,
                document: document.linking(
                    stylesheets: Self.relativeStyles(styles, from: pathLayout.path(pathLayout.chapters, "_"))
                ),
                isLinear: isLinear
            )
        }
    }

    public func addingXHTML(
        _ document: XHTMLDocument,
        id: String? = nil,
        navigationLabel: String? = nil,
        isLinear: Bool = true
    ) throws -> Self {
        try addingChapter(document, id: id, navigationLabel: navigationLabel, isLinear: isLinear)
    }
}

extension EPUB.Builder {
    func nextContentID() -> String {
        let assets = registry()
        return assets.nextChapterID(path: assets.defaultEPUBPath)
    }

    /// Adds the complete document, including custom head and body markup.
    @discardableResult
    public func addChapter(
        _ document: EPUB.XHTMLDocument,
        id: String? = nil,
        navigationLabel: String? = nil,
        isLinear: Bool = true
    ) -> Self {
        let id = id ?? nextContentID()
        let title = document.chapterTitle(number: contentDocuments.count + 1)
        var content = EPUB.XHTMLContentDocument(
            id: id,
            title: title,
            contentBlocks: document.contentBlocks,
            isLinear: isLinear,
            navigationLabel: navigationLabel
        )
        content.sourceDocument = document
        return addContentDocument(content)
    }

    @discardableResult
    public func addContentDocument(_ document: EPUB.XHTMLDocument) -> Self {
        addChapter(document)
    }

    @discardableResult
    public func addXHTML(
        _ document: EPUB.XHTMLDocument,
        id: String? = nil,
        navigationLabel: String? = nil,
        isLinear: Bool = true
    ) -> Self {
        addChapter(document, id: id, navigationLabel: navigationLabel, isLinear: isLinear)
    }
}
