import EBOOKCore

extension EPUBMetadataMarkup {
    static func publicationMetadata(
        _ package: EPUB.PackageMetadata,
        primaryIdentifier: String?,
        contributors: [EPUB.Contributor],
        series: [EPUB.Collection],
        packagePath: String
    ) -> PublicationMetadata {
        var metadata = PublicationMetadata()
        for field in PublicationMetadata.Field.allCases {
            guard let dc = EPUB.DublinCoreField(rawValue: field.rawValue) else { continue }
            metadata[field] = package.values(for: dc).map(\.text)
        }
        if let identifier = primaryIdentifier, let index = metadata[.identifier].firstIndex(of: identifier) {
            metadata[.identifier].remove(at: index)
            metadata[.identifier].insert(identifier, at: 0)
        }
        metadata.contributors = contributors.map { value in
            .init(
                name: value.name,
                roles: value.roles.map { .init(rawValue: $0.code) },
                isCreator: value.kind == .creator,
                fileAs: value.fileAs,
                language: value.language
            )
        }
        func collectionSeries(_ collection: EPUB.Collection) -> PublicationMetadata.Series {
            let children =
                collection.id.map { id in
                    series.filter { $0.parentID == id }.map(collectionSeries)
                } ?? []
            return .init(name: collection.name, position: collection.position, children: children)
        }
        let seriesIDs = Set(series.compactMap(\.id))
        metadata.series = series.filter { $0.parentID.map(seriesIDs.contains) != true }.map(collectionSeries)
        let terms = package.prefixes?.split(whereSeparator: \.isWhitespace).map(String.init) ?? []
        for index in stride(from: 0, to: max(0, terms.count - 1), by: 2) where terms[index].hasSuffix(":") {
            metadata.vocabularies[String(terms[index].dropLast())] = terms[index + 1]
        }
        let mappedProperties: Set<String> = [
            "dcterms:modified", "role", "file-as", "belongs-to-collection", "collection-type", "group-position",
        ]
        func additional(_ entry: EPUB.MetadataEntry) -> [PublicationMetadata.MetadataEntry] {
            var attrs = entry.attributes
            switch entry.kind {
            case let .property(name) where !mappedProperties.contains(name):
                attrs["property"] = nil
                return [.init(name, value: entry.value, kind: .property, attributes: attrs)]
            case let .legacy(name) where !["cover", "calibre:series", "calibre:series_index"].contains(name):
                attrs["name"] = nil
                attrs["content"] = nil
                return [.init(name, value: entry.value, attributes: attrs)]
            case .link:
                guard let link = entry.link else { return [] }
                let target: String
                switch PublicationURL.linkDestination(link.href, relativeTo: packagePath) {
                case let .local(path, fragment):
                    target = PublicationURL.href(for: path) + (fragment.map(fragmentHref) ?? "")
                case .external: target = link.href
                case .invalid: return []
                }
                attrs["href"] = nil
                attrs["rel"] = nil
                return [.init(link.relationships.joined(separator: " "), value: target, kind: .link, attributes: attrs)]
            case .element:
                return entry.content.compactMap { child in
                    if case let .element(value) = child { value } else { nil }
                }.flatMap(additional)
            default: return []
            }
        }
        metadata.additional = package.entries.flatMap(additional)
        return metadata
    }
}
