public import CBZ
public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EBOOK {
    /// Reads raster pages in numeric path order. Archive paths never become file system paths.
    public init(cbz data: Data, title: String = "Comic", limits: ReadingLimits = .init()) throws {
        var comic = try CBZ(data: data, limits: limits)
        comic.metadata.title = title
        try self.init(cbz: comic)
    }

    public init(cbz comic: CBZ) throws {
        guard !comic.pages.isEmpty else { throw CBZ.Failure.missingField("pages") }
        self.init(metadata: comic.metadata)
        if metadata.title == nil { metadata.title = "Comic" }
        if metadata.language == nil { metadata.language = "und" }
        for (index, page) in comic.pages.enumerated() {
            let bytes = page.data
            let type = page.mediaType
            guard let ext = type.fileExtension else { throw Failure.invalidResource("page") }
            let id = "image-\(index + 1)"
            let path = "images/\(id).\(ext)"
            resources.append(.init(id: id, mediaType: type, source: .file(path: path, data: bytes)))
            if index == 0 { coverResourceID = id }
            let label = "Page \(index + 1)"
            documents.append(
                .init(
                    id: "page-\(index + 1)",
                    title: label,
                    content: [
                        .element(.init("img", attributes: ["src": path, "alt": label, "style": "max-width:100%"]))
                    ]
                )
            )
        }
    }

    /// Projects local raster illustrations in reading order, including repeated page references.
    public func cbz() throws -> CBZ {
        let book = try resolvingResources()
        var files: [String: Resource] = [:]
        for resource in book.resources {
            if case let .file(path, _) = resource.source { files[path] = resource }
        }
        var pages: [CBZ.Page] = []
        for chapter in book.chapters {
            for link in chapter.root.assetLinks(in: chapter.path)
            where link.illustration && ["src", "href", "xlink:href"].contains(link.attribute) {
                if link.href.prefix(5).lowercased() == "data:" {
                    var selection = AssetSelection([], filter: .images)
                    try selection.collect([link])
                    guard let image = selection.result.first else { throw Failure.invalidResource("inline image") }
                    pages.append(try .init(data: image.data()))
                    continue
                }
                guard let path = link.path, let resource = files[path], case let .file(_, bytes) = resource.source
                else { throw Failure.invalidResource(link.href) }
                if resource.mediaType.isStylesheet { continue }
                pages.append(try .init(data: bytes))
            }
        }
        guard !pages.isEmpty else { throw CBZ.Failure.missingField("pages") }
        var comic = CBZ(pages: pages)
        comic.metadata = metadata
        return comic
    }
}
