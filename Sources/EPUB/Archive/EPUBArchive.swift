import EBOOKCore
import ZIPFoundation

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

struct EPUBArchive {
    enum Path {
        static let mimetype = "mimetype"
        static let metadataDirectory = "META-INF"
        static let container = "\(metadataDirectory)/container.xml"
        static let encryption = "\(metadataDirectory)/encryption.xml"
        static let signatures = "\(metadataDirectory)/signatures.xml"
        static let defaultPackage = "package.opf"
        static let coverPage = "cover.xhtml"
        static let reservedRoots: Set<String> = [mimetype, defaultPackage, metadataDirectory.lowercased()]
    }

    static let mimetype = Data(MediaType.epub.utf8)

    static func href(for path: String) -> String {
        PublicationURL.href(for: path)
    }

    static func href(for path: String, relativeTo source: String) -> String {
        PublicationURL.href(for: path, relativeTo: source)
    }

    static func resolve(_ encodedPath: String, relativeTo base: String, allowDirectory: Bool = false) -> String? {
        PublicationURL.resolve(encodedPath, relativeTo: base, allowDirectory: allowDirectory)
    }

    typealias LinkDestination = PublicationURL.LinkDestination

    static func linkDestination(
        _ href: String,
        relativeTo base: String,
        allowDirectory: Bool = false
    ) -> LinkDestination {
        PublicationURL.linkDestination(href, relativeTo: base, allowDirectory: allowDirectory)
    }

    private let source: Archive
    private let entries: [Entry]
    private let files: [String: Entry]

    init(_ archive: Archive, limits: ReadingLimits = .init()) throws {
        if limits != ReadingLimits() {
            try limits.checkDirectory(archive.lazy.map(\.uncompressedSize))
        }
        var files: [String: Entry] = [:]
        let entries = Array(archive)
        for entry in entries where entry.type == .file {
            let path = entry.path(using: .utf8)
            guard files[path] == nil else { throw EPUB.Failure.duplicateArchivePath(path) }
            files[path] = entry
        }
        self.source = archive
        self.entries = entries
        self.files = files
    }

    func contains(_ path: String) -> Bool { files[path] != nil }

    var filePaths: Dictionary<String, Entry>.Keys { files.keys }

    func read(_ path: String) throws -> Data {
        var data = Data()
        try stream(path) { data.append($0) }
        return data
    }

    func stream(_ path: String, consume: (Data) throws -> Void) throws {
        guard let entry = files[path] else { throw EPUB.Failure.missingArchiveEntry(path) }
        var remaining = entry.uncompressedSize
        let checksum = try source.extract(entry) { chunk in
            guard UInt64(chunk.count) <= remaining else { throw ReadingLimits.Failure.resourceSize }
            remaining -= UInt64(chunk.count)
            try consume(chunk)
        }
        guard remaining == 0, checksum == entry.checksum else { throw EPUB.Failure.archiveChecksumMismatch(path) }
    }

    func xml(_ path: String, html: Bool = false) throws -> PublicationXML {
        do {
            return try PublicationXML(data: read(path), html: html)
        } catch let error as PublicationXML.ParseError {
            throw EPUB.Failure.invalidXML(path: path, line: error.line, column: error.column)
        }
    }

    func copy(
        to archive: Archive,
        replacing replacements: [String: Data],
        removing removedPaths: Set<String> = [],
        storing paths: Set<String>,
        compression: CompressionMethod = .deflate
    ) throws {
        try Self.add(Self.mimetype, path: Path.mimetype, compression: .none, to: archive)
        for entry in entries where entry.type == .file {
            let path = entry.path(using: .utf8)
            guard path != Path.mimetype, !removedPaths.contains(path) else { continue }
            let data = try replacements[path] ?? read(path)
            try Self.add(data, path: path, compression: paths.contains(path) ? .none : compression, to: archive)
        }
        for path in replacements.keys.sorted() where !contains(path) && !removedPaths.contains(path) {
            if let data = replacements[path] { try Self.add(data, path: path, compression: compression, to: archive) }
        }
    }

    static func add(_ data: Data, path: String, compression: CompressionMethod = .deflate, to archive: Archive) throws {
        try archive.addEntry(
            with: path,
            type: .file,
            uncompressedSize: Int64(data.count),
            compressionMethod: compression
        ) { position, size in
            let offset = Int(position)
            return data.subdata(in: offset..<offset + size)
        }
    }
}
