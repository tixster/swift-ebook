public import EBOOKCore
public import EBOOKMarkdown
import EPUB

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EBOOK {
    /// Each top-level H1 begins a chapter. Relative images are resolved only from supplied bytes.
    public init(
        markdown source: String,
        fallbackTitle: String = "Book",
        language: String = "und",
        images: [String: Data] = [:]
    ) throws {
        try self.init(
            markdown: EBOOKMarkdown(parsing: source, fallbackTitle: fallbackTitle),
            language: language,
            images: images
        )
    }

    public init(markdown book: EBOOKMarkdown, language: String? = nil, images: [String: Data] = [:]) throws {
        try self.init(
            markdown: book,
            language: language ?? book.metadata.language ?? "und",
            images: images,
            directory: book.sourceDirectory
        )
    }

    /// Import UTF-8 chapters in numeric filename order. Referenced files under images/ are embedded.
    /// Explicit image bytes override disk files. Remote destinations are never fetched.
    public init(
        markdownDirectory directory: URL,
        language: String? = nil,
        images: [String: Data] = [:],
        limits: ReadingLimits = .init()
    ) throws {
        try self.init(markdownURL: directory, isDirectory: true, language: language, images: images, limits: limits)
    }

    init(
        markdownURL url: URL,
        isDirectory: Bool,
        language: String? = nil,
        images: [String: Data] = [:],
        limits: ReadingLimits = .init()
    ) throws {
        guard url.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        let url = url.standardizedFileURL
        var remaining = limits
        let parsed: EBOOKMarkdown
        if isDirectory {
            parsed = try EBOOKMarkdown(directory: url, limits: &remaining)
        } else {
            try remaining.reserveMarkdownFile(url)
            parsed = try EBOOKMarkdown(files: [url])
        }
        try self.init(
            markdown: parsed,
            language: language ?? parsed.metadata.language ?? "und",
            images: images,
            directory: parsed.sourceDirectory,
            limits: remaining
        )
    }

    private init(
        markdown book: EBOOKMarkdown,
        language: String,
        images: [String: Data],
        directory: URL?,
        limits: ReadingLimits = .init()
    ) throws {
        guard let first = book.chapters.first else { throw Failure.missingField("chapters") }
        self.init(metadata: book.metadata)
        if metadata.title == nil { metadata.title = first.title }
        metadata.language = language
        pageProgressionDirection = book.pageProgressionDirection.flatMap(PageProgressionDirection.init(rawValue:))
        var used = Set(book.chapters.compactMap(\.id))
        let ids = book.chapters.enumerated().map { index, chapter in
            chapter.id ?? Self.allocateID("chapter-\(index + 1)", used: &used)
        }
        var importer = MarkdownImport(directory: directory, images: images, limits: limits)
        if let path = book.coverPath, importer.images[path] == nil {
            importer.images[path] = book.coverData
        }
        for (index, chapter) in book.chapters.enumerated() {
            if let file = chapter.sourceFilename, importer.destinations[file] == nil {
                importer.destinations[file] = PublicationURL.href(for: ids[index] + ".xhtml")
            }
        }
        for (index, chapter) in book.chapters.enumerated() {
            let content = try chapter.content.map { try importer.convert($0) }
            self = try addingChapter(
                Document(id: ids[index], title: chapter.title, language: language, content: content)
            )
        }
        if let cover = book.coverData {
            self = try settingCover(data: cover, attributes: book.coverAttributes)
        }
    }

    /// Export the linear chapters as UTF-8 Markdown, embedding local images.
    public func markdown() -> String { ebookMarkdown().markdown() }

    public func ebookMarkdown() -> EBOOKMarkdown {
        var images: [String: String] = [:]
        for resource in resources where resource.mediaType.isImage {
            if case let .file(path, bytes) = resource.source {
                images[path] = "data:\(resource.mediaType.rawValue);base64," + bytes.base64EncodedString()
            }
        }
        let borders = ChapterTitleBorders(self)
        var result = EBOOKMarkdown(
            chapters: chapters.map { doc in
                doc.markdownChapter(borders: borders) { src, base in
                    guard case let .local(file, _) = PublicationURL.linkDestination(src, relativeTo: base) else {
                        return src
                    }
                    return images[file] ?? src
                }
            }
        )
        result.metadata = metadata
        result.coverData = try? coverData()
        result.coverAttributes = coverAttributes
        result.pageProgressionDirection = pageProgressionDirection?.rawValue
        return result
    }

    /// Export linear chapters in reading order to a new directory. Identical images share one file.
    /// Local references must resolve. Remote URLs are retained without fetching them.
    public func writeMarkdownDirectory(to directory: URL) throws {
        let manager = FileManager.default
        guard directory.isFileURL else { throw CocoaError(.fileWriteUnsupportedScheme) }
        guard !manager.fileExists(atPath: directory.path) else { throw CocoaError(.fileWriteFileExists) }
        let book = try resolvingResources()
        try book.validateOptimizationInputs()
        let chapters = book.chapters
        guard !chapters.isEmpty else { throw Failure.missingField("chapters") }

        // Build beside the destination so an unresolved image cannot leave a partial export.
        let staging = directory.deletingLastPathComponent().appendingPathComponent(
            ".ebook-" + UUID().uuidString,
            isDirectory: true
        )
        try manager.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: staging) }
        try manager.createDirectory(at: staging.appendingPathComponent("images"), withIntermediateDirectories: false)

        var assets: [String: PublicationResource] = [:]
        for item in try book.resources(matching: .images) {
            if let path = item.path { assets[path] = item }
        }
        var written: [Data: String] = [:]
        let cover = try book.coverData()
        let coverPath = try EBOOKMarkdown.writeDirectoryMetadata(
            book.metadata,
            cover: cover,
            coverAttributes: book.coverAttributes,
            pageProgressionDirection: book.pageProgressionDirection?.rawValue,
            to: staging
        )
        if let coverPath, let cover { written[cover] = coverPath }
        func number(_ value: Int, width: Int) -> String {
            let digits = String(value)
            return String(repeating: "0", count: max(0, width - digits.count)) + digits
        }
        var imageNumber = 0
        func saveImage(_ src: String, relativeTo base: String) throws -> String {
            let asset: PublicationResource
            var fragment = ""
            if src.prefix(5).lowercased() == "data:" {
                var selection = AssetSelection([], filter: .images)
                try selection.collect([.init(href: src, base: base, attribute: "src", illustration: true)])
                guard let inline = selection.result.first else { throw Failure.invalidResource("inline image") }
                asset = inline
            } else {
                switch PublicationURL.linkDestination(src, relativeTo: base) {
                case .external: return src
                case .invalid: throw Failure.invalidResource(src)
                case let .local(path, anchor):
                    guard let item = assets[path] else { throw Failure.unknownResource(path) }
                    asset = item
                    fragment = anchor.map(fragmentHref) ?? ""
                }
            }
            let bytes = try asset.data()
            if let existing = written[bytes] { return existing + fragment }
            let ext = asset.mediaType.fileExtension ?? MediaType.detect(from: bytes)?.fileExtension ?? "bin"
            imageNumber += 1
            let name = "images/image-" + number(imageNumber, width: 3) + "." + ext
            try bytes.write(to: staging.appendingPathComponent(name), options: .withoutOverwriting)
            written[bytes] = name
            return name + fragment
        }

        let width = max(3, String(chapters.count).count)
        var filenames: [String: String] = [:]
        for (index, chapter) in chapters.enumerated() {
            filenames[chapter.path] = "chapter-" + number(index + 1, width: width) + ".md"
        }
        let borders = ChapterTitleBorders(book)
        for chapter in chapters {
            guard let filename = filenames[chapter.path] else { throw Failure.invalidDocument(chapter.id) }
            let content = try chapter.markdownChapter(borders: borders, links: filenames, image: saveImage)
            let text = EBOOKMarkdown(chapters: [content]).markdown()
            try Data(text.utf8).write(to: staging.appendingPathComponent(filename), options: .withoutOverwriting)
        }
        try manager.moveItem(at: staging, to: directory)
    }
}

extension EBOOK.Document {
    fileprivate func markdownChapter(
        borders: ChapterTitleBorders,
        links: [String: String] = [:],
        image: (String, String) throws -> String
    ) rethrows -> EBOOKMarkdown.Chapter {
        func resolveBase(_ href: String?, from parent: String) -> String {
            guard let href,
                case let .local(base, _) = PublicationURL.linkDestination(
                    href,
                    relativeTo: parent,
                    allowDirectory: true
                )
            else { return parent }
            return base
        }
        let base = resolveBase(
            root[child: .head]?.elements.first(where: { $0.localName == "base" })?.attributes["href"],
            from: path
        )
        func convert(_ node: EBOOK.Node, parent: String) throws -> EBOOKMarkdown.Node {
            guard let e = node.element else { return .text(node.text) }
            let base = resolveBase(e.attributes["xml:base"], from: parent)
            var attributes = e.attributes
            if e.localName == "img" || e.localName == "image" {
                if let src = attributes["src"] ?? attributes["href"] ?? attributes["xlink:href"] {
                    attributes["src"] = try image(src, base)
                }
                return .element(.init("img", attributes: attributes))
            }
            if e.localName == "a", let href = attributes["href"], !href.hasPrefix("#"),
                case let .local(target, fragment) = PublicationURL.linkDestination(href, relativeTo: base),
                let filename = links[target]
            {
                attributes["href"] = filename + (fragment.map(fragmentHref) ?? "")
            }
            return .element(
                .init(
                    e.localName,
                    attributes: attributes,
                    children: try e.children.map { try convert($0, parent: base) }
                )
            )
        }
        let bodyBase = resolveBase(root[child: .body]?.attributes["xml:base"], from: base)
        var chapter = EBOOKMarkdown.Chapter(
            title: title,
            content: try content.map { try convert($0, parent: bodyBase) }
        )
        if borders.applies(to: self), let index = content.firstIndex(where: { $0.element != nil }) {
            chapter.content.insert(.element(.init("hr")), at: index + 1)
        }
        chapter.id = id
        return chapter
    }
}

private struct MarkdownImport {
    let directory: URL?
    var images: [String: Data]
    var limits: ReadingLimits
    var destinations: [String: String] = [:]

    mutating func convert(_ node: EBOOKMarkdown.Node) throws -> EBOOK.Node {
        switch node {
        case let .text(value): return .text(value)
        case let .element(element):
            var attributes = element.attributes
            if element.name == "img", let src = attributes["src"], let bytes = try imageData(src) {
                return .image(data: bytes, alternativeText: attributes["alt"] ?? "")
            }
            if element.name == "a", let href = attributes["href"],
                case let .local(file, fragment) = PublicationURL.linkDestination(href, relativeTo: "_"),
                let target = destinations[file]
            {
                attributes["href"] = target + (fragment.map(fragmentHref) ?? "")
            }
            let children = try element.children.map { try convert($0) }
            return .element(.init(element.name, attributes: attributes, children: children))
        }
    }

    mutating func imageData(_ src: String) throws -> Data? {
        if let bytes = images[src] { return bytes }
        if src.hasPrefix("data:image/"), let comma = src.firstIndex(of: ","), src[..<comma].hasSuffix(";base64"),
            let bytes = Data(base64Encoded: String(src[src.index(after: comma)...])),
            PublicationMediaType.detect(from: bytes)?.isImage == true
        {
            return bytes
        }
        guard let directory else { return nil }
        guard directory.isFileURL else { throw CocoaError(.fileReadUnsupportedScheme) }
        switch PublicationURL.linkDestination(src, relativeTo: "_") {
        case .external: return nil
        case .invalid: throw EBOOK.Failure.invalidResource(src)
        case let .local(path, _):
            if let bytes = images[path] { return bytes }
            guard path.hasPrefix("images/") else { throw EBOOK.Failure.invalidResource(src) }
            var url = directory
            let parts = path.split(separator: "/")
            for (index, component) in parts.enumerated() {
                url.appendPathComponent(String(component))
                let info = try FileManager.default.attributesOfItem(atPath: url.path)
                // Reject symbolic links at every level, including the images directory itself.
                let expected: FileAttributeType = index == parts.count - 1 ? .typeRegular : .typeDirectory
                guard info[.type] as? FileAttributeType == expected else { throw EBOOK.Failure.invalidResource(path) }
            }
            try limits.reserveMarkdownFile(url)
            let bytes = try Data(contentsOf: url)
            guard PublicationMediaType.detect(from: bytes)?.isImage == true else {
                throw EBOOK.Failure.invalidResource(path)
            }
            images[path] = bytes
            return bytes
        }
    }
}
