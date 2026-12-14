#if canImport(FoundationEssentials)
    package import FoundationEssentials
#else
    package import Foundation
#endif

/// Directories are decoded publication-relative paths. An empty directory means the publication root.
public struct BookPathLayout: Equatable, Sendable {
    public enum Naming: Sendable {
        case sequential, slug, uuid, contentHash
    }

    public var chapters: String
    public var images: String
    public var stylesheets: String
    public var fonts: String
    public var audio: String
    public var video: String
    public var attachments: String
    public var naming: Naming

    public init(
        chapters: String = "",
        images: String = "images",
        stylesheets: String = "styles",
        fonts: String = "fonts",
        audio: String = "audio",
        video: String = "video",
        attachments: String = "attachments",
        naming: Naming = .sequential
    ) {
        self.chapters = chapters
        self.images = images
        self.stylesheets = stylesheets
        self.fonts = fonts
        self.audio = audio
        self.video = video
        self.attachments = attachments
        self.naming = naming
    }

    package func path(_ directory: String, _ file: String) -> String {
        directory.isEmpty ? file : directory + "/" + file
    }

    package func validate(_ directory: String) throws {
        guard !directory.isEmpty else { return }
        guard !directory.contains("\\"), !directory.contains(":"), !directory.contains("\0"),
            directory.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({
                !$0.isEmpty && $0 != "." && $0 != ".."
            })
        else { throw BookAssetError.invalidResource(directory) }
    }

    /// Nil lets the registry supply its sequential ID as the filename.
    package func stem(label: String, data: Data?) -> String? {
        switch naming {
        case .sequential: return nil
        case .uuid: return UUID().uuidString.lowercased()
        case .slug:
            let words = label.lowercased().split { !$0.isLetter && !$0.isNumber }
            var slug = ""
            var length = 0
            for character in words.joined(separator: "-") {
                length += character.utf8.count
                if length > 220 { break }
                slug.append(character)
            }
            return slug.isEmpty ? nil : slug
        case .contentHash:
            guard let data else { return nil }
            // FNV-1a is stable across launches. Deduplication still compares the original bytes.
            let hash = data.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
            let hex = String(hash, radix: 16)
            return String(repeating: "0", count: 16 - hex.count) + hex
        }
    }
}
