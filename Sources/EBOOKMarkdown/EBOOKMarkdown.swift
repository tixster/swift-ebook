@_exported public import EBOOKCore
import Markdown

#if canImport(FoundationEssentials)
    public import FoundationEssentials
    import Foundation
#else
    public import Foundation
#endif

public struct EBOOKMarkdown: Sendable {
    public enum Node: Sendable {
        case text(String)
        case element(Element)

        var element: Element? { if case let .element(e) = self { e } else { nil } }
        var text: String {
            switch self {
            case let .text(value): value
            case let .element(element): element.text
            }
        }
    }

    public struct Element: Sendable {
        public var name: String
        public var attributes: [String: String]
        public var children: [Node]

        public init(_ name: String, attributes: [String: String] = [:], children: [Node] = []) {
            self.name = name
            self.attributes = attributes
            self.children = children
        }
        init(_ name: String, text: String, attributes: [String: String] = [:]) {
            self.init(name, attributes: attributes, children: [.text(text)])
        }
        var elements: [Element] { children.compactMap(\.element) }
        var text: String { children.map(\.text).joined() }
    }

    public struct Chapter: Sendable {
        /// Original filename for resolving links between directory chapters.
        public fileprivate(set) var sourceFilename: String?
        public var id: String?
        public var includeTitleHeading = true
        public var title: String
        public var content: [Node]
        public init(title: String, content: [Node]) {
            self.title = title
            self.content = content
        }
    }

    public var metadata = PublicationMetadata()
    /// Publication cover used when converting to a book format with cover metadata.
    public package(set) var coverData: Data?
    public package(set) var coverAttributes: [String: String] = [:]
    package var sourceDirectory: URL?
    package var coverPath: String?
    package var pageProgressionDirection: String?
    public var chapters: [Chapter]
    public init(chapters: [Chapter] = []) { self.chapters = chapters }

    /// Non-recursive import in numeric filename order. Skip hidden files and symbolic links.
    public init(directory: URL) throws {
        var limits = ReadingLimits()
        try self.init(directory: directory, limits: &limits)
    }

    package static func chapterFiles(in directory: URL) throws -> [URL] {
        let manager = FileManager.default
        return try manager.contentsOfDirectory(atPath: directory.path).compactMap { name -> URL? in
            guard !name.hasPrefix(".") else { return nil }
            let url = directory.appendingPathComponent(name)
            guard ["md", "markdown"].contains(url.pathExtension.lowercased()),
                try manager.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeRegular
            else { return nil }
            return url
        }.sorted {
            $0.lastPathComponent.compare($1.lastPathComponent, options: [.numeric, .forcedOrdering])
                == .orderedAscending
        }
    }

    package init(files: [URL]) throws {
        sourceDirectory = files.first?.deletingLastPathComponent()
        chapters = try files.flatMap { url in
            Self(
                parsing: try String(contentsOf: url, encoding: .utf8),
                fallbackTitle: url.deletingPathExtension().lastPathComponent
            ).chapters.map { chapter in
                var chapter = chapter
                chapter.sourceFilename = url.lastPathComponent
                return chapter
            }
        }
    }

    public init(parsing source: String, fallbackTitle: String = "Book") {
        chapters = []
        var content: [Node] = []
        var label = fallbackTitle
        for block in Markdown.Document(parsing: source, options: [.disableSmartOpts]).children {
            if let heading = block as? Heading, heading.level == 1 {
                if !content.isEmpty { chapters.append(.init(title: label, content: content)) }
                label = heading.plainText
                content = []
            }
            content += Self.markdownNodes(block)
        }
        if !content.isEmpty { chapters.append(.init(title: label, content: content)) }
    }

    private static func markdownNodes(_ item: any Markup) -> [Node] {
        let children = item.children.flatMap { markdownNodes($0) }
        func tag(_ name: String, _ attributes: [String: String] = [:]) -> [Node] {
            [.element(.init(name, attributes: attributes, children: children))]
        }
        switch item {
        case let value as Markdown.Text: return [.text(value.string)]
        case let heading as Heading: return tag("h\(heading.level)")
        case is Paragraph: return tag("p")
        case is Strong: return tag("strong")
        case is Emphasis: return tag("em")
        case is Strikethrough: return tag("del")
        case is BlockQuote: return tag("blockquote")
        case is UnorderedList: return tag("ul")
        case let list as OrderedList: return tag("ol", ["start": String(list.startIndex)])
        case is ListItem: return tag("li")
        case is SoftBreak: return [.text(" ")]
        case is LineBreak: return tag("br")
        case is ThematicBreak: return tag("hr")
        case let code as InlineCode: return [.element(.init("code", text: code.code))]
        case let code as CodeBlock:
            let attrs = code.language.map { ["class": "language-" + $0] } ?? [:]
            return [.element(.init("pre", children: [.element(.init("code", text: code.code, attributes: attrs))]))]
        case let link as Markdown.Link: return tag("a", ["href": link.destination ?? ""])
        case let image as Markdown.Image:
            let src = image.source ?? ""
            let alt = children.map(\.text).joined()
            return [.element(.init("img", attributes: ["src": src, "alt": alt]))]
        case let html as InlineHTML: return [.text(html.rawHTML)]
        case let html as HTMLBlock: return [.element(.init("p", text: html.rawHTML))]
        case is Markdown.Table: return tag("table")
        case is Markdown.Table.Head: return tag("tr")
        case is Markdown.Table.Row: return tag("tr")
        case is Markdown.Table.Cell: return tag("td")
        default: return children
        }
    }

    public func markdown() -> String {
        func escaped(_ text: String) -> String {
            text.map { "\\`*_[]<>#~|!".contains($0) ? "\\" + String($0) : String($0) }.joined()
        }
        func render(_ node: Node) -> String {
            guard let e = node.element else { return escaped(node.text) }
            let tag = e.name.lowercased()
            func nested(_ nodes: [Node]) -> String { nodes.map { render($0) }.joined() }
            func lines(_ text: String, prefix: String) -> String {
                text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: "\n" + prefix)
            }
            switch tag {
            case "script", "style", "head": return ""
            case "pre", "code":
                let fence = String(
                    repeating: "`",
                    count: max(
                        tag == "pre" ? 3 : 1,
                        (e.text.split(whereSeparator: { $0 != "`" }).map(\.count).max() ?? 0) + 1
                    )
                )
                if tag == "code" {
                    let pad = e.text.hasPrefix("`") || e.text.hasSuffix("`") ? " " : ""
                    return fence + pad + e.text + pad + fence
                }
                let language = e.elements.first?.attributes["class"]?.split(separator: " ").first(where: {
                    $0.hasPrefix("language-")
                })
                return fence + String(language?.dropFirst(9) ?? "") + "\n" + e.text
                    + (e.text.hasSuffix("\n") ? "" : "\n") + fence + "\n\n"
            case "ul", "ol":
                let start = Int(e.attributes["start"] ?? "") ?? 1
                return e.elements.enumerated().map { index, child in
                    let marker =
                        tag == "ul" ? "- " : "\((0...999_999_999).contains(start) ? start + index : index + 1). "
                    return marker + lines(nested(child.children), prefix: String(repeating: " ", count: marker.count))
                }.joined(separator: "\n") + "\n\n"
            case "img":
                let src = e.attributes["src"] ?? ""
                return "![\(escaped(e.attributes["alt"] ?? ""))](<\(src)>)"
            default: break
            }
            let value = nested(e.children)
            switch tag {
            case "h1", "h2", "h3", "h4", "h5", "h6":
                return String(repeating: "#", count: Int(tag.dropFirst()) ?? 1) + " " + value + "\n\n"
            case "p", "div", "section", "figure", "figcaption": return value + "\n\n"
            case "strong", "b": return "**" + value + "**"
            case "em", "i": return "*" + value + "*"
            case "del", "s": return "~~" + value + "~~"
            case "blockquote": return "> " + lines(value, prefix: "> ") + "\n\n"
            case "a": return e.attributes["href"].map { "[\(value)](<\($0)>)" } ?? value
            case "br": return "  \n"
            case "hr": return "---\n\n"
            case "td", "th": return value + " | "
            case "tr": return "| " + value + "\n"
            case "table":
                guard let first = value.firstIndex(of: "\n") else { return value }
                let count = max(1, value[..<first].filter { $0 == "|" }.count - 1)
                return String(value[...first]) + "|" + String(repeating: " --- |", count: count) + "\n"
                    + value[value.index(after: first)...] + "\n"
            default: return value
            }
        }
        return chapters.map { doc in
            let prefix =
                !doc.includeTitleHeading
                    || doc.content.first(where: { $0.element != nil || !$0.text.allSatisfy(\.isWhitespace) })?.element?
                        .name
                        == "h1"
                ? "" : "# " + escaped(doc.title) + "\n\n"
            return prefix + doc.content.map { render($0) }.joined().trimmingCharacters(in: .newlines)
        }.joined(separator: "\n\n") + "\n"
    }
}
