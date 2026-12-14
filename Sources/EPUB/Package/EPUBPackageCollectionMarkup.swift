import EBOOKCore

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

enum EPUBPackageCollectionMarkup {
    typealias Element = PublicationXML.Element
    typealias Collection = EPUB.PackageCollection
    typealias Diagnostic = EPUB.Diagnostic
    private static let opf = EPUBMetadataMarkup.opf

    static func read(_ package: Element, version: EPUB.Version) -> ([Collection], [Diagnostic]) {
        let elements = package.all("collection", in: opf)
        guard version == .epub3 || elements.isEmpty else {
            return ([], [.init(code: .invalidPackageCollection, context: "package/collection")])
        }
        var issues: [Diagnostic] = []
        func read(_ element: Element, path: String) -> Collection {
            let metadata = element.all("metadata", in: opf)
            let children = element.all("collection", in: opf)
            let links = element.all(.link, in: opf)
            let roles = tokens(element.attributes[.role])
            let direction = element.attributes[.dir].flatMap(Collection.Direction.init(rawValue:))
            let expected = metadata + children + links
            if roles.isEmpty || !roles.allSatisfy(isRole) || (direction == nil && element.attributes[.dir] != nil)
                || metadata.count > 1 || (children.isEmpty && links.isEmpty)
                || !element.elements.elementsEqual(expected, by: { $0 == $1 })
            {
                issues.append(.init(code: .invalidPackageCollection, context: path))
            }
            let references = links.enumerated().compactMap { index, link -> Collection.Link? in
                guard let href = link.attributes[.href], !tokens(href).isEmpty, link.elements.isEmpty else {
                    issues.append(.init(code: .invalidPackageCollection, context: "\(path)/link[\(index + 1)]"))
                    return nil
                }
                return .init(
                    href: href,
                    relationships: tokens(link.attributes[.rel]),
                    mediaType: link.attributes[.mediaType],
                    id: link.attributes[.id]
                )
            }
            return Collection(
                roles: roles,
                id: element.attributes[.id],
                language: element.attributes[.xmlLang],
                direction: direction,
                metadata: metadata.first.map {
                    .init(entries: $0.elements.map(EPUBMetadataMarkup.snapshot), attributes: $0.attributes)
                },
                children: children.enumerated().map { index, child in
                    read(child, path: "\(path)/collection[\(index + 1)]")
                },
                links: references
            )
        }
        let collections = elements.enumerated().map { index, element in
            read(element, path: "package/collection[\(index + 1)]")
        }
        let collectionIDs = Set(identifiers(in: collections))
        if !collectionIDs.isEmpty {
            var seen: Set<String> = []
            func checkIDs(_ element: Element) {
                if let id = element.attributes[.id] ?? element.attributes[.xmlID], collectionIDs.contains(id),
                    !PublicationXML.isNCName(id) || !seen.insert(id).inserted
                {
                    issues.append(.init(code: .invalidPackageCollection, context: "ID: \(id)"))
                }
                for child in element.elements { checkIDs(child) }
            }
            checkIDs(package)
        }
        return (collections, issues)
    }

    static func identifiers(in collections: [Collection]) -> [String] {
        collections.flatMap { collection in
            let metadata = collection.metadata
            return [collection.id, metadata?.attributes[.id]].compactMap { $0 }
                + collection.links.compactMap(\.id) + EPUBMetadataMarkup.identifiers(in: metadata?.entries ?? [])
                + identifiers(in: collection.children)
        }
    }

    static func hrefs(in collections: [Collection]) -> [String] {
        collections.flatMap { collection in
            collection.links.map(\.href) + (collection.metadata?.entries.compactMap { $0.link?.href } ?? [])
                + hrefs(in: collection.children)
        }
    }

    static func write(_ collections: [Collection]) throws -> String {
        try collections.map { collection in
            guard !collection.roles.isEmpty, collection.roles.allSatisfy(isRole),
                !collection.children.isEmpty || !collection.links.isEmpty
            else {
                throw EPUB.CreationError.invalidMetadata("package/collection")
            }
            var attributes = ["role": collection.roles.joined(separator: " ")]
            attributes[.id] = collection.id
            attributes[.dir] = collection.direction?.rawValue
            attributes[.xmlLang] = collection.language
            let metadata =
                try collection.metadata.map { metadata in
                    try RichTextXML.element(
                        "metadata",
                        attributes: metadata.attributes,
                        content: metadata.entries.map(EPUBMetadataMarkup.markup).joined()
                    )
                } ?? ""
            let links = try collection.links.map { link in
                guard !tokens(link.href).isEmpty, link.relationships.allSatisfy({ tokens($0) == [$0] }) else {
                    throw EPUB.CreationError.invalidMetadata("package/collection/link")
                }
                var attributes = [MarkupAttribute.href.rawValue: link.href]
                attributes[.rel] = link.relationships.isEmpty ? nil : link.relationships.joined(separator: " ")
                attributes[.id] = link.id
                attributes[.mediaType] = link.mediaType
                return try RichTextXML.element(.link, attributes: attributes, content: nil)
            }.joined()
            return try RichTextXML.element(
                "collection",
                attributes: attributes,
                content: metadata + write(collection.children) + links
            )
        }.joined()
    }

    private static func tokens(_ value: String?) -> [String] {
        value?.split(whereSeparator: \.isWhitespace).map(String.init) ?? []
    }

    private static func isRole(_ role: String) -> Bool {
        guard !role.isEmpty else { return false }
        if let components = URLComponents(string: role), components.scheme != nil, components.fragment?.isEmpty == false
        {
            return !role.contains(where: \.isWhitespace)
        }
        return role.split(separator: ":", omittingEmptySubsequences: false).allSatisfy {
            PublicationXML.isNCName("_" + $0)
        }
    }
}
