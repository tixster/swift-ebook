import ZIPFoundation

#if canImport(FoundationEssentials)
    public import FoundationEssentials
    import class Foundation.FileManager
#else
    public import Foundation
#endif

extension EPUB {
    public func data() throws -> Data {
        let archive = try Archive(accessMode: .create)
        try writeArchive(to: archive)
        guard let data = archive.data else { throw Failure.invalidArchiveOutput }
        return data
    }

    /// Writes a replacement archive atomically, including when the destination is the source URL.
    ///
    /// - Parameters:
    ///   - url: URL to read from or write to.
    public func write(to url: URL) throws {
        let manager = FileManager.default
        let temporary = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: temporary, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: temporary) }

        let stagingURL = temporary.appendingPathComponent("publication.epub")
        do {
            let archive = try Archive(url: stagingURL, accessMode: .create)
            try writeArchive(to: archive)
        }
        try Data(contentsOf: stagingURL, options: .mappedIfSafe).write(to: url, options: .atomic)
    }
}
