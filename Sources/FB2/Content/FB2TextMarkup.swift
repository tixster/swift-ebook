import EBOOKCore

enum FB2TextMarkup {
    static let namespace = XMLNamespace.fictionBook
    static let xlink = XMLNamespace.xlink
    static let noteLinkType = "note"

    static func read(_ parent: PublicationXML.Element) -> [RichText] {
        RichTextXML.read(parent) { element in
            guard element.namespace == namespace else {
                return (.other(element.qualifiedName), element.attributes, nil)
            }
            let kind: RichText.Inline.Kind =
                switch element.tag {
                case .strong: .bold
                case .emphasis: .italic
                case .strikethrough: .strikethrough
                case .sub: .subscriptText
                case .sup: .superscript
                case .code: .code
                case .a: .link
                case .image: .image
                case .style: .span
                default: .other(element.localName)
                }
            var attributes = element.attributes
            if kind == .link || kind == .image,
                let name = element.qualifiedAttributeName(.href, in: xlink)
            {
                attributes[kind == .link ? .href : .src] = attributes.removeValue(forKey: name)
            }
            if kind == .link || kind == .image,
                let name = element.qualifiedAttributeName(.type, in: xlink)
            {
                let linkType = attributes.removeValue(forKey: name)
                attributes[.xlinkType] = linkType
            }
            let role: RichText.Inline.LinkRole? =
                kind == .link && attributes[.type] == noteLinkType ? .noteReference : nil
            return (kind, attributes, role)
        }
    }

    static func write(_ content: [RichText]) throws -> String {
        try RichTextXML.write(content) { element, insideLink in
            var attributes = element.attributes
            let tag: String
            switch element.kind {
            case .bold: tag = "strong"
            case .italic: tag = "emphasis"
            case .strikethrough: tag = "strikethrough"
            case .subscriptText: tag = "sub"
            case .superscript: tag = "sup"
            case .code: tag = "code"
            case .link:
                tag = "a"
                try RichTextXML.requireAttribute(.href, in: attributes, tag: tag)
                attributes[.xlinkHref] = attributes.removeValue(forKey: MarkupAttribute.href.rawValue)
                if element.linkRole == .noteReference { attributes[.type] = noteLinkType }
            case .image:
                tag = "image"
                try RichTextXML.requireAttribute(.src, in: attributes, tag: tag)
                attributes[.xlinkHref] = attributes.removeValue(forKey: MarkupAttribute.src.rawValue)
            case .span:
                tag = "style"
                if insideLink {
                    guard attributes[.name] == nil else {
                        throw FB2.CreationError.unsupportedInlineMarkup(element.kind)
                    }
                } else {
                    try RichTextXML.requireAttribute(.name, in: attributes, tag: tag)
                }
            case .underline, .lineBreak, .other:
                throw FB2.CreationError.unsupportedInlineMarkup(element.kind)
            }
            return (tag, attributes)
        }
    }
}
