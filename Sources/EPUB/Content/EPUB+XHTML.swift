public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EPUB {
    /// Parses the supported XHTML blocks in document order.
    public func xhtml(resourceID: String) throws -> XHTMLDocument {
        try XHTMLDocument(data: resourceData(id: resourceID))
    }

    public struct XHTMLDocument: Sendable {
        public enum Failure: Error, Equatable {
            case invalidXML(line: Int, column: Int)
            case missingHTMLBody
            case invalidStructure(String)
        }

        public enum Block: Equatable, Sendable {
            case text(TextBlock)
            case image(Image)
            case list(List)
            case table(Table)

            var textBlock: TextBlock? {
                if case let .text(block) = self { return block }
                return nil
            }
        }

        public struct Image: Equatable, Sendable {
            /// The original XHTML `src` reference, relative to the document's base URL.
            public let source: String
            public let alternativeText: String
            /// Additional XHTML image attributes, such as `class`, `id`, `width` and `height`.
            public let attributes: [String: String]

            public init(source: String, alternativeText: String = "", attributes: [String: String] = [:]) {
                self.source = source
                self.alternativeText = alternativeText
                var attributes = attributes
                attributes.removeValue(forKey: "src")
                attributes.removeValue(forKey: "alt")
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
        /// The complete XHTML document, including markup beyond the projection in `contentBlocks`.
        public let data: Data

        public init(data: Data) throws {
            let root: PublicationXML.Element
            do {
                root = try PublicationXML(data: data).root
            } catch let failure as PublicationXML.ParseError {
                throw Failure.invalidXML(line: failure.line, column: failure.column)
            }

            let namespace = XHTMLTextMarkup.namespace
            guard root.matches("html", in: namespace), let body = root.first("body", in: namespace) else {
                throw Failure.missingHTMLBody
            }
            let head = root.first("head", in: namespace)
            self.title = head?.first("title", in: namespace)?.text
            self.language = root.attributes["xml:lang"] ?? root.attributes["lang"]
            self.stylesheets =
                head?.all("link", in: namespace).compactMap { link in
                    let rel = link.attributes["rel"]?.lowercased().split(whereSeparator: \.isWhitespace) ?? []
                    return rel.contains("stylesheet") ? link.attributes["href"] : nil
                } ?? []
            self.inlineStylesheets = head?.all("style", in: namespace).map(\.text) ?? []
            let contentBlocks = Self.contentBlocks(in: body)
            self.contentBlocks = contentBlocks
            let containsStructures = contentBlocks.contains { block in
                switch block {
                case .list, .table: true
                case .text, .image: false
                }
            }
            self.blocks = containsStructures ? Self.textBlocks(in: body) : contentBlocks.compactMap(\.textBlock)
            self.data = data
        }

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
            version: Version
        ) throws {
            let stylesheetLinks = try stylesheets.map { href in
                try RichTextXML.element(
                    "link",
                    attributes: ["rel": "stylesheet", "type": MediaType.css, "href": href],
                    content: nil
                )
            }.joined()
            let inline = try inlineStylesheets.map { css in
                try RichTextXML.element(
                    "style",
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
                <head><title>\(PublicationXML.escape(title))</title>\(stylesheetLinks)\(inline)</head>
                <body>\(body)</body>
                </html>
                """
            try self.init(data: Data(document.utf8))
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
                case .paragraph: tag = "p"
                case let .heading(level):
                    guard (1...6).contains(level) else { throw RichTextError.invalidHeadingLevel(level) }
                    tag = "h\(level)"
                }
                return XHTMLStructureMarkup.element(tag, attributes: text.attributes, content: text.content)
            case let .image(image):
                var attributes = image.attributes
                attributes["src"] = image.source
                attributes["alt"] = image.alternativeText
                let imageNode = RichText.element(.init(.image, attributes: attributes))
                // EPUB 2 requires block-level children of body.
                return wrapImage
                    ? XHTMLStructureMarkup.element("div", attributes: [:], content: [imageNode]) : imageNode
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
                && !["script", "style", "template"].contains(element.localName)
        }

        static func contentBlock(for element: PublicationXML.Element) -> Block? {
            guard element.namespace == XHTMLTextMarkup.namespace else { return nil }
            if let block = textBlock(for: element) { return .text(block) }
            if element.localName == "img", let source = element.attributes["src"] {
                return .image(
                    .init(
                        source: source,
                        alternativeText: element.attributes["alt"] ?? "",
                        attributes: element.attributes
                    )
                )
            }
            return XHTMLStructureMarkup.block(for: element)
        }

        static func textBlock(for element: PublicationXML.Element) -> TextBlock? {
            guard element.namespace == XHTMLTextMarkup.namespace else { return nil }
            let kind: TextBlock.Kind
            switch element.localName {
            case "p": kind = .paragraph
            case "h1", "h2", "h3", "h4", "h5", "h6":
                kind = .heading(level: Int(element.localName.dropFirst()) ?? 1)
            default: return nil
            }
            return TextBlock(kind, content: XHTMLTextMarkup.read(element), attributes: element.attributes)
        }
    }
}

extension EPUB.Asset {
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
