import EBOOKCore

enum XHTMLTextMarkup {
    static let namespace = XMLNamespace.xhtml
    private static let epubNamespace = XMLNamespace.epub

    static func baseHref(in root: PublicationXML.Element) -> String? {
        root.first(.head, in: namespace)?.all(.base, in: namespace).lazy.compactMap { $0.attributes[.href] }.first
    }

    static func isNoteContainer(_ element: PublicationXML.Element) -> Bool {
        guard element.namespace == namespace else { return false }
        let types = element.attribute(.type, in: epubNamespace)?.split(whereSeparator: \.isWhitespace) ?? []
        let roles = element.attributes[.role]?.split(whereSeparator: \.isWhitespace) ?? []
        return types.contains("footnote") || types.contains("endnote") || roles.contains("doc-footnote")
            || roles.contains("doc-endnote")
    }

    static func read(_ parent: PublicationXML.Element) -> [RichText] {
        read(parent.children)
    }

    static func read(_ nodes: [PublicationXML.Node]) -> [RichText] {
        RichTextXML.read(nodes) { element in
            let kind: RichText.Inline.Kind
            if element.namespace == namespace {
                kind =
                    switch element.tag {
                    case .strong, .b: .bold
                    case .em, .i: .italic
                    case .u: .underline
                    case .s, .strike: .strikethrough
                    case .sub: .subscriptText
                    case .sup: .superscript
                    case .code: .code
                    case .a: .link
                    case .img: .image
                    case .br: .lineBreak
                    case .span: .span
                    default: .other(element.localName)
                    }
            } else {
                kind = .other(element.qualifiedName)
            }
            let linkRole: RichText.Inline.LinkRole?
            if kind == .link {
                let types = element.attribute(.type, in: epubNamespace)?.split(whereSeparator: \.isWhitespace) ?? []
                let roles = element.attributes[.role]?.split(whereSeparator: \.isWhitespace) ?? []
                if types.contains("noteref") || roles.contains("doc-noteref") {
                    linkRole = .noteReference
                } else if types.contains("backlink") || roles.contains("doc-backlink") {
                    linkRole = .backlink
                } else {
                    linkRole = nil
                }
            } else {
                linkRole = nil
            }
            return (kind, element.attributes, linkRole)
        }
    }

    static func write(_ content: [RichText], version: EPUB.Version) throws -> String {
        try RichTextXML.write(content) { element, _ in
            var attributes = element.attributes
            if version == .epub2 { attributes[.epubType] = nil }
            let tag: String
            switch element.kind {
            case .bold: tag = "strong"
            case .italic: tag = "em"
            case .underline, .strikethrough:
                tag = "span"
                let decoration = element.kind == .underline ? "underline" : "line-through"
                attributes[.style] = (attributes[.style].map { $0 + "; " } ?? "") + "text-decoration: \(decoration)"
            case .subscriptText: tag = "sub"
            case .superscript: tag = "sup"
            case .code: tag = "code"
            case .link:
                tag = "a"
                try RichTextXML.requireAttribute(.href, in: attributes, tag: tag)
                if version == .epub3 {
                    switch element.linkRole {
                    case .noteReference:
                        attributes[.epubType] = attributes[.epubType] ?? "noteref"
                        attributes[.role] = attributes[.role] ?? "doc-noteref"
                    case .backlink:
                        attributes[.epubType] = attributes[.epubType] ?? "backlink"
                        attributes[.role] = attributes[.role] ?? "doc-backlink"
                    case nil: break
                    }
                }
            case .image:
                tag = "img"
                try RichTextXML.requireAttribute(.src, in: attributes, tag: tag)
                attributes[.alt] = attributes[.alt] ?? ""
            case .lineBreak: tag = "br"
            case .span: tag = "span"
            case let .other(name): tag = name
            }
            return (tag, attributes)
        }
    }
}
