public import EBOOKCore

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

extension EBOOK.Element: IllustrationMarkup {}

extension EBOOK: PublicationResourceProviding {
    /// Selects local resources and editable documents. Illustration order includes non-linear spine items.
    public func resources(matching filter: ResourceFilter) throws -> [PublicationResource] {
        try select(filter, chapter: nil)
    }

    public func resources(matching filter: ResourceFilter, in chapterID: String) throws -> [PublicationResource] {
        guard documents.contains(where: { $0.id == chapterID }) else { throw Failure.unknownDocument(chapterID) }
        return try select(filter, chapter: chapterID)
    }

    private func select(_ filter: ResourceFilter, chapter: String?) throws -> [PublicationResource] {
        let linked = chapter != nil || filter == .illustrations
        var items: [PublicationResource] = []
        for resource in resources
        where filter.matches(resource.mediaType) || (linked && resource.mediaType.isStylesheet) {
            guard case let .file(path, data) = resource.source else { continue }
            items.append(.init(id: resource.id, mediaType: resource.mediaType, path: path) { data })
        }
        for document in documents where filter.matches(document.mediaType) {
            items.append(
                .init(id: document.id, mediaType: document.mediaType, path: document.path) {
                    try document.root.data()
                }
            )
        }
        if filter == .cover { items = items.filter { $0.id == coverResourceID } }
        guard linked else { return items }
        var selection = AssetSelection(items, filter: filter)
        for document in documents {
            if let chapter {
                guard document.id == chapter else { continue }
            } else if document.readingOrder == .outsideReadingOrder || document.properties.contains(.navigation) {
                continue
            }
            if document.mediaType.isImage {
                try selection.collect([
                    AssetLink(
                        href: PublicationURL.href(for: document.path),
                        base: "_",
                        attribute: "spine",
                        illustration: true
                    )
                ])
            }
            try selection.collect(document.root.assetLinks(in: document.path))
        }
        return selection.result
    }
}
