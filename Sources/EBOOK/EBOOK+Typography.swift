public import EBOOKCore
import Foundation

extension EBOOK {
    public struct TypographyOptions: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let smartQuotes = Self(rawValue: 1)
        public static let normalizeDashes = Self(rawValue: 2)
        public static let nonBreakingSpaces = Self(rawValue: 4)
        public static let normalizeEllipsis = Self(rawValue: 8)
        public static let removeRepeatedSpaces = Self(rawValue: 16)
        public static let standard: Self = [
            .smartQuotes, .normalizeDashes, .nonBreakingSpaces, .normalizeEllipsis, .removeRepeatedSpaces,
        ]
    }

    /// Process prose without rewriting code, preserved whitespace, markup attributes, or scripts.
    public func typography(language: LanguageTag? = nil, options: TypographyOptions = .standard) -> Self {
        var copy = self
        let fallback = language?.rawValue ?? metadata.language ?? "und"
        for i in copy.documents.indices where [.xhtml, .html].contains(copy.documents[i].mediaType) {
            var opening = true
            func process(_ element: inout Element, inherited: String) {
                let name = element.localName.lowercased()
                guard
                    !["pre", "code", "kbd", "samp", "script", "style", "math", "svg", "head", "textarea"].contains(
                        name
                    ),
                    element.attributes["xml:space"] != "preserve"
                else { return }
                let locale =
                    language?.rawValue ?? element.attributes["xml:lang"] ?? element.attributes["lang"] ?? inherited
                let russian = locale.lowercased().split(separator: "-").first == "ru"
                if element.tag.breaksText { opening = true }
                for j in element.children.indices {
                    switch element.children[j] {
                    case var .element(child):
                        process(&child, inherited: locale)
                        element.children[j] = .element(child)
                    case var .text(text):
                        func replace(_ pattern: String, _ value: String) {
                            text = text.replacingOccurrences(of: pattern, with: value, options: .regularExpression)
                        }
                        if options.contains(.removeRepeatedSpaces) { replace(" {2,}", " ") }
                        if options.contains(.normalizeEllipsis) { replace(#"(?<!\.)\.{3}(?!\.)"#, "…") }
                        if options.contains(.normalizeDashes) {
                            replace(#"(?m)(^| )-{1,2}(?= )"#, "$1—")
                            replace(#"\b(\d{4})-(\d{4})\b"#, "$1–$2")
                        }
                        if options.contains(.smartQuotes) {
                            text = String(
                                text.map { char -> Character in
                                    guard char == "\"" else { return char }
                                    defer { opening.toggle() }
                                    return russian ? (opening ? "«" : "»") : (opening ? "“" : "”")
                                }
                            )
                        }
                        if options.contains(.nonBreakingSpaces) {
                            if russian {
                                replace(#"(?i)\b(в|во|к|с|у|и|а|о|из|на|по|не|за|от|до|для) (?=\S)"#, "$1\u{a0}")
                            }
                            replace(#"(\d) (?=%|кг\b|км\b|kg\b|km\b)"#, "$1\u{a0}")
                        }
                        element.children[j] = .text(text)
                    default: break
                    }
                }
            }
            process(&copy.documents[i].root, inherited: fallback)
        }
        return copy
    }
}
