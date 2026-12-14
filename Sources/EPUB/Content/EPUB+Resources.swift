public import EBOOKCore

extension EPUB: PublicationResourceProviding {
    /// Selects local manifest items. Only illustration selection reads spine markup.
    public func resources(matching filter: ResourceFilter) throws -> [PublicationResource] {
        try select(filter, chapter: nil)
    }

    public func resources(matching filter: ResourceFilter, in chapterID: String) throws -> [PublicationResource] {
        guard resourcesByID[chapterID] != nil else { throw Failure.unknownResource(chapterID) }
        return try select(filter, chapter: chapterID)
    }

    private func select(_ filter: ResourceFilter, chapter: String?) throws -> [PublicationResource] {
        let linked = chapter != nil || filter == .illustrations
        var items = resources.compactMap { resource -> PublicationResource? in
            guard case let .archive(path) = resource.location,
                filter.matches(resource.publicationMediaType) || (linked && resource.publicationMediaType.isStylesheet)
            else {
                return nil
            }
            return PublicationResource(id: resource.id, mediaType: resource.publicationMediaType, path: path) {
                try resourceData(id: resource.id)
            }.streaming { try writeResource(resource, to: $0) }
        }
        if filter == .cover {
            let id = coverImage?.id
            items = items.filter { $0.id == id }
        }
        guard linked else { return items }
        var selection = AssetSelection(items, filter: filter)
        let ids = chapter.map { [$0] } ?? readingOrder.map(\.resourceID)
        for id in ids {
            guard let resource = resourcesByID[id], chapter != nil || id != navigationDocument?.id,
                case let .archive(path) = resource.location
            else { continue }
            if resource.publicationMediaType.isImage {
                try selection.collect([
                    AssetLink(href: PublicationURL.href(for: path), base: "_", attribute: "spine", illustration: true)
                ])
            }
            let html = resource.publicationMediaType == .html
            guard html || [MediaType.xhtml, MediaType.svg, MediaType.dtbook].contains(resource.mediaType) else {
                continue
            }
            do {
                let xml = try PublicationXML(data: resourceData(id: id), html: html)
                try selection.collect(xml.root.assetLinks(in: path))
            } catch let error as PublicationXML.ParseError {
                throw Failure.invalidXML(path: path, line: error.line, column: error.column)
            }
        }
        return selection.result
    }
}

extension EPUB: PublicationXPathResources {
    public func evaluateXPath(
        _ query: borrowing PublicationXPath, in resourceID: String, variables: PublicationXPath.Variables = [:]
    ) throws -> PublicationXPath.Result {
        try query.evaluate(
            data: resourceData(id: resourceID),
            html: resourcesByID[resourceID]?.publicationMediaType == .html,
            variables: variables
        )
    }
}
