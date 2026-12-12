public import EBOOKCore
import ZIPFoundation

#if canImport(FoundationEssentials)
    public import FoundationEssentials
    import class Foundation.FileHandle
#else
    public import Foundation
#endif

extension FB2 {
    /// Opens an FB2 XML file or selects an FB2 entry from a file-backed ZIP archive.
    ///
    /// - Parameters:
    ///   - url: URL to read from or write to.
    ///   - mode: Reading or validation mode to apply to the operation.
    ///   - archiveEntry: Path to the FictionBook entry inside the ZIP archive.
    ///   - limits: Limits on raw XML size or ZIP entry counts and uncompressed sizes.
    public init(
        contentsOf url: URL,
        mode: ReadingMode = .strict,
        archiveEntry: String? = nil,
        limits: ReadingLimits = .init()
    ) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let signature = try handle.read(upToCount: 4) ?? Data()
        if Self.isZIP(signature) {
            let archive = try Archive(url: url, accessMode: .read)
            try self.init(xmlData: Self.extractBook(from: archive, path: archiveEntry, limits: limits), mode: mode)
        } else {
            guard archiveEntry == nil else { throw Failure.archiveEntryRequiresZIP }
            if limits != ReadingLimits() { try limits.check(handle.seekToEnd()) }
            try self.init(xmlData: Data(contentsOf: url, options: .mappedIfSafe), mode: mode)
        }
    }

    /// Opens raw FB2 XML or ZIP data. An archive containing several books requires an explicit entry path.
    ///
    /// - Parameters:
    ///   - data: Bytes of the publication or resource being read or stored.
    ///   - mode: Reading or validation mode to apply to the operation.
    ///   - archiveEntry: Path to the FictionBook entry inside the ZIP archive.
    ///   - limits: Limits on raw XML size or ZIP entry counts and uncompressed sizes.
    public init(
        data: Data,
        mode: ReadingMode = .strict,
        archiveEntry: String? = nil,
        limits: ReadingLimits = .init()
    ) throws {
        if Self.isZIP(data) {
            let archive = try Archive(data: data, accessMode: .read)
            try self.init(xmlData: Self.extractBook(from: archive, path: archiveEntry, limits: limits), mode: mode)
        } else {
            guard archiveEntry == nil else { throw Failure.archiveEntryRequiresZIP }
            try limits.check(UInt64(data.count))
            try self.init(xmlData: data, mode: mode)
        }
    }

    /// - Parameters:
    ///   - container: Plain XML or ZIP packaging for the serialized document.
    ///   - compression: ZIP entry compression, ignored for raw XML.
    public func data(container: Container = .xml, compression: PublicationCompression = .deflate) throws -> Data {
        let xml = try serializedXML()
        switch container {
        case .xml:
            return xml
        case .zip:
            let archive = try Archive(accessMode: .create)
            try archive.addEntry(
                with: "book.fb2",
                type: .file,
                uncompressedSize: Int64(xml.count),
                compressionMethod: compression == .stored ? .none : .deflate
            ) { position, size in
                let offset = Int(position)
                return xml.subdata(in: offset..<offset + size)
            }
            guard let data = archive.data else { throw Failure.invalidArchiveOutput }
            return data
        }
    }

    /// - Parameters:
    ///   - url: URL to read from or write to.
    ///   - container: Plain XML or ZIP packaging for the serialized document.
    ///   - compression: ZIP entry compression, ignored for raw XML.
    public func write(to url: URL, container: Container = .xml, compression: PublicationCompression = .deflate) throws {
        try data(container: container, compression: compression).write(to: url, options: .atomic)
    }
}

// MARK: - Private implementation

extension FB2 {
    package static func isZIP(_ data: Data) -> Bool {
        switch Array(data.prefix(4)) {
        case [0x50, 0x4B, 0x03, 0x04], [0x50, 0x4B, 0x05, 0x06]: true
        default: false
        }
    }

    package static func archivedXML(at url: URL) throws -> Data {
        try extractBook(from: Archive(url: url, accessMode: .read), path: nil)
    }

    private static func extractBook(
        from archive: Archive,
        path: String?,
        limits: ReadingLimits = .init()
    ) throws -> Data {
        if limits != ReadingLimits() {
            try limits.checkDirectory(archive.lazy.map(\.uncompressedSize))
        }
        let candidates = archive.filter { $0.type == .file && $0.path.lowercased().hasSuffix(".fb2") }
        let entry: Entry
        if let path {
            let matches = candidates.filter { $0.path == path }
            guard let match = matches.first else { throw Failure.archiveEntryNotFound(path) }
            guard matches.count == 1 else { throw Failure.duplicateArchiveEntry(path) }
            entry = match
        } else {
            guard let first = candidates.first else { throw Failure.noBookInArchive }
            guard candidates.count == 1 else {
                throw Failure.archiveSelectionRequired(Set(candidates.map(\.path)).sorted())
            }
            entry = first
        }
        var data = Data()
        let checksum = try archive.extract(entry) { chunk in
            guard UInt64(data.count) + UInt64(chunk.count) <= entry.uncompressedSize else {
                throw ReadingLimits.Failure.resourceSize
            }
            data.append(chunk)
        }
        guard checksum == entry.checksum else { throw Failure.archiveChecksumMismatch(entry.path) }
        return data
    }
}
