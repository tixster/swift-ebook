public import EBOOKCore
import EPUB
import FB2
public import Foundation
import ZIPFoundation

extension EBOOK {
    /// Detects the container and opens the publication with its native strict reader.
    public init(contentsOf url: URL) throws {
        try self.init(contentsOf: url, as: Self.detectFormat(of: url))
    }

    /// Detects and opens an in-memory publication.
    public init(data: Data) throws {
        try self.init(data: data, as: Self.detectFormat(of: data))
    }

    /// Inspects the XML root or archive contents independently of the filename.
    /// Detection does not validate the entire publication.
    public static func detectFormat(of url: URL) throws -> Format {
        try detectFormat(of: url, limits: .init())
    }

    static func detectFormat(of url: URL, limits: ReadingLimits) throws -> Format {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        if FB2.isZIP(try handle.read(upToCount: 4) ?? Data()) {
            return try detectArchive(Archive(url: url, accessMode: .read), limits: limits)
        }
        if limits != ReadingLimits() { try limits.check(handle.seekToEnd()) }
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
        throw Failure.unknownFormat
    }

    private static func detectXML(_ data: Data) throws -> Format {
        guard let root = try? PublicationXML(data: data, scope: .root).root,
            root.matches("FictionBook", in: XMLNamespace.fictionBook)
        else { throw Failure.unknownFormat }
        return .fb2(.xml)
    }

    /// Reads package metadata without importing the book. FB2 parsing stops after
    /// the description, so later content is not validated. ZIP entries are decompressed in full.
    public static func readMetadata(from url: URL) throws -> PublicationMetadata {
        switch try detectFormat(of: url) {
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
        switch try detectFormat(of: url) {
        case .epub:
            let book = try EPUB(contentsOf: url)
            guard let image = book.coverImage, case .archive = image.location else { return nil }
            return try book.resourceData(id: image.id)
        case .fb2:
            let book = try FB2(contentsOf: url)
            guard let id = book.coverImageReferences.compactMap(fragmentID).first else { return nil }
            return try book.resourceData(id: id)
        }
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
    public func plainText() -> String {
        var lines: [String] = []
        var line = ""
        func flush() {
            let text = line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if !text.isEmpty { lines.append(text) }
            line = ""
        }
        func visit(_ node: EBOOK.Node) {
            guard let element = node.element else {
                line += node.text
                return
            }
            if element.attributes["hidden"] != nil || element.attributes["aria-hidden"] == "true" { return }
            switch element.localName.lowercased() {
            case "head", "script", "style", "template": return
            case "img": line += element.attributes["alt"] ?? ""
            case "br", "hr", "empty-line": flush()
            case "p", "v", "subtitle", "text-author", "div", "section", "article", "aside", "header", "footer", "li",
                "blockquote", "pre",
                "h1", "h2", "h3", "h4", "h5", "h6", "tr", "figcaption", "dt", "dd", "title", "desc":
                flush()
                element.children.forEach(visit)
                flush()
            case "td", "th":
                element.children.forEach(visit)
                line += " "
            default: element.children.forEach(visit)
            }
        }
        visit(.element(root[child: "body"] ?? root))
        flush()
        return lines.joined(separator: "\n")
    }
}
