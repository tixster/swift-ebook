public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EPUB {
    /// Parses the supported XHTML blocks in document order.
    ///
    /// - Parameters:
    ///   - resourceID: Manifest or resource ID used to find the target.
    public func xhtml(resourceID: String) throws -> XHTMLDocument {
        let data = try resourceData(id: resourceID)
        if resourcesByID[resourceID]?.publicationMediaType == .html {
            return try XHTMLDocument(data: PublicationXML(data: data, html: true).serialized())
        }
        return try XHTMLDocument(data: data)
    }

    public struct XHTMLDocument: Sendable {
        /// Errors the operation can report.
        public enum Failure: Error, Equatable {
            /// The XML could not be parsed.
            case invalidXML(line: Int, column: Int)
            /// The XHTML document does not contain an HTML body.
            case missingHTMLBody
            /// An element has unsupported or malformed XHTML structure.
            case invalidStructure(String)
        }

        /// A block of content supported by `EPUB.XHTMLDocument`.
        public enum Block: Equatable, Sendable {
            /// A run of text.
            case text(TextBlock)
            /// An image in the content.
            case image(Image)
            /// A list in the surrounding content.
            case list(List)
            /// A table in the surrounding content.
            case table(Table)

            var textBlock: TextBlock? {
                if case let .text(block) = self { return block }
                return nil
            }
        }

        /// A text or element child in the XHTML body tree.
        public enum BodyNode: Equatable, Sendable {
            case text(String)
            case element(BodyElement)
        }

        /// An element in the XHTML body tree, including elements in embedded namespaces.
        public struct BodyElement: Equatable, Sendable {
            public let localName: String
            public let qualifiedName: String
            public let namespace: String?
            /// Attributes keyed by their qualified names.
            public let attributes: [String: String]
            /// Text and element children in document order, including whitespace.
            public let children: [BodyNode]

            fileprivate init(_ element: PublicationXML.Element) {
                self.localName = element.localName
                self.qualifiedName = element.qualifiedName
                self.namespace = element.namespace
                self.attributes = element.attributes
                var children: [BodyNode] = []
                var text = ""
                for child in element.children {
                    switch child {
                    case let .text(value):
                        text += value
                    case let .element(element):
                        if !text.isEmpty {
                            children.append(.text(text))
                            text = ""
                        }
                        children.append(.element(BodyElement(element)))
                    case .comment, .processingInstruction:
                        break
                    }
                }
                if !text.isEmpty { children.append(.text(text)) }
                self.children = children
            }
        }

        public struct Image: Equatable, Sendable {
            /// The original XHTML `src` reference, relative to the document's base URL.
            public let source: String
            public let alternativeText: String
            /// Additional XHTML image attributes, such as `class`, `id`, `width` and `height`.
            public let attributes: [String: String]

            /// Creates a `Image` value.
            ///
            /// - Parameters:
            ///   - source: Source of the resource or item to move.
            ///   - alternativeText: Text to use as an accessible alternative to the image.
            ///   - attributes: Attributes to write on the element, keyed by qualified name.
            public init(source: String, alternativeText: String = "", attributes: [String: String] = [:]) {
                self.source = source
                self.alternativeText = alternativeText
                var attributes = attributes
                attributes.removeValue(forKey: MarkupAttribute.src.rawValue)
                attributes.removeValue(forKey: MarkupAttribute.alt.rawValue)
                self.attributes = attributes
            }
        }

        public let title: String?
        public let language: String?
        public let stylesheets: [String]
        public let inlineStylesheets: [String]
        /// Headings and paragraphs, including any images within their inline content.
        public let blocks: [TextBlock]
        /// Headings, paragraphs, standalone images, lists and tables in document order.
        public let contentBlocks: [Block]
        /// The parsed `body` element, including its attributes and nested text and elements.
        public let body: BodyElement
        /// The complete XHTML document, including markup beyond the projection in `contentBlocks`.
        public let data: Data

        /// Creates a `XHTMLDocument` value.
        ///
        /// - Parameters:
        ///   - data: Bytes of the publication or resource being read or stored.
        public init(data: Data) throws {
            let root: PublicationXML.Element
            do {
                root = try PublicationXML(data: data).root
            } catch let failure as PublicationXML.ParseError {
                throw Failure.invalidXML(line: failure.line, column: failure.column)
            }

            let namespace = XHTMLTextMarkup.namespace
            guard root.matches(.html, in: namespace), let body = root.first(.body, in: namespace) else {
                throw Failure.missingHTMLBody
            }
            let head = root.first(.head, in: namespace)
            self.title = head?.first(.title, in: namespace)?.text
            self.language = root.attributes[.xmlLang] ?? root.attributes[.lang]
            self.stylesheets =
                head?.all(.link, in: namespace).compactMap { link in
                    let rel = link.attributes[.rel]?.lowercased().split(whereSeparator: \.isWhitespace) ?? []
                    return rel.contains("stylesheet") ? link.attributes[.href] : nil
                } ?? []
            self.inlineStylesheets = head?.all(.style, in: namespace).map(\.text) ?? []
            let contentBlocks = Self.contentBlocks(in: body)
            self.contentBlocks = contentBlocks
            let containsStructures = contentBlocks.contains { block in
                switch block {
                case .list, .table: true
                case .text, .image: false
                }
            }
            self.blocks = containsStructures ? Self.textBlocks(in: body) : contentBlocks.compactMap(\.textBlock)
            self.body = BodyElement(body)
            self.data = data
        }

        /// Creates a `XHTMLDocument` value.
        ///
        /// - Parameters:
        ///   - title: Title of the publication or content item.
        ///   - language: Language tag for the publication or content.
        ///   - blocks: Content blocks in reading order.
        ///   - stylesheets: Stylesheets to attach or link to the generated content.
        ///   - inlineStylesheets: CSS text to embed in the XHTML head.
        ///   - version: Format version to use.
        public init(
            title: String,
            language: LanguageTag,
            blocks: [TextBlock],
            stylesheets: [String] = [],
            inlineStylesheets: [String] = [],
            version: Version = .epub3
        ) throws {
            try self.init(
                title: title,
                language: language.rawValue,
                blocks: blocks,
                stylesheets: stylesheets,
                inlineStylesheets: inlineStylesheets,
                version: version
            )
        }

        /// Creates a `XHTMLDocument` value.
        ///
        /// - Parameters:
        ///   - title: Title of the publication or content item.
        ///   - language: Language tag for the publication or content.
        ///   - blocks: Content blocks in reading order.
        ///   - stylesheets: Stylesheets to attach or link to the generated content.
        ///   - inlineStylesheets: CSS text to embed in the XHTML head.
        ///   - version: Format version to use.
        public init(
            title: String,
            language: String,
            blocks: [TextBlock],
            stylesheets: [String] = [],
            inlineStylesheets: [String] = [],
            version: Version = .epub3
        ) throws {
            try self.init(
                title: title,
                language: language,
                body: Self.markup(for: blocks, version: version),
                stylesheets: stylesheets,
                inlineStylesheets: inlineStylesheets,
                version: version
            )
        }

        /// Creates a `XHTMLDocument` value.
        ///
        /// - Parameters:
        ///   - title: Title of the publication or content item.
        ///   - language: Language tag for the publication or content.
        ///   - contentBlocks: Structured XHTML blocks in reading order.
        ///   - stylesheets: Stylesheets to attach or link to the generated content.
        ///   - inlineStylesheets: CSS text to embed in the XHTML head.
        ///   - version: Format version to use.
        public init(
            title: String,
            language: LanguageTag,
            contentBlocks: [Block],
            stylesheets: [String] = [],
            inlineStylesheets: [String] = [],
            version: Version = .epub3
        ) throws {
            try self.init(
                title: title,
                language: language.rawValue,
                contentBlocks: contentBlocks,
                stylesheets: stylesheets,
                inlineStylesheets: inlineStylesheets,
                version: version
            )
        }

        /// Creates a `XHTMLDocument` value.
        ///
        /// - Parameters:
        ///   - title: Title of the publication or content item.
        ///   - language: Language tag for the publication or content.
        ///   - contentBlocks: Structured XHTML blocks in reading order.
        ///   - stylesheets: Stylesheets to attach or link to the generated content.
        ///   - inlineStylesheets: CSS text to embed in the XHTML head.
        ///   - version: Format version to use.
        public init(
            title: String,
            language: String,
            contentBlocks: [Block],
            stylesheets: [String] = [],
            inlineStylesheets: [String] = [],
            version: Version = .epub3
        ) throws {
            try self.init(
                title: title,
                language: language,
                body: Self.markup(for: contentBlocks, version: version),
                stylesheets: stylesheets,
                inlineStylesheets: inlineStylesheets,
                version: version
            )
        }

        init(
            title: String,
            language: String,
            body: String,
            stylesheets: [String],
            inlineStylesheets: [String] = [],
            viewport: XHTMLViewport? = nil,
            version: Version
        ) throws {
            let viewportMeta = try viewport.map {
                try RichTextXML.element(
                    .meta,
                    attributes: ["name": "viewport", "content": EPUBFixedLayoutMarkup.viewportContent($0)],
                    content: nil
                )
            } ?? ""
            let stylesheetLinks = try stylesheets.map { href in
                try RichTextXML.element(
                    .link,
                    attributes: ["rel": "stylesheet", "type": MediaType.css, MarkupAttribute.href.rawValue: href],
                    content: nil
                )
            }.joined()
            let inline = try inlineStylesheets.map { css in
                try RichTextXML.element(
                    .style,
                    attributes: ["type": MediaType.css],
                    content: PublicationXML.escape(css)
                )
            }.joined()
            let epubNamespace = version == .epub3 ? " xmlns:epub=\"\(XMLNamespace.epub)\"" : ""
            let lang = PublicationXML.escape(language, attribute: true)
            let doctype =
                version == .epub2
                ? "<!DOCTYPE html PUBLIC \"-//W3C//DTD XHTML 1.1//EN\" \"http://www.w3.org/TR/xhtml11/DTD/xhtml11.dtd\">"
                : ""
            let document = """
                <?xml version="1.0" encoding="UTF-8"?>
                \(doctype)
                <html xmlns="\(XMLNamespace.xhtml)"\(epubNamespace) xml:lang="\(lang)">
                <head><title>\(PublicationXML.escape(title))</title>\(viewportMeta)\(stylesheetLinks)\(inline)</head>
                <body>\(body)</body>
                </html>
                """
            try self.init(data: PublicationXML.encode(document))
        }

        static func markup(for blocks: [TextBlock], version: Version) throws -> String {
            try markup(for: blocks.map(Block.text), version: version)
        }

        private static func markup(for blocks: [Block], version: Version) throws -> String {
            try XHTMLTextMarkup.write(blocks.map { try node(for: $0, version: version) }, version: version)
        }

        static func node(for block: Block, version: Version, wrapImage: Bool = true) throws -> RichText {
            switch block {
            case let .text(text):
                let tag: String
                switch text.kind {
                case .paragraph: tag = MarkupTag.p.rawValue
                case let .heading(level):
                    guard (1...6).contains(level) else { throw RichTextError.invalidHeadingLevel(level) }
                    tag = "h\(level)"
                }
                return XHTMLStructureMarkup.element(tag, attributes: text.attributes, content: text.content)
            case let .image(image):
                var attributes = image.attributes
                attributes[.src] = image.source
                attributes[.alt] = image.alternativeText
                let imageNode = RichText.element(.init(.image, attributes: attributes))
                // EPUB 2 requires block-level children of body.
                return wrapImage
                    ? XHTMLStructureMarkup.element(MarkupTag.div.rawValue, attributes: [:], content: [imageNode]) : imageNode
            case let .list(list):
                return try XHTMLStructureMarkup.node(for: list, version: version)
            case let .table(table):
                return try XHTMLStructureMarkup.node(for: table, version: version)
            }
        }

        static func textBlocks(in container: PublicationXML.Element) -> [TextBlock] {
            container.elements.flatMap { element -> [TextBlock] in
                guard isContent(element) else { return [] }
                if let block = textBlock(for: element) { return [block] }
                return textBlocks(in: element)
            }
        }

        private static func contentBlocks(in container: PublicationXML.Element) -> [Block] {
            container.elements.flatMap { element -> [Block] in
                guard isContent(element) else { return [] }
                if let block = contentBlock(for: element) { return [block] }
                return contentBlocks(in: element)
            }
        }

        private static func isContent(_ element: PublicationXML.Element) -> Bool {
            element.namespace == XHTMLTextMarkup.namespace
                && ![.script, .style, .template].contains(element.tag)
        }

        static func contentBlock(for element: PublicationXML.Element) -> Block? {
            guard element.namespace == XHTMLTextMarkup.namespace else { return nil }
            if let block = textBlock(for: element) { return .text(block) }
            if element.tag == .img, let source = element.attributes[.src] {
                return .image(
                    .init(
                        source: source,
                        alternativeText: element.attributes[.alt] ?? "",
                        attributes: element.attributes
                    )
                )
            }
            return XHTMLStructureMarkup.block(for: element)
        }

        static func textBlock(for element: PublicationXML.Element) -> TextBlock? {
            guard element.namespace == XHTMLTextMarkup.namespace else { return nil }
            let kind: TextBlock.Kind
            switch element.tag {
            case .p: kind = .paragraph
            case .h1, .h2, .h3, .h4, .h5, .h6:
                kind = .heading(level: Int(element.localName.dropFirst()) ?? 1)
            default: return nil
            }
            return TextBlock(kind, content: XHTMLTextMarkup.read(element), attributes: element.attributes)
        }
    }
}

extension EPUB.Asset {
    /// Creates a `Asset` value.
    ///
    /// - Parameters:
    ///   - id: Identifier used to address this item.
    ///   - path: File or resource path, relative to the publication root where applicable.
    ///   - xhtml: Parsed XHTML document whose bytes will be packaged.
    ///   - properties: Vocabulary tokens to declare on the manifest item or spine item.
    ///   - fallbackID: Manifest ID of the next resource in the fallback chain.
    ///   - fallbackStyleID: Manifest ID of the EPUB 2 fallback stylesheet.
    ///   - requiredNamespace: EPUB 2 namespace required to render the resource.
    ///   - requiredModules: EPUB 2 modules required to render the resource.
    ///   - mediaOverlayID: Manifest ID of the media overlay for this resource.
    public init(
        id: String,
        path: String,
        xhtml: EPUB.XHTMLDocument,
        properties: [String] = [],
        fallbackID: String? = nil,
        fallbackStyleID: String? = nil,
        requiredNamespace: String? = nil,
        requiredModules: [String] = [],
        mediaOverlayID: String? = nil
    ) {
        self.init(
            id: id,
            mediaType: .xhtml,
            source: .file(path: path, data: xhtml.data),
            properties: properties,
            fallbackID: fallbackID,
            fallbackStyleID: fallbackStyleID,
            requiredNamespace: requiredNamespace,
            requiredModules: requiredModules,
            mediaOverlayID: mediaOverlayID
        )
    }
}

extension EPUB {
    /// Reads a local XHTML document as portable reading blocks.
    public func blocks(in resourceID: String) throws -> [BookBlock] {
        let root = try PublicationXML(
            data: resourceData(id: resourceID), html: resourcesByID[resourceID]?.publicationMediaType == .html
        ).root
        return (root.first(.body, in: XMLNamespace.xhtml) ?? root).bookBlocks()
    }
}
