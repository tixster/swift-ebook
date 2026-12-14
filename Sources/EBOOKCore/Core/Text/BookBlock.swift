#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

/// Portable reading and authoring blocks. Use the original XML for lossless, format-specific edits.
public indirect enum BookBlock: Equatable, Sendable {
    /// Additional markup for a block. Prefer attributes(_:) to combine repeated modifications.
    case attributed(BookBlock, attributes: [String: String])
    case heading(level: Int, text: [RichText])
    case paragraph([RichText])
    case image(source: String, alternativeText: String = "")
    case attributedImage(source: String, alternativeText: String, attributes: [String: String])
    /// Image bytes to register when adding the chapter to an EBOOK.
    case embeddedImage(
        data: Data,
        mediaType: PublicationMediaType?,
        alternativeText: String,
        attributes: [String: String] = [:]
    )
    case audio(data: Data, mediaType: PublicationMediaType? = nil, fallback: String = "")
    case video(data: Data, mediaType: PublicationMediaType? = nil, fallback: String = "")
    case attachment(data: Data, mediaType: PublicationMediaType? = nil, label: String)
    case quote([BookBlock])
    case poem(stanzas: [[TextBlock]], title: [RichText] = [], authors: [TextBlock] = [])
    case table(rows: [[Cell]], caption: [RichText] = [])
    case list(ordered: Bool, items: [[BookBlock]], start: Int = 1)
    case section(id: String? = nil, blocks: [BookBlock])
    case code(String)
    case separator

    public struct Cell: Equatable, Sendable {
        public var content: [RichText]
        public var isHeader: Bool
        public var attributes: [String: String]

        public init(_ content: [RichText], isHeader: Bool = false, attributes: [String: String] = [:]) {
            self.content = content
            self.isHeader = isHeader
            self.attributes = attributes
        }
    }

    /// Links an existing image, keeping additional XHTML attributes.
    public static func image(
        source: String,
        alternativeText: String = "",
        attributes: [String: String]
    ) -> Self {
        var extra = attributes
        extra.removeValue(forKey: "src")
        let alt = extra.removeValue(forKey: "alt") ?? ""
        let label = alternativeText.isEmpty ? alt : alternativeText
        if extra.isEmpty { return .image(source: source, alternativeText: label) }
        return .attributedImage(source: source, alternativeText: label, attributes: extra)
    }

    /// Inserts an image at this position with an automatically assigned resource ID and path.
    public static func image(
        data: Data,
        mediaType: PublicationMediaType? = nil,
        alternativeText: String = "",
        attributes: [String: String] = [:]
    ) -> Self {
        .embeddedImage(data: data, mediaType: mediaType, alternativeText: alternativeText, attributes: attributes)
    }

    public static func paragraph(_ text: String) -> Self { .paragraph([.text(text)]) }
    public static func heading(_ text: String, level: Int = 1) -> Self { .heading(level: level, text: [.text(text)]) }

    /// Combines attributes on the block itself. Generated resource URLs retain priority.
    public func attributes(_ values: [String: String]) -> Self {
        guard !values.isEmpty else { return self }
        switch self {
        case let .attributed(block, existing):
            return block.attributes(existing.merging(values) { _, new in new })
        case let .image(source, alt):
            return .image(source: source, alternativeText: alt, attributes: values)
        case let .attributedImage(source, alt, existing):
            return .image(source: source, alternativeText: alt, attributes: existing.merging(values) { _, new in new })
        case let .embeddedImage(data, type, alt, existing):
            return .embeddedImage(
                data: data,
                mediaType: type,
                alternativeText: alt,
                attributes: existing.merging(values) { _, new in new }
            )
        default: return .attributed(self, attributes: values)
        }
    }

    /// Sets the inline CSS declaration list.
    public func style(_ css: String) -> Self { attributes(["style": css]) }

    public static func paragraph(_ text: String, attributes: [String: String]) -> Self {
        paragraph(text).attributes(attributes)
    }

    public static func heading(_ text: String, level: Int = 1, attributes: [String: String]) -> Self {
        heading(text, level: level).attributes(attributes)
    }

    package var baseBlock: Self {
        if case let .attributed(block, _) = self { return block.baseBlock }
        return self
    }

    package var blockAttributes: [String: String] {
        if case let .attributed(block, values) = self {
            return block.blockAttributes.merging(values) { _, new in new }
        }
        return [:]
    }

    package var fb2Attributes: [String: String] {
        let attrs = blockAttributes
        var result = attrs.filter { ["id", "style", "xml:lang"].contains($0.key) }
        if result["xml:lang"] == nil { result["xml:lang"] = attrs["lang"] }
        return result
    }

    public var plainText: String {
        func text(_ content: [RichText]) -> String { content.map(\.plainText).joined() }
        func lines(_ blocks: [BookBlock]) -> String { blocks.map(\.plainText).joined(separator: "\n") }
        switch self {
        case let .attributed(block, _): return block.plainText
        case let .heading(_, content), let .paragraph(content): return text(content)
        case let .image(_, alt), let .attributedImage(_, alt, _), let .embeddedImage(_, _, alt, _): return alt
        case let .audio(_, _, text), let .video(_, _, text), let .attachment(_, _, text): return text
        case let .section(_, blocks), let .quote(blocks): return lines(blocks)
        case let .list(_, items, _): return items.map(lines).joined(separator: "\n")
        case let .code(value): return value
        case .separator: return ""
        case let .table(rows, caption):
            let cells = rows.map { $0.map { text($0.content) }.joined(separator: "\t") }
            return ([text(caption)] + cells).filter { !$0.isEmpty }.joined(separator: "\n")
        case let .poem(stanzas, title, authors):
            let verses = stanzas.map { $0.map(\.plainText).joined(separator: "\n") }.joined(separator: "\n\n")
            return ([text(title), verses] + authors.map(\.plainText)).filter { !$0.isEmpty }.joined(separator: "\n")
        }
    }
}

@resultBuilder
public enum BookBlockBuilder {
    public static func buildExpression(_ block: BookBlock) -> [BookBlock] { [block] }
    public static func buildExpression(_ blocks: [BookBlock]) -> [BookBlock] { blocks }
    public static func buildBlock(_ components: [BookBlock]...) -> [BookBlock] { components.flatMap { $0 } }
    public static func buildOptional(_ component: [BookBlock]?) -> [BookBlock] { component ?? [] }
    public static func buildEither(first component: [BookBlock]) -> [BookBlock] { component }
    public static func buildEither(second component: [BookBlock]) -> [BookBlock] { component }
    public static func buildArray(_ components: [[BookBlock]]) -> [BookBlock] { components.flatMap { $0 } }
}

extension RichText {
    /// A single-use note. For repeated references, share a Note and use its reference() method.
    public static func footnote(_ text: String) -> Self {
        Note(id: "n-" + UUID().uuidString, blocks: [.init(content: [.text(text)])]).reference()
    }
}
