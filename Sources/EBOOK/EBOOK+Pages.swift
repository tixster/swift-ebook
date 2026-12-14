public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EBOOK {
    public enum IllustrationLayout: Sendable { case continuous, onePerPage, fixedLayout }

    public struct Illustration: Sendable {
        public let data: Data
        public let alternativeText: String
        public let caption: String?
        public init(data: Data, alternativeText: String = "", caption: String? = nil) {
            self.data = data
            self.alternativeText = alternativeText
            self.caption = caption
        }
    }

    public func applyingTheme(_ theme: BookTheme) throws -> Self {
        try addingStylesheet(theme.stylesheet)
    }
}

extension EBOOK.Builder {
    @discardableResult public func applyTheme(_ theme: BookTheme) throws -> Self {
        try addStylesheet(theme.stylesheet)
    }

    /// Add a visible page in reading order. Its navigation label is independent of its heading.
    @discardableResult public func addPage(
        id: String? = nil,
        title: String,
        semantic: BookSemantic,
        includeTitleHeading: Bool = true,
        blocks: [BookBlock]
    ) throws -> Self {
        let index = book.documents.count
        var next = try book.addingChapter(
            id: id,
            title: title,
            includeTitleHeading: includeTitleHeading,
            blocks: blocks
        )
        next.documents[index].root[child: .body]?.attributes["class"] = semantic.rawValue
        next.documents[index].root[child: .body]?.attributes["epub:type"] = semantic.rawValue
        book = next
        return self
    }

    @discardableResult public func addTitlePage(
        id: String? = nil,
        cover: Data? = nil,
        title: String? = nil,
        author: String? = nil,
        illustrator: String? = nil
    ) throws -> Self {
        guard let title = title ?? book.metadata.title else { throw EBOOK.Failure.missingField("title") }
        var blocks: [BookBlock] = []
        if let cover { blocks.append(.image(data: cover, alternativeText: title).class("cover")) }
        blocks.append(.paragraph(title).class("title"))
        let author = author ?? book.metadata.authors.joined(separator: ", ")
        if !author.isEmpty { blocks.append(.paragraph(author).class("author")) }
        if let illustrator { blocks.append(.paragraph(illustrator).class("illustrator")) }
        return try addPage(id: id, title: title, semantic: .titlepage, includeTitleHeading: false, blocks: blocks)
    }

    @discardableResult public func addCredits(
        id: String? = nil,
        title: String = "Credits",
        entries: [(role: String, name: String)]
    ) throws -> Self {
        try addPage(
            id: id,
            title: title,
            semantic: .credits,
            blocks: entries.map {
                .paragraph([.bold([.text($0.role)]), .text(" — " + $0.name)])
            }
        )
    }

    @discardableResult public func addCredits(
        id: String? = nil,
        title: String = "Credits",
        author: String,
        translator: String? = nil,
        editor: String? = nil,
        illustrator: String? = nil
    ) throws -> Self {
        let people: [(String, String?)] = [
            ("Author", author), ("Translator", translator), ("Editor", editor), ("Illustrator", illustrator),
        ]
        return try addCredits(
            id: id,
            title: title,
            entries: people.compactMap { role, value in value.map { (role, $0) } }
        )
    }

    @discardableResult public func addGlossary(
        id: String? = nil,
        title: String = "Glossary",
        entries: [(term: String, definition: String)]
    ) throws -> Self {
        try addPage(
            id: id,
            title: title,
            semantic: .glossary,
            blocks: entries.map {
                .paragraph([.bold([.text($0.term)]), .text(" — " + $0.definition)])
            }
        )
    }

    @discardableResult public func addDedication(
        id: String? = nil,
        title: String = "Dedication",
        blocks: [BookBlock]
    ) throws -> Self {
        try addPage(id: id, title: title, semantic: .dedication, blocks: blocks)
    }

    @discardableResult public func addEpigraph(
        id: String? = nil,
        title: String = "Epigraph",
        blocks: [BookBlock]
    ) throws -> Self {
        try addPage(id: id, title: title, semantic: .epigraph, blocks: blocks)
    }

    @discardableResult public func addCopyright(
        id: String? = nil,
        title: String = "Copyright",
        blocks: [BookBlock]
    ) throws -> Self {
        try addPage(id: id, title: title, semantic: .copyrightPage, blocks: blocks)
    }

    @discardableResult public func addPreface(
        id: String? = nil,
        title: String = "Preface",
        blocks: [BookBlock]
    ) throws -> Self {
        try addPage(id: id, title: title, semantic: .preface, blocks: blocks)
    }

    @discardableResult public func addAfterword(
        id: String? = nil,
        title: String = "Afterword",
        blocks: [BookBlock]
    ) throws -> Self {
        try addPage(id: id, title: title, semantic: .afterword, blocks: blocks)
    }

    @discardableResult public func addAboutAuthor(
        id: String? = nil,
        title: String = "About the author",
        blocks: [BookBlock]
    ) throws -> Self {
        try addPage(id: id, title: title, semantic: .contributors, blocks: blocks)
    }

    @discardableResult public func addIllustrations(
        id: String? = nil,
        title: String,
        images: [Data],
        layout: EBOOK.IllustrationLayout = .onePerPage
    ) throws -> Self {
        try addIllustrations(id: id, title: title, illustrations: images.map { .init(data: $0) }, layout: layout)
    }

    /// Page layouts create separate linear documents with one shared contents entry.
    /// The fixed viewport is derived from the original raster image.
    @discardableResult public func addIllustrations(
        id: String? = nil,
        title: String,
        illustrations: [EBOOK.Illustration],
        layout: EBOOK.IllustrationLayout = .onePerPage
    ) throws -> Self {
        guard !illustrations.isEmpty else { throw EBOOK.Failure.missingField("illustrations") }
        var next = book
        let base = id ?? next.nextChapterID(explicitPath: nil)
        let groups = layout == .continuous ? [illustrations] : illustrations.map { [$0] }
        let style = BookStyle().display(.block).margin(.horizontal, .auto).maxWidth(.percent(100)).objectFit(.contain)
        let imageStyle: BookStyle =
            switch layout {
            case .continuous: style
            case .onePerPage: style.maxHeight(.vh(95))
            case .fixedLayout: style.width(.percent(100)).height(.percent(100))
            }
        let sheet = BookStylesheet().rule(.class("illustration"), style: imageStyle)
            .rule(.body, style: BookStyle().margin(.all, .px(0)).textAlignment(.center))
        for (index, group) in groups.enumerated() {
            let pageID = index == 0 ? base : "\(base)-\(index + 1)"
            var blocks: [BookBlock] = []
            for image in group {
                blocks.append(.image(data: image.data, alternativeText: image.alternativeText).class("illustration"))
                if let caption = image.caption { blocks.append(.paragraph(caption).class("caption")) }
            }
            let position = next.documents.count
            next = try next.addingChapter(id: pageID, title: title, includeTitleHeading: false, blocks: blocks)
            if index > 0 { next.navigation.removeLast() }
            next.documents[position].root[child: .body]?.attributes["class"] = "illustrations"
            if layout == .fixedLayout {
                guard let size = ImageInfo(data: group[0].data), group[0].caption == nil else {
                    throw EBOOK.Failure.invalidDocument(pageID)
                }
                let viewport = "width=\(size.width), height=\(size.height)"
                let meta = EBOOK.Element(.meta, attributes: ["name": "viewport", "content": viewport])
                next.documents[position].root[child: .head]?.children.append(.element(meta))
                next.documents[position].root[child: .body]?.attributes["style"] =
                    "width: \(size.width)px; height: \(size.height)px"
                next.documents[position].fixedPage = true
            }
            next = try next.addingStylesheet(sheet, to: pageID)
        }
        book = next
        return self
    }
}
