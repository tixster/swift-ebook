import Foundation

package protocol IllustrationMarkup {
    var localName: String { get }
    var attributes: [String: String] { get }
    var elements: [Self] { get }
    var text: String { get }
}

extension PublicationXML.Element: IllustrationMarkup {}

package struct AssetLink {
    package let href: String
    package let base: String
    package let attribute: String
    package let illustration: Bool

    package init(href: String, base: String, attribute: String, illustration: Bool) {
        self.href = href
        self.base = base
        self.attribute = attribute
        self.illustration = illustration
    }

    package var path: String? {
        guard !href.isEmpty, case let .local(path, _) = PublicationURL.linkDestination(href, relativeTo: base) else {
            return nil
        }
        return path
    }

    // Ignore comments and quoted literals outside url() and @import.
    private static let cssPattern = try! NSRegularExpression(
        pattern:
            #"(?is)/\*.*?\*/|\burl\(\s*(?:"([^"]*)"|'([^']*)'|([^\s)'"]+))\s*\)|@import\s+["']([^"']+)["']|"[^"]*"|'[^']*'"#
    )

    package static func rewriteCSS(_ text: String, _ rewrite: (String) -> String?) -> String {
        var result = ""
        var start = text.startIndex
        for match in cssPattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            for group in 1..<match.numberOfRanges {
                guard let range = Range(match.range(at: group), in: text),
                    let replacement = rewrite(String(text[range]))
                else { continue }
                result += text[start..<range.lowerBound] + replacement
                start = range.upperBound
            }
        }
        return start == text.startIndex ? text : result + text[start...]
    }

    package static func rewriteCandidates(_ text: String, _ rewrite: (String) -> String?) -> String {
        var rest = text[...]
        var start = text.startIndex
        var output = ""
        while !rest.isEmpty {
            rest = rest.drop(while: { $0.isWhitespace || $0 == "," })
            let token = rest.prefix(while: { !$0.isWhitespace })
            guard !token.isEmpty else { break }
            var url = token
            while url.last == "," { url = url.dropLast() }
            if let replacement = rewrite(String(url)) {
                output += text[start..<url.startIndex] + replacement
                start = url.endIndex
            }
            rest = text[token.endIndex...]
            if token.last != "," { rest = rest.drop(while: { $0 != "," }) }
        }
        return start == text.startIndex ? text : output + text[start...]
    }

    package static func css(_ text: String, base: String) -> [Self] {
        var result: [Self] = []
        _ = rewriteCSS(text) {
            result.append(Self(href: $0, base: base, attribute: "css", illustration: true))
            return nil
        }
        return result
    }
}

extension IllustrationMarkup {
    package func assetLinks(in path: String) -> [AssetLink] {
        let base = elements.first { $0.localName == "head" }?.elements
            .first { $0.localName == "base" && $0.attributes["href"] != nil }?.attributes["href"]
        var result: [AssetLink] = []
        func visit(_ node: Self, relativeTo parent: String) {
            if ["base", "template"].contains(node.localName) { return }
            var directory = parent
            if let value = node.attributes["xml:base"] {
                guard
                    case let .local(resolved, _) = PublicationURL.linkDestination(
                        value,
                        relativeTo: parent,
                        allowDirectory: true
                    )
                else { return }
                directory = resolved
            }
            if node.localName == "style" { result += AssetLink.css(node.text, base: directory) }
            if let style = node.attributes["style"] { result += AssetLink.css(style, base: directory) }
            for key in ["src", "href", "poster", "data", "cite", "longdesc"]
                + node.attributes.keys.filter({ $0.hasSuffix(":href") }).sorted()
            {
                guard let href = node.attributes[key] else { continue }
                let image =
                    ["img", "image"].contains(node.localName) || key == "poster"
                    || (node.localName == "link" && node.attributes["rel"]?.lowercased().contains("stylesheet") == true)
                result.append(.init(href: href, base: directory, attribute: key, illustration: image))
            }
            if let candidates = node.attributes["srcset"] {
                _ = AssetLink.rewriteCandidates(candidates) {
                    result.append(.init(href: $0, base: directory, attribute: "srcset", illustration: true))
                    return nil
                }
            }
            for child in node.elements { visit(child, relativeTo: directory) }
        }
        guard
            case let .local(location, _) = PublicationURL.linkDestination(
                base ?? "",
                relativeTo: path,
                allowDirectory: true
            )
        else { return [] }
        visit(self, relativeTo: location)
        return result
    }
}

package struct AssetSelection {
    private var files: [[UInt8]: PublicationResource] = [:]
    private var seen = Set<[UInt8]>()
    private var embedded = Set<String>()
    private var ids = Set<String>()
    private let filter: ResourceFilter
    package private(set) var result: [PublicationResource] = []

    package init(_ items: [PublicationResource], filter: ResourceFilter) {
        self.filter = filter
        for item in items {
            ids.insert(item.id)
            if let path = item.path { files[Array(path.utf8)] = item }
        }
    }

    package mutating func collect(_ links: [AssetLink]) throws {
        var stack = Array(links.reversed())
        while let link = stack.popLast() {
            if filter == .illustrations && !link.illustration { continue }
            if link.href.prefix(5).lowercased() == "data:" {
                if embedded.insert(link.href).inserted, let item = inlineResource(link.href),
                    filter.matches(item.mediaType)
                {
                    result.append(item)
                }
                continue
            }
            guard let path = link.path, let item = files[Array(path.utf8)], seen.insert(Array(path.utf8)).inserted
            else { continue }
            if filter.matches(item.mediaType) { result.append(item) }
            if item.mediaType.isStylesheet {
                let css = String(decoding: try item.data(), as: UTF8.self)
                stack += AssetLink.css(css, base: path).reversed()
            }
        }
    }

    private mutating func inlineResource(_ href: String) -> PublicationResource? {
        guard let comma = href.firstIndex(of: ",") else { return nil }
        let fields = href[..<comma].dropFirst(5).split(separator: ";")
        guard let name = fields.first, name.contains("/") else { return nil }
        let type = PublicationMediaType(rawValue: String(name))
        let encoded = fields.last?.lowercased() == "base64"
        let payload = String(href[href.index(after: comma)...])
        var id = "inline-\(embedded.count)"
        while !ids.insert(id).inserted { id += "-" }
        return PublicationResource(id: id, mediaType: type) {
            var bytes = Data()
            var rest = payload.utf8[...]
            while let first = rest.first {
                rest = rest.dropFirst()
                if first == 37 {
                    guard rest.count >= 2, let value = UInt8(String(decoding: rest.prefix(2), as: UTF8.self), radix: 16)
                    else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    bytes.append(value)
                    rest = rest.dropFirst(2)
                } else {
                    bytes.append(first)
                }
            }
            if !encoded { return bytes }
            guard let decoded = Data(base64Encoded: bytes) else { throw CocoaError(.fileReadCorruptFile) }
            return decoded
        }
    }
}
