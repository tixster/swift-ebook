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
        var markers: [Node] = []
        for block in Markdown.Document(parsing: source, options: [.disableSmartOpts]).children {
            if let heading = block as? Heading, heading.level == 1 {
                if !content.isEmpty { chapters.append(.init(title: label, content: content)) }
                label = heading.plainText
                content = []
            }
            let nodes = Self.markdownNodes(block)
            if let paragraph = nodes.first?.element, paragraph.name == "p", !paragraph.children.isEmpty,
                paragraph.children.allSatisfy({ $0.element?.isAnchor == true })
            {
                markers += paragraph.children
                continue
            }
            content += markers
            markers.removeAll()
            content += nodes
        }
        content += markers
        if !content.isEmpty { chapters.append(.init(title: label, content: content)) }
    }

    private static func markdownNodes(_ item: any Markup) -> [Node] {
        // Only recognize empty anchors with a single id attribute emitted by the writer.
        // All other inline HTML remains literal text.
        var children: [Node] = []
        let prefix = "<a id=\""
        let suffix = "\">"
        var pending: String?
        for child in item.children {
            if let opening = pending {
                pending = nil
                if (child as? InlineHTML)?.rawHTML == "</a>" {
                    let id = String(opening.dropFirst(prefix.count).dropLast(suffix.count))
                    if PublicationXML.isNCName(id) {
                        children.append(.element(.init("a", attributes: ["id": id])))
                        continue
                    }
                }
                children.append(.text(opening))
            }
            if let html = child as? InlineHTML, html.rawHTML.hasPrefix(prefix), html.rawHTML.hasSuffix(suffix) {
                pending = html.rawHTML
            } else {
                children += markdownNodes(child)
            }
        }
        if let pending { children.append(.text(pending)) }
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
        var leadingHeading = false
        func anchor(_ e: Element) -> String {
            guard let id = e.attributes["id"], PublicationXML.isNCName(id) else { return "" }
            return "<a id=\"\(id)\"></a>"
        }
        func render(_ node: Node) -> String {
            guard let e = node.element else {
                let text = node.text
                guard text.contains(where: { $0.isNewline || $0 == "\t" }) else { return escaped(text) }
                let words = text.split(whereSeparator: { $0.isNewline || $0 == "\t" || $0 == " " })
                guard !words.isEmpty else { return " " }
                return (text.first?.isWhitespace == true ? " " : "") + escaped(words.joined(separator: " "))
                    + (text.last?.isWhitespace == true ? " " : "")
            }
            let marker = anchor(e)
            let value = renderElement(e)
            if marker.isEmpty { return value }
            return marker + (e.isBlock ? "\n\n" : "") + value
        }
        func blocks(_ nodes: [Node]) -> String {
            var result = ""
            for node in nodes {
                let block = node.element?.isBlock == true || node.element?.isAnchor == true
                if block && !result.isEmpty && !result.hasSuffix("\n\n") {
                    result += "\n\n"
                }
                var value = render(node)
                if result.isEmpty || result.hasSuffix("\n\n") {
                    value = String(value.drop(while: { $0 == " " || $0 == "\t" }))
                }
                result += value
                if node.element?.isAnchor == true { result += "\n\n" }
            }
            while result.last == " " { result.removeLast() }
            return result
        }
        func renderElement(_ e: Element) -> String {
            let tag = e.name.lowercased()
            func nested(_ nodes: [Node]) -> String { nodes.map { render($0) }.joined() }
            func lines(_ text: String, prefix: String) -> String {
                text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: "\n" + prefix)
            }
            switch tag {
            case "script", "style", "head": return ""
            case "div", "section", "article", "header", "main", "nav", "aside", "figure", "footer", "body":
                let value = blocks(e.children)
                return value.isEmpty || value.hasSuffix("\n\n") ? value : value + "\n\n"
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
                    return marker + anchor(child)
                        + lines(nested(child.children), prefix: String(repeating: " ", count: marker.count))
                }.joined(separator: "\n") + "\n\n"
            case "img":
                let src = e.attributes["src"] ?? ""
                return "![\(escaped(e.attributes["alt"] ?? ""))](<\(src)>)"
            default: break
            }
            let value = nested(e.children)
            switch tag {
            case "h1", "h2", "h3", "h4", "h5", "h6":
                let level = tag == "h1" && !leadingHeading ? 2 : Int(tag.dropFirst()) ?? 1
                leadingHeading = false
                return String(repeating: "#", count: level) + " "
                    + value.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n"
            case "p", "figcaption":
                let paragraph = value.trimmingCharacters(in: .whitespacesAndNewlines)
                return paragraph.isEmpty ? "" : paragraph + "\n\n"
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
            leadingHeading = Self.startsWithHeading(doc.content)
            let prefix = !doc.includeTitleHeading || leadingHeading ? "" : "# " + escaped(doc.title) + "\n\n"
            return prefix + blocks(doc.content).trimmingCharacters(in: .newlines)
        }.joined(separator: "\n\n") + "\n"
    }

    private static func startsWithHeading(_ nodes: [Node]) -> Bool {
        for node in nodes {
            guard let e = node.element else {
                if node.text.allSatisfy(\.isWhitespace) { continue }
                return false
            }
            if e.isAnchor || ["script", "style", "head"].contains(e.name) { continue }
            switch e.name {
            case "section", "div", "article", "header", "main", "nav": return startsWithHeading(e.children)
            default: return e.name == "h1"
            }
        }
        return false
    }
}

extension EBOOKMarkdown.Element {
    fileprivate var isAnchor: Bool {
        name == "a" && attributes["id"] != nil && attributes["href"] == nil && children.isEmpty
    }

    fileprivate var isBlock: Bool {
        switch name {
        case "div", "section", "article", "header", "main", "nav", "aside", "figure", "footer", "body",
            "p", "figcaption", "h1", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "pre", "blockquote", "hr", "table":
            true
        default: false
        }
    }
}
