import EBOOKCore
import EPUB

enum EPUBMetadata {
    static func entries(
        for metadata: PublicationMetadata,
        version: EPUB.Version,
        assets: [EPUB.Asset]
    ) -> [EPUB.MetadataEntry] {
        var entries = PublicationMetadata.Field.allCases.flatMap { field -> [EPUB.MetadataEntry] in
            guard let dc = EPUB.DublinCoreField(rawValue: field.rawValue) else { return [] }
            let values: [String]
            switch field {
            case .title, .language, .identifier: values = Array(metadata[field].dropFirst())
            default: values = metadata[field]
            }
            return values.map { .dublinCore(dc, $0) }
        }
        // Keep refinements whose targets are present in the new package.
        let ids = Set(assets.map(\.id) + metadata.additional.compactMap { $0.attributes["id"] })
        entries += metadata.additional.compactMap { entry -> EPUB.MetadataEntry? in
            var attributes = entry.attributes
            if let refined = attributes["refines"].flatMap(EBOOK.fragmentID), !ids.contains(refined) { return nil }
            if version == .epub2 { attributes["refines"] = nil }
            switch entry.kind {
            case .custom,
                .property where version == .epub2:
                return .init(
                    name: "meta",
                    namespace: XMLNamespace.opf,
                    attributes: attributes.merging(["name": entry.name, "content": entry.value]) { _, value in value }
                )
            case .property:
                return .property(entry.name, entry.value, attributes: attributes)
            case .link:
                guard version == .epub3 else { return nil }
                return .link(
                    href: entry.value,
                    relationships: entry.name.split(whereSeparator: \.isWhitespace).map(String.init),
                    attributes: attributes
                )
            }
        }
        return entries
    }

    static func prefixes(for metadata: PublicationMetadata) -> String? {
        guard !metadata.vocabularies.isEmpty else { return nil }
        return metadata.vocabularies.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: " ")
    }

    static func contributors(for metadata: PublicationMetadata) -> [EPUB.Contributor] {
        metadata.contributors.map { person in
            .init(
                name: person.name,
                kind: person.isCreator ? .creator : .contributor,
                roles: person.roles.map { .init($0.rawValue) },
                fileAs: person.fileAs,
                language: person.language
            )
        }
    }

    static func collections(for metadata: PublicationMetadata, reservedIDs: Set<String>) -> [EPUB.Collection] {
        var used = reservedIDs.union(metadata.additional.compactMap { $0.attributes["id"] })
        func flatten(_ series: PublicationMetadata.Series, parentID: String?) -> [EPUB.Collection] {
            let id = EBOOK.allocateID("ebook-series", used: &used)
            return [.init(name: series.name, position: series.position, id: id, parentID: parentID)]
                + series.children.flatMap { flatten($0, parentID: id) }
        }
        return metadata.series.flatMap { flatten($0, parentID: nil) }
    }
}
