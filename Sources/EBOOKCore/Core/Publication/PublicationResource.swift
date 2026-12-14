#if canImport(FoundationEssentials)
    public import FoundationEssentials
    package import Foundation
#else
    public import Foundation
#endif

/// Local publication assets to select. MIME comparisons ignore case and parameters.
public enum ResourceFilter: Equatable, Sendable {
    case all
    case images
    /// Images used by reading content, once per resource in first-use order.
    case illustrations
    case cover
    case fonts
    case audio
    case video
    case stylesheets
    case scripts
    case documents
    case mediaType(PublicationMediaType)

    package func matches(_ type: PublicationMediaType) -> Bool {
        switch self {
        case .all: return true
        case .images, .cover, .illustrations: return type.isImage
        case .fonts: return type.isFont
        case .audio: return type.isAudio
        case .video: return type.isVideo
        case .stylesheets: return type.isStylesheet
        case .scripts: return type.isScript
        case .documents: return type.isDocument
        case let .mediaType(expected): return type.normalized == expected.normalized
        }
    }
}

/// A local resource and a deferred reader for its bytes.
public struct PublicationResource: Sendable {
    public let id: String
    public let mediaType: PublicationMediaType
    /// Unescaped publication path, or nil for embedded FictionBook content.
    public let path: String?
    private let read: @Sendable () throws -> Data
    private var stream: (@Sendable (FileHandle) throws -> Void)?

    package func streaming(_ writer: @escaping @Sendable (FileHandle) throws -> Void) -> Self {
        var copy = self
        copy.stream = writer
        return copy
    }

    package func cached(in cache: ResourceCache) -> Self {
        var copy = Self(id: id, mediaType: mediaType, path: path) { try cache.read(id, load: read) }
        copy.stream = stream
        return copy
    }

    /// Exports to a new file. Native unprotected EPUB entries and FB2 binaries are written in chunks.
    public func write(to url: URL) throws {
        guard let stream else { return try data().write(to: url, options: .withoutOverwriting) }
        let temporary = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        try Data().write(to: temporary, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let handle = try FileHandle(forWritingTo: temporary)
        do {
            try stream(handle)
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }
        try FileManager.default.moveItem(at: temporary, to: url)
    }

    public init(
        id: String,
        mediaType: PublicationMediaType,
        path: String? = nil,
        read: @escaping @Sendable () throws -> Data
    ) {
        self.id = id
        self.mediaType = mediaType
        self.path = path
        self.read = read
    }

    /// Reads the bytes from the publication snapshot. Readers may cache repeated requests.
    public func data() throws -> Data { try read() }

    /// Resolves local paths or binary IDs without merging differently encoded Unicode names.
    package static func ordered(_ resources: [Self], by references: [String]) -> [Self] {
        var index: [[UInt8]: Self] = [:]
        for resource in resources {
            index[Array((resource.path ?? resource.id).utf8)] = resource
        }
        return references.compactMap { index.removeValue(forKey: Array($0.utf8)) }
    }
}

/// A publication with local assets that can be inspected or exported.
public protocol PublicationResourceProviding {
    /// Returns local matches. Illustration selection may parse reading documents.
    func resources(matching filter: ResourceFilter) throws -> [PublicationResource]
}

/// Materialized bytes, independent of the source publication.
public struct ExtractedResource: Sendable, Equatable {
    public let id: String
    public let mediaType: PublicationMediaType
    public let path: String?
    public let data: Data
}

extension PublicationResourceProviding {
    /// Loads all matches into memory. For larger books use the directory overload or individual readers.
    public func extractResources(_ filter: ResourceFilter) throws -> [ExtractedResource] {
        try resources(matching: filter).map {
            try ExtractedResource(id: $0.id, mediaType: $0.mediaType, path: $0.path, data: $0.data())
        }
    }

    /// Writes one resource at a time using numbered filenames and trusted MIME extensions.
    /// Existing files are never replaced. On failure, earlier files remain in the directory.
    public func extractResources(_ filter: ResourceFilter, to directory: URL) throws -> [URL] {
        let matches = try resources(matching: filter)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return try matches.enumerated().map { index, resource in
            let number = String(index + 1)
            let stem = String(repeating: "0", count: max(0, 4 - number.count)) + number
            let url = directory.appendingPathComponent(stem).appendingPathExtension(
                resource.mediaType.fileExtension ?? "bin"
            )
            try resource.write(to: url)
            return url
        }
    }
}
