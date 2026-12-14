public import EBOOKCore

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

extension EBOOK {
    public func addingStylesheet(_ sheet: BookStylesheet, to chapterID: String? = nil) throws -> Self {
        try addingStylesheet(sheet.css, to: chapterID)
    }
}

extension EBOOK.Builder {
    @discardableResult
    public func addStylesheet(_ sheet: BookStylesheet, to chapterID: String? = nil) throws -> Self {
        try addStylesheet(sheet.css, to: chapterID)
    }
}

extension EBOOK {
    /// Converts repeated inline declarations into shared classes. This changes CSS specificity.
    public func extractingRepeatedStyles(minimumOccurrences: Int = 2) throws -> Self {
        var copy = self
        _ = try copy.extractStyles(minimumOccurrences: minimumOccurrences)
        return copy
    }

    mutating func extractStyles(minimumOccurrences: Int) throws -> Int {
        var styles = RepeatedStyles()
        for item in resources where item.mediaType.isStylesheet {
            if case let .file(_, bytes) = item.source { styles.reserve(css: String(decoding: bytes, as: UTF8.self)) }
        }
        let indices = documents.indices.filter { documents[$0].mediaType == .xhtml }
        for i in indices { styles.collect(documents[i].root) }
        styles.generate(minimumOccurrences: minimumOccurrences)
        guard !styles.classes.isEmpty else { return 0 }
        let sheet = try register(.init(styles.stylesheet.css.utf8), type: .css, kind: .attachment)
        for i in indices {
            if documents[i].root.extractStyles(styles) { try linkStylesheets(in: i, ids: [sheet.id]) }
        }
        return styles.classes.count
    }
}

private extension EBOOK.Element {
    mutating func extractStyles(_ styles: RepeatedStyles) -> Bool {
        var changed = false
        if let names = styles.replacement(attributes) {
            attributes["class"] = names
            attributes["style"] = nil
            changed = true
        }
        for i in children.indices {
            guard var child = children[i].element, child.extractStyles(styles) else { continue }
            children[i] = .element(child)
            changed = true
        }
        return changed
    }
}

extension EBOOK.Element: BookMarkup {
    public var markupAttributes: [String: String] { attributes }
    public func replacingAttributes(_ values: [String: String]) -> Self {
        var copy = self
        copy.attributes = values
        return copy
    }
}
