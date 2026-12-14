/// An ordered CSS declaration list. Applying another style overrides matching properties.
public struct BookStyle: Equatable, Sendable {
    package var visibleBottomBorder: Bool? {
        guard let value = self[.borderBottom] else { return nil }
        let tokens = value.lowercased().split(whereSeparator: \.isWhitespace)
        return !tokens.contains { token in
            ["none", "hidden", "transparent", "initial", "unset"].contains(token)
                || Double(token.prefix { $0.isNumber || $0 == "." }) == 0
        }
    }

    public enum Property: String, Sendable {
        case fontSize = "font-size"
        case fontWeight = "font-weight"
        case fontFamily = "font-family"
        case fontStyle = "font-style"
        case color
        case backgroundColor = "background-color"
        case textAlignment = "text-align"
        case textIndent = "text-indent"
        case lineHeight = "line-height"
        case letterSpacing = "letter-spacing"
        case textDecoration = "text-decoration"
        case width, height
        case maxWidth = "max-width"
        case maxHeight = "max-height"
        case minWidth = "min-width"
        case minHeight = "min-height"
        case marginTop = "margin-top"
        case marginBottom = "margin-bottom"
        case marginLeft = "margin-left"
        case marginRight = "margin-right"
        case paddingTop = "padding-top"
        case paddingBottom = "padding-bottom"
        case paddingLeft = "padding-left"
        case paddingRight = "padding-right"
        case margin, padding
        case borderBottom = "border-bottom"
        case borderRadius = "border-radius"
        case display
        case pageBreakBefore = "page-break-before"
        case pageBreakAfter = "page-break-after"
        case pageBreakInside = "page-break-inside"
        case widows, orphans
        case writingMode = "writing-mode"
        case textCombine = "text-combine-upright"
        case textEmphasis = "text-emphasis"
        case lineBreak = "line-break"
        case objectFit = "object-fit"
        case aspectRatio = "aspect-ratio"
        case hyphens
        case breakBefore = "break-before"
        case breakAfter = "break-after"
        case breakInside = "break-inside"
    }

    public enum Length: Sendable {
        case px(Double)
        case pt(Double)
        case em(Double)
        case rem(Double)
        case percent(Double)
        case vh(Double), vw(Double)
        case auto

        var css: String {
            switch self {
            case let .px(n): number(n) + "px"
            case let .pt(n): number(n) + "pt"
            case let .em(n): number(n) + "em"
            case let .rem(n): number(n) + "rem"
            case let .percent(n): number(n) + "%"
            case let .vh(n): number(n) + "vh"
            case let .vw(n): number(n) + "vw"
            case .auto: "auto"
            }
        }
    }

    public enum Color: Sendable {
        case hex(String)
        case black, white, red, green, blue, gray, transparent, currentColor

        var css: String {
            switch self {
            case let .hex(value): value.hasPrefix("#") ? value : "#" + value
            default: String(describing: self)
            }
        }
    }

    public enum BorderStyle: String, Sendable { case none, solid, dashed, dotted, double }
    public enum Weight: String, Sendable { case normal, bold, bolder, lighter }
    public enum Alignment: String, Sendable { case left, right, center, justify, start, end }
    public enum Display: String, Sendable {
        case block, inline
        case inlineBlock = "inline-block"
        case none, flex, table
    }
    public enum Edge: String, Sendable { case all, horizontal, vertical, top, bottom, left, right }
    public enum PageBreak: String, Sendable { case auto, always, avoid, left, right }
    public enum InsideBreak: String, Sendable { case auto, avoid }

    private var declarations: [String]
    public var css: String { declarations.joined(separator: "; ") }

    public init(_ css: String = "") {
        declarations = []
        // Semicolons inside strings, comments and functions such as url(data:...) are content.
        var start = css.startIndex
        var i = start
        var quote: Character?
        var depth = 0
        var comment = false
        while i < css.endIndex {
            let c = css[i]
            let next = css.index(after: i)
            if comment {
                if c == "*", next < css.endIndex, css[next] == "/" {
                    comment = false
                    i = next
                }
            } else if c == "\\" {
                if next < css.endIndex { i = next }
            } else if let delimiter = quote {
                if c == delimiter { quote = nil }
            } else if c == "\"" || c == "'" {
                quote = c
            } else if c == "/", next < css.endIndex, css[next] == "*" {
                comment = true
                i = next
            } else if "([{".contains(c) {
                depth += 1
            } else if ")]}".contains(c) {
                depth = max(depth - 1, 0)
            } else if c == ";", depth == 0 {
                let part = trimmed(css[start..<i])
                if !part.isEmpty { declarations.append(part) }
                start = next
            }
            i = css.index(after: i)
        }
        let last = trimmed(css[start...])
        if !last.isEmpty { declarations.append(last) }
    }

    private static func key(_ declaration: String) -> String {
        let name = trimmed(declaration.prefix { $0 != ":" })
        return name.hasPrefix("--") ? name : name.lowercased()
    }

    public func merging(_ overrides: Self) -> Self {
        let keys = Set(overrides.declarations.map(Self.key))
        var copy = self
        copy.declarations.removeAll { keys.contains(Self.key($0)) }
        copy.declarations += overrides.declarations
        return copy
    }

    fileprivate func setting(_ name: String, _ value: String?) -> Self {
        var copy = self
        let key = Self.key(name)
        copy.declarations.removeAll { Self.key($0) == key }
        if let value { copy.declarations.append(name + ": " + value) }
        return copy
    }

    public subscript(_ property: Property) -> String? {
        guard let declaration = declarations.last(where: { Self.key($0) == property.rawValue }),
            let colon = declaration.firstIndex(of: ":")
        else { return nil }
        return trimmed(declaration[declaration.index(after: colon)...])
    }
}

private func trimmed(_ text: Substring) -> String {
    var slice = text
    while slice.first?.isWhitespace == true { slice.removeFirst() }
    while slice.last?.isWhitespace == true { slice.removeLast() }
    return String(slice)
}

private func number(_ n: Double) -> String {
    guard n.isFinite else { return "0" }
    let value = String(n)
    return value.hasSuffix(".0") ? String(value.dropLast(2)) : value
}

/// Common CSS operations for reusable styles, reading blocks and inline text.
public protocol BookStylable {
    var inlineStyle: BookStyle { get }
    func replacingStyle(_ value: BookStyle) -> Self
}

extension BookStyle: BookStylable {
    public var inlineStyle: Self { self }
    public func replacingStyle(_ value: Self) -> Self { value }
}

extension BookStylable {
    public func style(_ value: BookStyle) -> Self { replacingStyle(inlineStyle.merging(value)) }
    public func css(_ property: String, _ value: String) -> Self {
        replacingStyle(inlineStyle.setting(property, value))
    }
    public func removeStyle(_ property: BookStyle.Property) -> Self { removeStyle(property.rawValue) }
    public func removeStyle(_ property: String) -> Self { replacingStyle(inlineStyle.setting(property, nil)) }
    public func clearStyles() -> Self { replacingStyle(.init()) }

    public func fontSize(_ value: BookStyle.Length) -> Self { css("font-size", value.css) }
    public func fontWeight(_ value: BookStyle.Weight) -> Self { css("font-weight", value.rawValue) }
    public func fontFamily(_ family: String) -> Self {
        var result = "\""
        for c in family {
            if c == "\\" || c == "\"" { result.append("\\") }
            result.append(c.isNewline ? " " : c)
        }
        return css("font-family", result + "\"")
    }
    public func foregroundColor(_ color: BookStyle.Color) -> Self { css("color", color.css) }
    public func backgroundColor(_ color: BookStyle.Color) -> Self { css("background-color", color.css) }
    public func textAlignment(_ value: BookStyle.Alignment) -> Self { css("text-align", value.rawValue) }
    public func textIndent(_ value: BookStyle.Length) -> Self { css("text-indent", value.css) }
    public func lineHeight(_ value: Double) -> Self { css("line-height", number(value)) }
    public func lineHeight(_ value: BookStyle.Length) -> Self { css("line-height", value.css) }
    public func letterSpacing(_ value: BookStyle.Length) -> Self { css("letter-spacing", value.css) }
    public func bold(_ enabled: Bool = true) -> Self { enabled ? fontWeight(.bold) : removeStyle(.fontWeight) }
    public func italic(_ enabled: Bool = true) -> Self {
        enabled ? css("font-style", "italic") : removeStyle(.fontStyle)
    }
    public func underline(_ enabled: Bool = true) -> Self {
        enabled ? css("text-decoration", "underline") : removeStyle(.textDecoration)
    }

    public func width(_ value: BookStyle.Length) -> Self { css("width", value.css) }
    public func height(_ value: BookStyle.Length) -> Self { css("height", value.css) }
    public func maxWidth(_ value: BookStyle.Length) -> Self { css("max-width", value.css) }
    public func maxHeight(_ value: BookStyle.Length) -> Self { css("max-height", value.css) }
    public func minWidth(_ value: BookStyle.Length) -> Self { css("min-width", value.css) }
    public func minHeight(_ value: BookStyle.Length) -> Self { css("min-height", value.css) }
    public func borderBottom(
        width: BookStyle.Length = .px(1),
        style: BookStyle.BorderStyle = .solid,
        color: BookStyle.Color = .currentColor
    ) -> Self {
        css("border-bottom", "\(width.css) \(style.rawValue) \(color.css)")
    }

    public func borderRadius(_ value: BookStyle.Length) -> Self { css("border-radius", value.css) }
    public func display(_ value: BookStyle.Display) -> Self { css("display", value.rawValue) }
    public func margin(_ edge: BookStyle.Edge, _ value: BookStyle.Length) -> Self { spacing("margin", edge, value) }
    public func padding(_ edge: BookStyle.Edge, _ value: BookStyle.Length) -> Self { spacing("padding", edge, value) }
    private func spacing(_ name: String, _ edge: BookStyle.Edge, _ value: BookStyle.Length) -> Self {
        switch edge {
        case .all: css(name, value.css)
        case .vertical: css(name + "-top", value.css).css(name + "-bottom", value.css)
        case .horizontal: css(name + "-left", value.css).css(name + "-right", value.css)
        default: css(name + "-" + edge.rawValue, value.css)
        }
    }

    public func pageBreakBefore(_ value: BookStyle.PageBreak) -> Self { css("page-break-before", value.rawValue) }
    public func pageBreakAfter(_ value: BookStyle.PageBreak) -> Self { css("page-break-after", value.rawValue) }
    public func pageBreakInside(_ value: BookStyle.InsideBreak) -> Self { css("page-break-inside", value.rawValue) }
    public func widows(_ lines: Int) -> Self { css("widows", String(max(1, lines))) }
    public func orphans(_ lines: Int) -> Self { css("orphans", String(max(1, lines))) }
}

extension BookStyle {
    public enum WritingMode: String, Sendable {
        case verticalRL = "vertical-rl"
        case verticalLR = "vertical-lr"
        case horizontalTB = "horizontal-tb"
    }
    public enum TextCombine: String, Sendable { case all, none }
    public enum TextEmphasis: String, Sendable { case dot, circle, sesame, triangle, none }
    public enum LineBreak: String, Sendable { case auto, loose, normal, strict, anywhere }
    public enum ObjectFit: String, Sendable { case contain, cover, fill, none, scaleDown = "scale-down" }
    public enum Hyphens: String, Sendable { case auto, manual, none }
    public enum Break: String, Sendable { case auto, avoid, page, left, right, column }
}

extension BookStylable {
    public func writingMode(_ value: BookStyle.WritingMode) -> Self { css("writing-mode", value.rawValue) }
    public func textCombine(_ value: BookStyle.TextCombine) -> Self { css("text-combine-upright", value.rawValue) }
    public func textEmphasis(_ value: BookStyle.TextEmphasis) -> Self { css("text-emphasis", value.rawValue) }
    public func lineBreak(_ value: BookStyle.LineBreak) -> Self { css("line-break", value.rawValue) }
    public func objectFit(_ value: BookStyle.ObjectFit) -> Self { css("object-fit", value.rawValue) }
    public func aspectRatio(_ width: Int, _ height: Int) -> Self {
        guard width > 0, height > 0 else { return self }
        return css("aspect-ratio", "\(width) / \(height)")
    }
    public func hyphens(_ value: BookStyle.Hyphens) -> Self { css("hyphens", value.rawValue) }
    public func breakBefore(_ value: BookStyle.Break) -> Self { css("break-before", value.rawValue) }
    public func breakAfter(_ value: BookStyle.Break) -> Self { css("break-after", value.rawValue) }
    public func breakInside(_ value: BookStyle.InsideBreak) -> Self { css("break-inside", value.rawValue) }
}
