package import EBOOKCore

#if canImport(FoundationEssentials)
    package import FoundationEssentials
#else
    package import Foundation
#endif

extension EBOOKMarkdown {
    /// Versioned JSON representation of publication metadata. Cover bytes stay outside the JSON.
    private struct DirectoryMetadata: Codable {
        let version: Int
        let fields: [String: [String]]
        let contributors: [PublicationMetadata.Contributor]
        let series: [PublicationMetadata.Series]
        let additional: [PublicationMetadata.MetadataEntry]
        let vocabularies: [String: String]
        let cover: String?
        let coverAttributes: [String: String]
        let pageProgressionDirection: String?

        func publication() throws -> PublicationMetadata {
            guard version == 1 else { throw CocoaError(.fileReadCorruptFile) }
            var metadata = PublicationMetadata()
            metadata.fields = [:]
            for (key, values) in fields {
                guard let field = PublicationMetadata.Field(rawValue: key) else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                metadata.fields[field] = values
            }
            metadata.contributors = contributors
            metadata.series = series
            metadata.additional = additional
            metadata.vocabularies = vocabularies
            return metadata
        }
    }

    /// Return the cover path so chapter illustrations can reuse the same file.
    package static func writeDirectoryMetadata(
        _ metadata: PublicationMetadata,
        cover: Data?,
        coverAttributes: [String: String],
        pageProgressionDirection: String?,
        to directory: URL
    ) throws -> String? {
        var path: String?
        if let cover {
            guard let type = PublicationMediaType.detect(from: cover), type.isImage, let ext = type.fileExtension else {
                throw BookAssetError.invalidResource("cover")
            }
            let name = "images/cover." + ext
            try cover.write(to: directory.appendingPathComponent(name), options: .withoutOverwriting)
            path = name
        }
        let manifest = DirectoryMetadata(
            version: 1,
            fields: Dictionary(uniqueKeysWithValues: metadata.fields.map { ($0.key.rawValue, $0.value) }),
            contributors: metadata.contributors,
            series: metadata.series,
            additional: metadata.additional,
            vocabularies: metadata.vocabularies,
            cover: path,
            coverAttributes: coverAttributes,
            pageProgressionDirection: pageProgressionDirection
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(manifest).write(
            to: directory.appendingPathComponent("metadata.json"),
            options: .withoutOverwriting
        )
        return path
    }

    package init(directory: URL, limits: inout ReadingLimits) throws {
        guard directory.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let files = try Self.chapterFiles(in: directory)
        for file in files { try limits.reserveMarkdownFile(file) }
        try self.init(files: files)
        let url = directory.appendingPathComponent("metadata.json")
        let manager = FileManager.default
        guard manager.fileExists(atPath: url.path) else {
            metadata.title = directory.lastPathComponent
            return
        }
        guard try manager.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeRegular else {
            throw BookAssetError.invalidResource("metadata.json")
        }
        try limits.reserveMarkdownFile(url)
        let manifest = try JSONDecoder().decode(DirectoryMetadata.self, from: Data(contentsOf: url))
        metadata = try manifest.publication()
        pageProgressionDirection = manifest.pageProgressionDirection
        if let path = manifest.cover {
            let images = directory.appendingPathComponent("images")
            let url = directory.appendingPathComponent(path)
            guard path == "images/cover." + url.pathExtension,
                try manager.attributesOfItem(atPath: images.path)[.type] as? FileAttributeType == .typeDirectory,
                try manager.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeRegular
            else { throw BookAssetError.invalidResource(path) }
            try limits.reserveMarkdownFile(url)
            let data = try Data(contentsOf: url)
            guard PublicationMediaType.detect(from: data)?.isImage == true else {
                throw BookAssetError.invalidResource(path)
            }
            coverData = data
            coverPath = path
            coverAttributes = manifest.coverAttributes
        }
    }
}

extension ReadingLimits {
    package mutating func reserveMarkdownFile(_ url: URL) throws {
        guard maximumEntries > 0 else { throw Failure.entryCount }
        guard let size = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? UInt, size <= Int.max
        else {
            throw Failure.resourceSize
        }
        try check(UInt64(size))
        maximumEntries -= 1
        maximumTotalBytes -= Int(size)
    }
}
