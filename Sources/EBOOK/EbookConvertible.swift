public import CBZ
public import EBOOKMarkdown
public import EPUB
public import FB2

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

/// Common conversion entry points for native publications. Import EBOOK alongside the native module.
public protocol EbookConvertible {
    func ebook() throws -> EBOOK
}

extension EBOOK: EbookConvertible {
    public func ebook() -> EBOOK { self }
}

extension EPUB: EbookConvertible {
    public func ebook() throws -> EBOOK { try EBOOK(epub: self) }
}

extension FB2: EbookConvertible {
    public func ebook() throws -> EBOOK { try EBOOK(fb2: self) }
}

extension CBZ: EbookConvertible {
    public func ebook() throws -> EBOOK { try EBOOK(cbz: self) }
}

extension EBOOKMarkdown: EbookConvertible {
    public func ebook() throws -> EBOOK { try EBOOK(markdown: self) }
}

extension EbookConvertible {
    public func epub(version: EPUB.Version = .epub3) throws -> EPUB {
        try ebook().epub(version: version, modifiedAt: .now)
    }

    public func fb2() throws -> FB2 { try ebook().fb2() }
    public func cbz() throws -> CBZ { try ebook().cbz() }
    public func markdown(splitting strategy: EBOOK.ChapterSplittingStrategy = .automatic) throws -> EBOOKMarkdown {
        try ebook().ebookMarkdown(splitting: strategy)
    }

    public func convert(to format: EBOOK.Format) throws -> EBOOK.ConversionResult {
        try ebook().convert(to: format)
    }

    @discardableResult
    public func export(to url: URL) throws -> [EBOOK.ConversionWarning] {
        try ebook().export(to: url)
    }

    public func writeMarkdownDirectory(
        to url: URL,
        splitting strategy: EBOOK.ChapterSplittingStrategy = .automatic
    ) throws {
        try ebook().writeMarkdownDirectory(to: url, splitting: strategy)
    }
}
