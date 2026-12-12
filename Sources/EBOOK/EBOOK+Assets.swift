public import EBOOKCore
public import Foundation

extension EBOOK {
    typealias AssetKind = BookAssets.Kind

    public init(metadata: PublicationMetadata, chapters: [BookChapter]) throws {
        self.init(metadata: metadata)
        for chapter in BookChapter.assigningIDs(chapters, path: { $0 + ".xhtml" }) { self = try addingChapter(chapter) }
    }

    public func addingChapter(_ chapter: BookChapter) throws -> Self {
        try addingChapter(
            id: chapter.id,
            title: chapter.title,
            includeTitleHeading: chapter.includeTitleHeading,
            blocks: chapter.blocks
        )
    }

    /// Returns a copy with an embedded file. Identical bytes of the same type share a resource.
    public func addingResource(data: Data, mediaType: MediaType? = nil) throws -> Self {
        var copy = self
        _ = try copy.register(data, type: mediaType, kind: .attachment)
        return copy
    }

    /// Adds an image and designates it as the cover. Attributes request an XHTML cover page in EPUB.
    public func settingCover(
        data: Data,
        mediaType: MediaType? = nil,
        attributes: [String: String] = [:]
    ) throws -> Self {
        var copy = self
        let image = try copy.register(data, type: mediaType, kind: .image, prefix: "cover")
        return try copy.settingCover(resourceID: image.id, attributes: attributes)
    }

    /// Appends an image to an existing chapter or a nested element.
    public func addingIllustration(
        data: Data,
        mediaType: MediaType? = nil,
        to chapterID: String,
        inElement elementID: String? = nil,
        alternativeText: String = "",
        attributes: [String: String] = [:]
    ) throws -> Self {
        let image = Node.image(
            data: data,
            mediaType: mediaType,
            alternativeText: alternativeText,
            attributes: attributes
        )
        if let elementID {
            return try editingElement(id: elementID, in: chapterID) { $0.children.append(image) }
        }
        return try editingChapter(id: chapterID) { $0.content.append(image) }
    }

    /// Links CSS to one chapter, or to all existing and subsequently added XHTML chapters.
    public func addingStylesheet(_ css: String, to chapterID: String? = nil) throws -> Self {
        var copy = self
        let sheet = try copy.register(Data(css.utf8), type: .css, kind: .attachment)
        if let chapterID {
            guard let index = documents.firstIndex(where: { $0.id == chapterID }) else {
                throw Failure.unknownDocument(chapterID)
            }
            try copy.linkStylesheets(in: index, ids: [sheet.id])
        } else {
            if !copy.globalStylesheetIDs.contains(sheet.id) { copy.globalStylesheetIDs.append(sheet.id) }
            for index in documents.indices where documents[index].mediaType == .xhtml {
                try copy.linkStylesheets(in: index)
            }
        }
        return copy
    }

    /// Embeds a font and links a generated @font-face declaration. Select the family in your CSS.
    public func addingFont(
        data: Data,
        mediaType: MediaType? = nil,
        family: String,
        to chapterID: String? = nil
    ) throws -> Self {
        let assets = assetRegistry()
        var copy = self
        let css: String
        do {
            css = try assets.fontCSS(data, type: mediaType, family: family)
        } catch BookAssetError.invalidResource(let id) { throw Failure.invalidResource(id) }
        copy.appendAssets(assets)
        return try copy.addingStylesheet(css, to: chapterID)
    }

    mutating func linkStylesheets(in index: Int, ids: [String]? = nil) throws {
        let selected = ids ?? globalStylesheetIDs
        guard !selected.isEmpty, ids != nil || documents[index].mediaType == .xhtml else { return }
        let document = documents[index]
        guard document.mediaType == .xhtml, var head = document.root[child: .head] else {
            throw Failure.invalidDocument(document.id)
        }
        for id in selected {
            guard let sheet = resources.first(where: { $0.id == id && $0.mediaType == .css }),
                case let .file(path, _) = sheet.source
            else { continue }
            let href = PublicationURL.href(for: path, relativeTo: document.path)
            if head.elements.contains(where: {
                $0.name == "link" && $0.attributes["href"] == href && $0.attributes["rel"] == "stylesheet"
            }) {
                continue
            }
            head.children.append(
                .element(.init("link", attributes: ["rel": "stylesheet", "type": "text/css", "href": href]))
            )
        }
        documents[index].root[child: .head] = head
    }

    func availableLocation(
        prefix: String,
        directory: String,
        ext: String,
        start: Int = 1
    ) throws -> (id: String, path: String) {
        var number = start
        while true {
            let id = "\(prefix)-\(number)"
            let path = "\(directory)/\(id).\(ext)"
            do {
                try checkAvailability(id: id, path: path)
                return (id, path)
            } catch Failure.duplicateID, Failure.duplicatePath {
                number += 1
            }
        }
    }

    func assetRegistry() -> BookAssets {
        let assets = BookAssets()
        for document in documents { assets.reserve(document.id, path: document.path) }
        for item in resources {
            switch item.source {
            case let .file(path, bytes): assets.include(item.id, path: path, type: item.mediaType) { bytes }
            case .remote: assets.reserve(item.id)
            }
        }
        return assets
    }

    mutating func appendAssets(_ assets: BookAssets) {
        for file in assets.additions {
            resources.append(.init(id: file.id, mediaType: file.type, source: .file(path: file.path, data: file.data)))
        }
    }

    func registeredFile(
        _ assets: BookAssets,
        _ data: Data,
        type: MediaType?,
        kind: AssetKind,
        prefix: String?
    ) throws -> BookAssets.File {
        do {
            return try assets.register(data, type: type, kind: kind, prefix: prefix)
        } catch BookAssetError.invalidResource(let id) { throw Failure.invalidResource(id) }
    }

    mutating func register(
        _ data: Data,
        type: MediaType?,
        kind: AssetKind,
        prefix: String? = nil
    ) throws -> BookAssets.File {
        let assets = assetRegistry()
        let file = try registeredFile(assets, data, type: type, kind: kind, prefix: prefix)
        appendAssets(assets)
        return file
    }
}
