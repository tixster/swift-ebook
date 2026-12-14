/// CSS rules retain their insertion order, including repeated selectors.
public struct BookStylesheet: Equatable, Sendable {
    public enum Selector: Sendable {
        case body
        case element(String)
        case id(String)
        case `class`(String)
        case raw(String)

        var css: String {
            switch self {
            case .body: return "body"
            case let .element(name): return Self.identifier(name)
            case let .id(name): return "#" + Self.identifier(name)
            case let .class(name): return "." + Self.identifier(name)
            case let .raw(selector): return selector
            }
        }

        private static func identifier(_ name: String) -> String {
            var result = ""
            for (i, scalar) in name.unicodeScalars.enumerated() {
                let digit = (48...57).contains(scalar.value)
                let leadingDigit = digit && (i == 0 || (i == 1 && name.first == "-"))
                if !leadingDigit && name != "-"
                    && (scalar.value >= 128 || digit || (65...90).contains(scalar.value)
                        || (97...122).contains(scalar.value) || scalar == "-" || scalar == "_")
                {
                    result.unicodeScalars.append(scalar)
                } else {
                    result += "\\" + String(scalar.value, radix: 16) + " "
                }
            }
            return result
        }
    }

    public private(set) var css = ""
    public init() {}

    public func rule(_ selector: Selector, style: BookStyle) -> Self {
        var copy = self
        if !copy.css.isEmpty { copy.css += "\n" }
        copy.css += selector.css + " { " + style.css + " }"
        return copy
    }
}

/// Groups exact declaration lists only. Relative URL references must stay in their original document.
package struct RepeatedStyles {
    private var counts: [String: Int] = [:]
    private var order: [String] = []
    private var reserved = Set<String>()
    package private(set) var classes: [String: String] = [:]
    package private(set) var stylesheet = BookStylesheet()

    package init() {}

    package mutating func reserve(css: String) {
        for token in css.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "-" && $0 != "_" })
        where token.hasPrefix("book-style-") { reserved.insert(String(token)) }
    }

    package mutating func collect(_ node: some IllustrationMarkup) {
        let attrs = node.attributes
        if let names = attrs["class"] {
            reserved.formUnion(names.split(whereSeparator: \.isWhitespace).map(String.init))
        }
        if node.tag == .style { reserve(css: node.text) }
        if let css = attrs["style"], Self.canMove(css) {
            if counts[css] == nil { order.append(css) }
            counts[css, default: 0] += 1
        }
        for child in node.elements { collect(child) }
    }

    private static func canMove(_ css: String) -> Bool {
        guard css.contains(":"), !css.contains("{"), !css.contains("}"), !css.contains("\\") else { return false }
        let lower = css.lowercased().filter { !$0.isWhitespace }
        let excluded = ["/*", "url(", "image-set("]
        return !lower.indices.contains { i in excluded.contains { lower[i...].hasPrefix($0) } }
    }

    package mutating func generate(minimumOccurrences: Int) {
        var index = 1
        for css in order where counts[css, default: 0] >= max(2, minimumOccurrences) {
            while reserved.contains("book-style-\(index)") { index += 1 }
            let name = "book-style-\(index)"
            index += 1
            classes[css] = name
            stylesheet = stylesheet.rule(.class(name), style: BookStyle(css))
        }
    }

    package func replacement(_ attrs: [String: String]) -> String? {
        guard let style = attrs["style"], let name = classes[style] else { return nil }
        guard let old = attrs["class"], !old.isEmpty else { return name }
        return old + " " + name
    }
}
