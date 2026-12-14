import CBZ
public import EBOOKCore
import EBOOKMarkdown
import EPUB
import FB2
import ZIPFoundation

#if canImport(FoundationEssentials)
    public import FoundationEssentials
    import class Foundation.FileHandle
#else
    public import Foundation
#endif

extension EBOOK {
    /// Detects the container and opens the publication with its native strict reader.
    public init(contentsOf url: URL) throws {
        try self.init(contentsOf: url, as: Self.detectFormat(of: url))
    }

    /// Detects and opens an in-memory publication.
    public init(data: Data) throws {
        try self.init(data: data, as: Self.detectFormat(of: data))
    }

    /// Inspects ZIP contents or the XML root. Markdown accepts a .md or .markdown file or a directory of chapters.
    /// Detection does not validate the entire publication.
    public static func detectFormat(of url: URL) throws -> Format {
        try detectFormat(of: url, limits: .init())
    }

    static func detectFormat(of url: URL, limits: ReadingLimits) throws -> Format {
        if try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeDirectory {
            let chapters = try EBOOKMarkdown.chapterFiles(in: url)
            guard !chapters.isEmpty else { throw Failure.unknownFormat }
            guard chapters.count <= limits.maximumEntries else { throw ReadingLimits.Failure.entryCount }
            return .markdown
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        if FB2.isZIP(try handle.read(upToCount: 4) ?? Data()) {
            return try detectArchive(Archive(url: url, accessMode: .read), limits: limits)
        }
        if limits != ReadingLimits() { try limits.check(handle.seekToEnd()) }
        if ["md", "markdown"].contains(url.pathExtension.lowercased()) { return .markdown }
        return try detectXML(Data(contentsOf: url, options: .mappedIfSafe))
    }

    /// Inspects the XML root or ZIP directory without importing chapters.
    public static func detectFormat(of data: Data) throws -> Format {
        try detectFormat(of: data, limits: .init())
    }

    static func detectFormat(of data: Data, limits: ReadingLimits) throws -> Format {
        if FB2.isZIP(data) { return try detectArchive(Archive(data: data, accessMode: .read), limits: limits) }
        try limits.check(UInt64(data.count))
        return try detectXML(data)
    }

    private static func detectArchive(_ archive: Archive, limits: ReadingLimits) throws -> Format {
        if limits != ReadingLimits() { try limits.checkDirectory(archive.lazy.map(\.uncompressedSize)) }
        if archive["META-INF/container.xml"]?.type == .file { return .epub }
        if archive.contains(where: { $0.type == .file && $0.path.lowercased().hasSuffix(".fb2") }) {
            return .fb2(.zip)
        }
        if archive.contains(where: CBZ.isComicPage) { return .cbz }
        throw Failure.unknownFormat
    }

    private static func detectXML(_ data: Data) throws -> Format {
        guard let root = try? PublicationXML(data: data, scope: .root).root,
            root.matches("FictionBook", in: XMLNamespace.fictionBook)
        else { throw Failure.unknownFormat }
        return .fb2(.xml)
    }

    /// EPUB and FB2 support metadata-only reading. FB2 parsing stops after
    /// the description, so later content is not validated. ZIP entries are decompressed in full.
    public static func readMetadata(from url: URL) throws -> PublicationMetadata {
        switch try detectFormat(of: url) {
        case .markdown, .cbz: return try Self(contentsOf: url).metadata
        case .epub: return try EPUB(contentsOf: url).metadata
        case let .fb2(container):
            let data =
                switch container {
                case .xml: try Data(contentsOf: url, options: .mappedIfSafe)
                case .zip: try FB2.archivedXML(at: url)
                }
            let xml = try PublicationXML(
                data: data,
                scope: .throughChild(name: "description", namespace: XMLNamespace.fictionBook)
            )
            guard xml.root.matches("FictionBook", in: XMLNamespace.fictionBook) else {
                throw FB2.Failure.notFictionBook
            }
            guard xml.root.first("description", in: XMLNamespace.fictionBook) != nil else {
                throw Failure.missingField("description")
            }
            return FB2.publicationMetadata(in: xml.root)
        }
    }

    /// Reads the first embedded cover without building the editable model.
    public static func readCover(from url: URL) throws -> Data? {
        try Reader(contentsOf: url).coverData()
    }

    /// Bytes of the local cover, or nil for a missing or remote cover.
    public func coverData() throws -> Data? {
        guard let id = coverResourceID else { return nil }
        guard let asset = resources.first(where: { $0.id == id }) else { throw Failure.unknownResource(id) }
        guard case let .file(_, data) = asset.source else { return nil }
        return data
    }

    /// Primary chapters in reading order, excluding supplementary documents.
    public var chapters: [Document] { documents.filter { $0.readingOrder == .linear } }

    /// Extracts readable text, with a blank line between documents.
    public func plainText(includingSupplementary: Bool = false) -> String {
        (includingSupplementary ? documents : chapters).map { $0.plainText() }.filter { !$0.isEmpty }.joined(
            separator: "\n\n"
        )
    }
}

extension EBOOK.Document {
    /// Extracts body text with block boundaries and image descriptions, ignoring scripts and styles.
    public func plainText() -> String { DocumentText(root).value }
}
