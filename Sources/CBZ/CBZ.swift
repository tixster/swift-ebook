@_exported public import EBOOKCore
package import ZIPFoundation

#if canImport(FoundationEssentials)
    public import FoundationEssentials
    import Foundation
#else
    public import Foundation
#endif

public struct CBZ: Sendable {
    public enum Failure: Error {
        case unknownFormat
        case invalidResource(String)
        case missingField(String)
    }
    public struct Page: Sendable {
        public let data: Data
        public let mediaType: PublicationMediaType

        public init(data: Data) throws {
            guard let type = PublicationMediaType.detect(from: data), type.isRaster, type.fileExtension != nil
            else { throw Failure.invalidResource("page") }
            self.data = data
            mediaType = type
        }
    }
    /// Authoring metadata for conversion. The page-only archive does not serialize it.
    public var metadata = PublicationMetadata()
    public var pages: [Page]
    public init(pages: [Page]) { self.pages = pages }

    package static func isComicPage(_ entry: Entry) -> Bool {
        guard entry.type == .file,
            !entry.path.split(separator: "/").contains(where: {
                $0.hasPrefix(".") || $0 == "__MACOSX"
            })
        else { return false }
        return PublicationMediaType(fileExtension: (entry.path as NSString).pathExtension)?.isRaster == true
    }

    /// Reads raster pages in numeric path order. Archive paths never become file system paths.
    public init(data: Data, limits: ReadingLimits = .init()) throws {
        let archive = try Archive(data: data, accessMode: .read)
        try limits.checkDirectory(archive.lazy.map(\.uncompressedSize))
        let pages = archive.filter(Self.isComicPage).sorted {
            $0.path.compare($1.path, options: [.numeric, .forcedOrdering]) == .orderedAscending
        }
        guard !pages.isEmpty else { throw Failure.unknownFormat }
        self.pages = []
        for entry in pages {
            var bytes = Data()
            let crc = try archive.extract(entry) { chunk in
                guard UInt64(bytes.count) + UInt64(chunk.count) <= entry.uncompressedSize else {
                    throw ReadingLimits.Failure.resourceSize
                }
                bytes.append(chunk)
            }
            guard crc == entry.checksum, UInt64(bytes.count) == entry.uncompressedSize else {
                throw Failure.invalidResource(entry.path)
            }
            self.pages.append(try Page(data: bytes))
        }
    }

    public init(contentsOf url: URL, limits: ReadingLimits = .init()) throws {
        try self.init(data: Data(contentsOf: url, options: .mappedIfSafe), limits: limits)
        metadata.title = url.deletingPathExtension().lastPathComponent
    }

    public func write(to url: URL, compression: PublicationCompression = .stored) throws {
        try data(compression: compression).write(to: url, options: .atomic)
    }

    public func data(compression: PublicationCompression = .stored) throws -> Data {
        let archive = try Archive(accessMode: .create)
        for (index, page) in pages.enumerated() {
            let bytes = page.data
            let count = index + 1
            guard let ext = page.mediaType.fileExtension else { throw Failure.invalidResource("page") }
            try archive.addEntry(
                with: String(format: "%06d", count) + "." + ext,
                type: .file,
                uncompressedSize: Int64(bytes.count),
                compressionMethod: compression == .stored ? .none : .deflate
            ) { offset, size in
                bytes.subdata(in: Int(offset)..<(Int(offset) + size))
            }
        }
        guard !pages.isEmpty, let data = archive.data else { throw Failure.missingField("pages") }
        return data
    }
}
