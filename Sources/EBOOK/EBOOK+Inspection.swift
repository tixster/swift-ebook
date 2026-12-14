public import EBOOKCore
import EPUB
import FB2

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EBOOK {
    public enum InspectionField: Hashable, Sendable {
        case metadata, cover, chapterCount
    }

    public struct Inspection: Sendable {
        public let format: Format
        public let metadata: PublicationMetadata?
        public let cover: Data?
        public let chapterCount: Int?

        public var title: String? { metadata?.title }
        public var authors: [String] { metadata?.authors ?? [] }
        public var language: String? { metadata?.language }
    }

    /// Opens one native reader. Use readMetadata(from:) for a partial FB2 description parse.
    public static func inspect(
        _ url: URL,
        including fields: Set<InspectionField> = [.metadata, .cover, .chapterCount],
        limits: ReadingLimits = .init()
    ) throws -> Inspection {
        try Reader(contentsOf: url, options: .init(limits: limits)).inspect(including: fields)
    }

    /// Inspects a publication in memory without importing editable chapters.
    public static func inspect(
        _ data: Data,
        including fields: Set<InspectionField> = [.metadata, .cover, .chapterCount],
        limits: ReadingLimits = .init()
    ) throws -> Inspection {
        try Reader(data: data, options: .init(limits: limits)).inspect(including: fields)
    }
}

extension EBOOK.Reader {
    public func inspect(
        including fields: Set<EBOOK.InspectionField> = [.metadata, .cover, .chapterCount]
    ) throws -> EBOOK.Inspection {
        try .init(
            format: format,
            metadata: fields.contains(.metadata) ? metadata : nil,
            cover: fields.contains(.cover) ? coverData() : nil,
            chapterCount: fields.contains(.chapterCount) ? chapters.count : nil
        )
    }

    /// Returns the first embedded cover, or nil for a remote or missing cover.
    public func coverData() throws -> Data? {
        switch source {
        case let .epub(book):
            guard let image = book.coverImage, case .archive = image.location else { return nil }
            return try book.resourceData(id: image.id)
        case let .fb2(book):
            guard let id = book.coverImageReferences.compactMap(EBOOK.fragmentID).first else { return nil }
            return try book.resourceData(id: id)
        }
    }
}
