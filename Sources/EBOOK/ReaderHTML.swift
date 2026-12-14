public import EBOOKCore
import EPUB
import FB2

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

extension EBOOK.Reader {
    /// Serializes an HTML or XHTML chapter, projecting FB2 sections to XHTML.
    /// By default embeds directly referenced local images as data URLs. Supply a
    /// resolver for custom URLs. The result may contain scripts and external URLs.
    public func chapterHTML(
        id: String,
        resourceURL: ((PublicationResource) throws -> String)? = nil
    ) throws -> String {
        var document = try chapter(id: id)
        let items = try resources(matching: .all)
        var assets: [[UInt8]: PublicationResource] = [:]
        switch source {
        case .epub:
            guard document.mediaType == .xhtml || document.mediaType == .html else {
                throw EBOOK.Failure.invalidDocument(id)
            }
            for item in items {
                if let path = item.path { assets[Array(path.utf8)] = item }
            }
        case .fb2:
            var paths: [[UInt8]: String] = [:]
            for item in items where item.mediaType.isImage {
                let path = "images/" + item.id
                paths[Array(item.id.utf8)] = path
                assets[Array(path.utf8)] = item
            }
            document.root = .init("body", children: [.element(document.root)])
            document.root = FB2ContentImport(readerAssets: paths).root(
                for: document,
                language: metadata.language ?? "und"
            )
        }
        var base = document.path
        if let custom = document.root[child: .head]?[child: .base]?.attributes["href"] {
            guard
                case let .local(path, _) = PublicationURL.linkDestination(
                    custom,
                    relativeTo: base,
                    allowDirectory: true
                )
            else { return String(decoding: try document.root.data(), as: UTF8.self) }
            base = path
        }
        var urls: [[UInt8]: String] = [:]
        for link in document.root.assetLinks(in: document.path) {
            guard let path = link.path else { continue }
            let key = Array(path.utf8)
            guard urls[key] == nil, let item = assets[key], !item.mediaType.isDocument else { continue }
            if let resourceURL {
                urls[key] = try resourceURL(item)
            } else if item.mediaType.isImage {
                urls[key] = "data:" + item.mediaType.rawValue + ";base64," + (try item.data()).base64EncodedString()
            }
        }
        document.root.rewriteLinks { href in
            guard case let .local(path, fragment) = PublicationURL.linkDestination(href, relativeTo: base),
                let url = urls[Array(path.utf8)]
            else { return nil }
            return url + (fragment.map(fragmentHref) ?? "")
        }
        return String(decoding: try document.root.data(), as: UTF8.self)
    }
}
