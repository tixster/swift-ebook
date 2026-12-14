/// Markup modifiers shared by block and inline content.
public protocol BookMarkup: BookStylable {
    var markupAttributes: [String: String] { get }
    func replacingAttributes(_ attributes: [String: String]) -> Self
}

public enum BookDirection: String, Sendable {
    case leftToRight = "ltr"
    case rightToLeft = "rtl"
    case auto
}

public enum BookSemantic: String, Sendable {
    case chapter, part, preface, epilogue, prologue, footnote, endnote, footnotes, endnotes
    case bibliography, dedication, introduction, conclusion, appendix, glossary, index, toc
    case credits, epigraph, afterword, contributors, copyrightPage = "copyright-page"
    case cover, titlepage, frontmatter, bodymatter, backmatter, noteref, backlink, pagebreak
}

public enum BookRole: String, Sendable {
    case docChapter = "doc-chapter"
    case docPart = "doc-part"
    case docPreface = "doc-preface"
    case docEpilogue = "doc-epilogue"
    case docPrologue = "doc-prologue"
    case docFootnote = "doc-footnote"
    case docEndnote = "doc-endnote"
    case docEndnotes = "doc-endnotes"
    case docBibliography = "doc-bibliography"
    case docDedication = "doc-dedication"
    case docNoteref = "doc-noteref"
    case docBacklink = "doc-backlink"
    case docPagebreak = "doc-pagebreak"
    case docToc = "doc-toc"
    case note, heading, presentation, region
}

extension BookMarkup {
    public var inlineStyle: BookStyle { BookStyle(markupAttributes["style"] ?? "") }
    public func replacingStyle(_ value: BookStyle) -> Self {
        value.css.isEmpty ? removeAttribute("style") : attribute("style", value.css)
    }
    public func style(_ css: String) -> Self { attribute("style", css) }
    public func attributes(_ values: [String: String]) -> Self {
        guard !values.isEmpty else { return self }
        return replacingAttributes(markupAttributes.merging(values) { _, new in new })
    }
    public func attribute(_ name: String, _ value: String) -> Self { attributes([name: value]) }
    public func removeAttribute(_ name: String) -> Self {
        var attrs = markupAttributes
        guard attrs.removeValue(forKey: name) != nil else { return self }
        return replacingAttributes(attrs)
    }
    public func id(_ value: String) -> Self { attribute("id", value) }
    public func title(_ value: String) -> Self { attribute("title", value) }
    public func language(_ value: LanguageTag) -> Self {
        attributes(["lang": value.rawValue, "xml:lang": value.rawValue])
    }
    public func direction(_ value: BookDirection) -> Self { attribute("dir", value.rawValue) }
    public func epubType(_ value: BookSemantic) -> Self { attribute("epub:type", value.rawValue) }
    public func role(_ value: BookRole) -> Self { attribute("role", value.rawValue) }
    public func ariaLabel(_ label: String) -> Self { attribute("aria-label", label) }
    public func hidden(_ enabled: Bool = true) -> Self {
        enabled ? attribute("hidden", "hidden") : removeAttribute("hidden")
    }
    public func `class`(_ name: String, when condition: Bool = true) -> Self {
        condition ? classes([name]) : self
    }
    public func classes(_ names: [String]) -> Self {
        let all = [markupAttributes["class"] ?? ""] + names
        var seen = Set<Substring>()
        let tokens = all.flatMap { $0.split(whereSeparator: \.isWhitespace) }.filter { seen.insert($0).inserted }
        return tokens.isEmpty ? self : attribute("class", tokens.joined(separator: " "))
    }
    public func removeClass(_ name: String) -> Self {
        guard let existing = markupAttributes["class"] else { return self }
        let kept = existing.split(whereSeparator: \.isWhitespace).filter { $0 != name }
        return kept.isEmpty ? removeAttribute("class") : attribute("class", kept.joined(separator: " "))
    }
}

extension BookBlock: BookMarkup {
    public var markupAttributes: [String: String] {
        switch self {
        case let .attributedImage(_, _, attrs), let .embeddedImage(_, _, _, attrs): return attrs
        case let .attributed(block, attrs): return block.markupAttributes.merging(attrs) { _, new in new }
        default: return [:]
        }
    }

    public func replacingAttributes(_ values: [String: String]) -> Self {
        switch baseBlock {
        case let .image(source, alt), let .attributedImage(source, alt, _):
            return .image(source: source, alternativeText: alt, attributes: values)
        case let .embeddedImage(data, type, alt, _):
            return .embeddedImage(data: data, mediaType: type, alternativeText: alt, attributes: values)
        default: return values.isEmpty ? baseBlock : .attributed(baseBlock, attributes: values)
        }
    }
}

extension RichText: BookMarkup {
    public var markupAttributes: [String: String] {
        if case let .element(node) = self { return node.attributes }
        return [:]
    }
    public func replacingAttributes(_ values: [String: String]) -> Self {
        if case let .element(node) = self {
            return .element(node.replacingAttributes(values))
        }
        return values.isEmpty ? self : .element(.init(.span, children: [self], attributes: values))
    }
}

extension RichText.Inline: BookMarkup {
    public var markupAttributes: [String: String] { attributes }
    public func replacingAttributes(_ values: [String: String]) -> Self {
        .init(kind, children: children, attributes: values, linkRole: linkRole)
    }
}

extension TextBlock: BookMarkup {
    public var markupAttributes: [String: String] { attributes }
    public func replacingAttributes(_ values: [String: String]) -> Self {
        .init(kind, content: content, attributes: values)
    }
}

extension BookBlock.Cell: BookMarkup {
    public var markupAttributes: [String: String] { attributes }
    public func replacingAttributes(_ values: [String: String]) -> Self {
        .init(content, isHeader: isHeader, attributes: values)
    }
}
