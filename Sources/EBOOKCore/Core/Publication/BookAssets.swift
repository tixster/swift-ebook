public import Foundation

/// A format-independent input for chapter creation.
public struct BookChapter: Equatable, Sendable {
    /// An omitted ID is assigned by the destination book when the chapter is added.
    public var id: String?
    public var title: String
    /// Insert the title before the content unless the first block is already a heading.
    public var includeTitleHeading: Bool
    public var blocks: [BookBlock]

    public init(id: String? = nil, title: String, includeTitleHeading: Bool = true, blocks: [BookBlock]) {
        self.id = id
        self.title = title
        self.includeTitleHeading = includeTitleHeading
        self.blocks = blocks
    }

    package var displayBlocks: [BookBlock] {
        if case .heading = blocks.first { return blocks }
        guard includeTitleHeading, title.contains(where: { !$0.isWhitespace }) else { return blocks }
        return [.heading(title)] + blocks
    }

    /// Explicit IDs take precedence even when they occur later in the input array.
    package static func assigningIDs(_ chapters: [Self], path: (String) -> String? = { _ in nil }) -> [Self] {
        let registry = BookAssets()
        for id in chapters.compactMap(\.id) { registry.reserve(id, path: path(id)) }
        return chapters.map { chapter in
            guard chapter.id == nil else { return chapter }
            let id = registry.nextChapterID(path: path)
            registry.reserve(id, path: path(id))
            var resolved = chapter
            resolved.id = id
            return resolved
        }
    }
}

public enum BookAssetError: Error, Equatable {
    case invalidResource(String)
    case invalidChapter(String)
}

/// A per-operation registry. Existing archive entries are read only when their type matches.
package final class BookAssets {
    package enum Kind: String, Sendable {
        case image, audio, video, attachment
    }

    package struct File {
        package let id: String
        package let path: String
        package let type: PublicationMediaType
        package let data: Data
    }

    private struct Existing {
        let id: String
        let path: String
        let type: PublicationMediaType
        let read: () throws -> Data
    }

    private var ids: Set<String> = []
    private var paths: Set<String> = []
    private var next: [String: Int] = [:]
    private var existing: [Existing] = []
    package private(set) var additions: [File] = []

    package init() {}

    /// Find a free manifest ID and its format-specific filename together.
    package func nextChapterID(path: (String) -> String? = { _ in nil }) -> String {
        var number = next["chapter", default: 1]
        while true {
            let id = "chapter-\(number)"
            number += 1
            if ids.contains(id) { continue }
            if let file = path(id), paths.contains(file.folding(options: .caseInsensitive, locale: nil)) { continue }
            next["chapter"] = number
            return id
        }
    }

    package func reservePath(_ path: String) {
        paths.insert(path.folding(options: .caseInsensitive, locale: nil))
    }

    package func reserve(_ id: String, path: String? = nil) {
        ids.insert(id)
        if let path { reservePath(path) }
    }

    package func include(_ id: String, path: String, type: PublicationMediaType, read: @escaping () throws -> Data) {
        reserve(id, path: path)
        existing.append(Existing(id: id, path: path, type: type, read: read))
    }

    package func register(
        _ data: Data,
        type: PublicationMediaType?,
        kind: Kind = .attachment,
        prefix: String? = nil
    ) throws -> File {
        guard let type = type ?? PublicationMediaType.detect(from: data),
            let mime = type.rawValue.split(separator: ";", maxSplits: 1).first,
            mime.split(separator: "/", omittingEmptySubsequences: false).count == 2,
            !mime.hasPrefix("/"), !mime.hasSuffix("/"), !mime.contains(where: \.isWhitespace)
        else {
            throw BookAssetError.invalidResource(prefix ?? kind.rawValue)
        }
        let category: (name: String, directory: String)
        switch type {
        case _ where type.isImage: category = ("image", "images")
        case _ where type.isAudio: category = ("audio", "audio")
        case _ where type.isVideo: category = ("video", "video")
        case _ where type.isFont: category = ("font", "fonts")
        case .css: category = ("style", "styles")
        default: category = ("attachment", "attachments")
        }
        let prefix = prefix ?? category.name
        let valid = !data.isEmpty && (kind == .attachment || category.name == kind.rawValue)
        for item in existing where valid && item.type == type {
            guard type != .css || item.path.split(separator: "/").dropLast() == ["styles"],
                try item.read() == data
            else { continue }
            return File(id: item.id, path: item.path, type: type, data: data)
        }
        var number = next[prefix, default: 1]
        while true {
            let id = "\(prefix)-\(number)"
            let path = "\(category.directory)/\(id).\(type.fileExtension ?? "bin")"
            number += 1
            guard !ids.contains(id), !paths.contains(path.folding(options: .caseInsensitive, locale: nil)) else {
                continue
            }
            guard valid, PublicationXML.isNCName(id) else { throw BookAssetError.invalidResource(id) }
            next[prefix] = number
            let file = File(id: id, path: path, type: type, data: data)
            include(id, path: path, type: type) { data }
            additions.append(file)
            return file
        }
    }

    package func fontCSS(
        _ data: Data,
        type: PublicationMediaType?,
        family: String,
        binary: Bool = false
    ) throws -> String {
        guard let type = type ?? PublicationMediaType.detect(from: data), type.isFont,
            !family.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            family.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw BookAssetError.invalidResource("font") }
        let font = try register(data, type: type)
        let href = binary ? fragmentHref(font.id) : PublicationURL.href(for: font.path, relativeTo: "styles/font.css")
        func quoted(_ text: String) -> String {
            text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        }
        return "@font-face { font-family: \"\(quoted(family))\"; src: url(\"\(quoted(href))\"); }"
    }
}

extension BookAssets {
    /// Resolve embedded resources before the native writers handle markup and note numbering.
    package func resolve(_ blocks: [BookBlock], id: String, binary: Bool, players: Bool = true) throws -> [BookBlock] {
        guard PublicationXML.isNCName(id) else { throw BookAssetError.invalidChapter(id) }
        reserve(id)
        func href(_ data: Data, _ type: PublicationMediaType?, _ kind: Kind) throws -> String {
            let item = try register(data, type: type, kind: kind, prefix: "\(id)-\(kind.rawValue)")
            return binary ? fragmentHref(item.id) : PublicationURL.href(for: item.path)
        }
        func resolveBlock(_ block: BookBlock) throws -> BookBlock {
            switch block {
            case let .embeddedImage(data, type, alt, attrs):
                return .image(source: try href(data, type, .image), alternativeText: alt, attributes: attrs)
            case let .audio(data, type, label), let .video(data, type, label), let .attachment(data, type, label):
                let kind: Kind
                switch block {
                case .audio: kind = .audio
                case .video: kind = .video
                default: kind = .attachment
                }
                let url = try href(data, type, kind)
                if binary || !players || kind == .attachment {
                    let text = label.isEmpty ? kind.rawValue : label
                    return .paragraph([.element(.init(.link, children: [.text(text)], attributes: ["href": url]))])
                }
                return .paragraph([
                    .element(
                        .init(
                            .other(kind.rawValue),
                            children: [.text(label)],
                            attributes: ["src": url, "controls": "controls"]
                        )
                    )
                ])
            case let .quote(children): return .quote(try children.map(resolveBlock))
            case let .section(id, children): return .section(id: id, blocks: try children.map(resolveBlock))
            case let .list(ordered, items, start):
                return .list(ordered: ordered, items: try items.map { try $0.map(resolveBlock) }, start: start)
            default: return block
            }
        }
        return try blocks.map(resolveBlock)
    }
}
