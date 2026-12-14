public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension CBZ {
    public func addingPage(_ page: Page) -> Self {
        var copy = self
        copy.pages.append(page)
        return copy
    }

    public func addingPage(data: Data) throws -> Self { try addingPage(Page(data: data)) }

    /// A CBZ chapter is a sequence of raster pages. Reject prose instead of silently dropping it.
    public func addingChapter(_ chapter: BookChapter) throws -> Self {
        var copy = self
        copy.pages += try Self.pages(for: chapter)
        return copy
    }

    public func addingChapter(id: String? = nil, title: String, blocks: [BookBlock]) throws -> Self {
        try addingChapter(.init(id: id, title: title, blocks: blocks))
    }

    public func addingChapter(
        id: String? = nil,
        title: String,
        @BookBlockBuilder blocks: () -> [BookBlock]
    ) throws -> Self {
        try addingChapter(id: id, title: title, blocks: blocks())
    }

    public init(metadata: PublicationMetadata, chapters: [BookChapter]) throws {
        self.init(pages: try chapters.flatMap(Self.pages))
        self.metadata = metadata
    }

    public init(title: String, language: LanguageTag, authors: [String] = [], chapters: [BookChapter]) throws {
        try self.init(metadata: .init(title: title, authors: authors, language: language), chapters: chapters)
    }

    /// Set the first page, which serves as the CBZ cover.
    public func settingCover(data: Data) throws -> Self {
        var copy = self
        let page = try Page(data: data)
        if copy.pages.isEmpty { copy.pages.append(page) } else { copy.pages[0] = page }
        return copy
    }

    private static func pages(for chapter: BookChapter) throws -> [Page] {
        var result: [Page] = []
        func visit(_ blocks: [BookBlock]) throws {
            for block in blocks {
                switch block.baseBlock {
                case let .embeddedImage(bytes, _, _, _): result.append(try Page(data: bytes))
                case let .section(_, children): try visit(children)
                default: throw BookAssetError.invalidChapter(chapter.id ?? chapter.title)
                }
            }
        }
        try visit(chapter.blocks)
        guard !result.isEmpty else { throw Failure.missingField("pages") }
        return result
    }

    public final class Builder {
        private var comic: CBZ
        public init(editing comic: CBZ = .init(pages: [])) { self.comic = comic }
        public convenience init(metadata: PublicationMetadata) {
            self.init()
            comic.metadata = metadata
        }
        public convenience init(title: String, authors: [String] = [], language: LanguageTag = "und") {
            self.init(metadata: .init(title: title, authors: authors, language: language))
        }
        @discardableResult public func setCover(data: Data) throws -> Self {
            comic = try comic.settingCover(data: data)
            return self
        }
        @discardableResult public func addPage(_ page: Page) -> Self {
            comic.pages.append(page)
            return self
        }
        @discardableResult public func addPage(data: Data) throws -> Self {
            try addPage(Page(data: data))
        }
        @discardableResult public func addChapter(_ chapter: BookChapter) throws -> Self {
            comic.pages += try CBZ.pages(for: chapter)
            return self
        }
        @discardableResult public func addChapter(id: String? = nil, title: String, blocks: [BookBlock]) throws -> Self
        {
            try addChapter(.init(id: id, title: title, blocks: blocks))
        }
        @discardableResult public func addChapter(
            id: String? = nil,
            title: String,
            @BookBlockBuilder blocks: () -> [BookBlock]
        ) throws -> Self {
            try addChapter(id: id, title: title, blocks: blocks())
        }
        public func build() throws -> CBZ {
            guard !comic.pages.isEmpty else { throw Failure.missingField("pages") }
            return comic
        }
    }
}
