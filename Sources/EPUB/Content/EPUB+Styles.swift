public import EBOOKCore

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

extension EPUB {
    public func addingStylesheet(_ sheet: BookStylesheet, to chapterID: String? = nil) throws -> Self {
        try addingStylesheet(sheet.css, to: chapterID)
    }
}

extension EPUB.Builder {
    @discardableResult
    public func addStylesheet(_ sheet: BookStylesheet) throws -> Self {
        try addStylesheet(css: sheet.css)
    }
}

extension EPUB {
    /// Extracts repeated declarations from local XHTML spine items. Class rules have lower specificity than inline CSS.
    public func extractingRepeatedStyles(minimumOccurrences: Int = 2) throws -> Self {
        var styles = RepeatedStyles()
        for item in try resources(matching: .stylesheets) {
            styles.reserve(css: String(decoding: try item.data(), as: UTF8.self))
        }
        var ids: [String] = []
        for entry in xhtmlReadingOrder {
            guard let item = resourcesByID[entry.resourceID], case .archive = item.location,
                item.publicationMediaType == .xhtml, item.id != navigationDocument?.id
            else { continue }
            ids.append(item.id)
            styles.collect(try PublicationXML(data: resourceData(id: item.id)).root)
        }
        styles.generate(minimumOccurrences: minimumOccurrences)
        guard !styles.classes.isEmpty else { return self }
        return try edit { editor in
            let assets = editor.registry(for: self)
            let sheet = try assets.register(.init(styles.stylesheet.css.utf8), type: .css)
            try editor.install(assets)
            for id in ids {
                let xml = try PublicationXML(data: resourceData(id: id))
                var changed = false
                func apply(_ element: PublicationXML.Element) throws {
                    if let names = styles.replacement(element.attributes) {
                        try element.setAttribute("class", to: names)
                        try element.setAttribute("style", to: nil)
                        changed = true
                    }
                    for child in element.elements { try apply(child) }
                }
                try apply(xml.root)
                guard changed else { continue }
                try editor.replaceResourceData(id: id, with: xml.serialized())
                try editor.linkStyle(sheet, in: id, book: self)
            }
        }
    }
}
