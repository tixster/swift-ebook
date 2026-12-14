#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

extension Note {
    init(text: String, kind: Kind = .footnote, formatted: Bool = false) {
        let blocks: [TextBlock]
        if formatted {
            let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            blocks = lines.split(whereSeparator: { $0.allSatisfy(\.isWhitespace) }).map {
                TextBlock(content: Self.emphasis($0.joined(separator: "\n")))
            }
        } else {
            blocks = [TextBlock(content: [.text(text)])]
        }
        self.init(id: "n-" + UUID().uuidString, blocks: blocks, kind: kind)
    }

    /// Only note bodies interpret emphasis. Keep unmatched markers as literal text.
    private static func emphasis(_ text: String) -> [RichText] {
        var rest = text[...]
        var result: [RichText] = []
        var plain = ""
        var stack: [(marker: String, index: Int)] = []
        func flush() {
            if !plain.isEmpty { result.append(.text(plain)) }
            plain = ""
        }
        while let next = rest.popFirst() {
            if next == "\\", let escaped = rest.first, #"\[]{}^*"#.contains(escaped) {
                plain.append(rest.removeFirst())
            } else if next == "*" {
                let closingPair = rest.hasPrefix("**") && stack.last?.marker == "*" && stack.count == 2
                let marker = rest.first == "*" && !closingPair ? "**" : "*"
                if marker == "**" { rest.removeFirst() }
                flush()
                if stack.last?.marker == marker, let opening = stack.popLast() {
                    let children = Array(result.dropFirst(opening.index + 1))
                    if children.isEmpty {
                        result.append(.text(marker))
                    } else {
                        result.removeSubrange(opening.index...)
                        result.append(marker == "**" ? .bold(children) : .italic(children))
                    }
                } else {
                    if stack.count < 2 { stack.append((marker, result.count)) }
                    result.append(.text(marker))
                }
            } else {
                plain.append(next)
            }
        }
        flush()
        return result
    }
}
