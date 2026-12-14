import EBOOKCore

enum EPUBMetadataMarkup {
    static let opf = XMLNamespace.opf
    static let dc = XMLNamespace.dublinCore
    static let modifiedProperty = "dcterms:modified"
    private static let terms = "http://purl.org/dc/terms/"
    private static let series = "calibre:series"
    private static let seriesIndex = "calibre:series_index"

    typealias Element = PublicationXML.Element
    typealias Entry = EPUB.MetadataEntry
    typealias Collection = EPUB.Collection
    typealias Contributor = EPUB.Contributor

    static func snapshot(_ element: Element) -> Entry {
        var attributes = element.attributes
        // Keep in-scope prefixes needed for extension elements and namespaced attributes.
        let names = [element.qualifiedName] + attributes.keys.filter { !$0.hasPrefix("xmlns:") }
        for name in names {
            let parts = name.split(separator: ":", maxSplits: 1)
            if parts.count == 2, parts[0] != "xml", parts[0] != "xmlns",
                let namespace = element.namespaceURI(forPrefix: String(parts[0]))
            {
                attributes["xmlns:" + parts[0]] = namespace
            }
        }
        var content: [Entry.Content] = []
        var text = ""
        for node in element.children {
            switch node {
            case let .element(child):
                if !text.isEmpty {
                    content.append(.text(text))
                    text = ""
                }
                content.append(.element(snapshot(child)))
            case let .text(fragment):
                text += fragment
            case .comment, .processingInstruction:
                continue
            }
        }
        if !text.isEmpty { content.append(.text(text)) }
        return Entry(
            name: element.qualifiedName,
            namespace: element.namespace,
            attributes: attributes,
            content: content
        )
    }

    static func contributors(in metadata: Element?) -> [Contributor] {
        guard let metadata else { return [] }
        let elements = metadata.first("dc-metadata", in: opf)?.elements ?? metadata.elements
        let refinements = byRefinement(in: metadata)
        return elements.compactMap { element in
            guard element.namespace == dc, let kind = Contributor.Kind(rawValue: element.localName) else { return nil }
            let id = element.attributes[.id]
            let refined = refinements[id ?? "", default: []]
            var roles = refined.filter { $0.attributes[.property] == "role" }.map {
                Contributor.Role(trim($0.text), scheme: $0.attributes[.scheme])
            }
            if let role = element.attribute(.role, in: opf) ?? element.attributes[.role] {
                roles.insert(Contributor.Role(trim(role)), at: 0)
            }
            let fileAs =
                refined.first { $0.attributes[.property] == "file-as" }?.text
                ?? element.attribute(.fileAs, in: opf) ?? element.attributes[.fileAs]
            return Contributor(
                name: element.text,
                kind: kind,
                roles: roles,
                fileAs: fileAs,
                language: element.attributes[.xmlLang],
                id: id
            )
        }
    }

    static func collections(in metadata: Element?, prefixes: String?) -> [Collection] {
        guard let metadata else { return [] }
        let elements = metadata.all(.meta, in: opf)
        let refinements = byRefinement(in: metadata)
        let dcterms = EPUBVocabularyPrefixes(reserved: "dcterms", vocabulary: terms, attribute: prefixes)
        let result = elements.filter { $0.attributes[.property] == "belongs-to-collection" }.map { element in
            let id = element.attributes[.id]
            let refined = refinements[id ?? "", default: []]
            let kind = refined.first { $0.attributes[.property] == "collection-type" }.map {
                Collection.Kind(rawValue: trim($0.text))
            }
            let position = refined.first { $0.attributes[.property] == "group-position" }.map { trim($0.text) }
            let identifier = refined.first { dcterms.localName(of: $0.attributes[.property] ?? "") == "identifier" }
                .map { trim($0.text) }
            return Collection(
                name: trim(element.text),
                kind: kind,
                position: position,
                identifier: identifier,
                id: id,
                parentID: refinementID(element)
            )
        }
        if !result.isEmpty { return result }
        let legacy = elements + (metadata.first("x-metadata", in: opf)?.all(.meta, in: opf) ?? [])
        guard let name = legacy.first(where: { $0.attributes[.name] == series })?.attributes[.content] else {
            return []
        }
        let position = legacy.first { $0.attributes[.name] == seriesIndex }?.attributes[.content]
        return [Collection(name: name, position: position)]
    }

    private static func byRefinement(in metadata: Element) -> [String: [Element]] {
        var result: [String: [Element]] = [:]
        for meta in metadata.all(.meta, in: opf) {
            if let id = refinementID(meta) { result[id, default: []].append(meta) }
        }
        return result
    }

    private static func refinementID(_ element: Element) -> String? {
        guard let reference = element.attributes[.refines], reference.hasPrefix("#"), reference.count > 1 else {
            return nil
        }
        return String(reference.dropFirst())
    }

    static func identifiers(in entries: [Entry]) -> [String] {
        var ids: [String] = []
        for entry in entries {
            if let id = entry.id ?? entry.attributes[.xmlID] { ids.append(id) }
            ids += identifiers(
                in: entry.content.compactMap { child in
                    if case let .element(element) = child { return element }
                    return nil
                }
            )
        }
        return ids
    }

    static func write(
        contributors: [Contributor],
        collections: [Collection],
        additional: [Entry],
        version: EPUB.Version,
        identifiers: inout Set<String>
    ) throws -> String {
        let collectionIDs = Set(collections.compactMap(\.id))
        let parents = Dictionary(
            uniqueKeysWithValues: collections.compactMap { collection in
                collection.id.flatMap { id in collection.parentID.map { (id, $0) } }
            }
        )
        var verified: Set<String> = []
        for id in parents.keys where !verified.contains(id) {
            var visited: Set<String> = []
            var parent: String? = id
            while let candidate = parent, !verified.contains(candidate) {
                guard visited.insert(candidate).inserted else {
                    throw EPUB.CreationError.invalidMetadata("collection cycle")
                }
                parent = parents[candidate]
            }
            verified.formUnion(visited)
        }
        var result: [Entry] = []
        for contributor in contributors {
            guard !trim(contributor.name).isEmpty, contributor.roles.allSatisfy({ !trim($0.code).isEmpty }) else {
                throw EPUB.CreationError.invalidMetadata("contributor")
            }
            let field: EPUB.DublinCoreField = contributor.kind == .creator ? .creator : .contributor
            var attributes: [String: String] = [:]
            attributes[.xmlLang] = contributor.language
            attributes[.id] = contributor.id
            if version == .epub2 {
                guard contributor.roles.count <= 1,
                    contributor.roles.first?.scheme == nil || contributor.roles.first?.scheme == "marc:relators"
                else {
                    throw EPUB.CreationError.invalidMetadata("EPUB 2 contributor role")
                }
                attributes[.opfRole] = contributor.roles.first?.code
                attributes[.opfFileAs] = contributor.fileAs
            } else if !contributor.roles.isEmpty || contributor.fileAs != nil {
                let id = contributor.id ?? allocate("contributor", in: &identifiers)
                attributes[.id] = id
                for role in contributor.roles {
                    var refinement = ["refines": "#" + id]
                    refinement[.scheme] = role.scheme
                    result.append(.property("role", role.code, attributes: refinement))
                }
                if let fileAs = contributor.fileAs {
                    result.append(.property("file-as", fileAs, attributes: ["refines": "#" + id]))
                }
            }
            result.append(.dublinCore(field, contributor.name, attributes: attributes))
        }
        if version == .epub2, let first = collections.first {
            guard collections.count == 1, first.kind == .series, first.parentID == nil,
                first.id == nil, first.identifier == nil, !trim(first.name).isEmpty
            else {
                throw EPUB.CreationError.invalidMetadata("EPUB 2 series")
            }
            result.append(.legacy(series, first.name))
            if let position = first.position {
                guard let value = Double(position), value.isFinite else {
                    throw EPUB.CreationError.invalidMetadata("series position")
                }
                result.append(.legacy(seriesIndex, position))
            }
        } else {
            for collection in collections {
                guard !trim(collection.name).isEmpty,
                    collection.parentID.map({ collectionIDs.contains($0) && $0 != collection.id }) ?? true
                else {
                    throw EPUB.CreationError.invalidMetadata("collection")
                }
                let id = collection.id ?? allocate("collection", in: &identifiers)
                var attributes = [MarkupAttribute.id.rawValue: id]
                attributes[.refines] = collection.parentID.map { "#" + $0 }
                result.append(.property("belongs-to-collection", collection.name, attributes: attributes))
                let refinement = ["refines": "#" + id]
                if let kind = collection.kind {
                    result.append(.property("collection-type", kind.rawValue, attributes: refinement))
                }
                if let position = collection.position {
                    let parts = position.split(separator: ".", omittingEmptySubsequences: false)
                    guard !parts.isEmpty,
                        parts.allSatisfy({ UInt32($0) != nil && $0.utf8.allSatisfy { (48...57).contains($0) } })
                    else {
                        throw EPUB.CreationError.invalidMetadata("collection position")
                    }
                    result.append(.property("group-position", position, attributes: refinement))
                }
                if let identifier = collection.identifier {
                    result.append(.property("dcterms:identifier", identifier, attributes: refinement))
                }
            }
        }
        return try (result + additional).map(markup).joined()
    }

    static func allocate(_ base: String, in identifiers: inout Set<String>) -> String {
        var id = base
        var suffix = 2
        while !identifiers.insert(id).inserted {
            id = "\(base)-\(suffix)"
            suffix += 1
        }
        return id
    }

    static func markup(_ entry: Entry) throws -> String {
        var attributes = entry.attributes
        if let namespace = entry.namespace {
            let parts = entry.name.split(separator: ":", maxSplits: 1)
            if parts.count == 2 {
                attributes["xmlns:" + parts[0]] = namespace
            } else if namespace != opf {
                attributes[.xmlns] = namespace
            }
        }
        let content = try entry.content.map { child in
            switch child {
            case let .text(value): PublicationXML.escape(value)
            case let .element(element): try markup(element)
            }
        }.joined()
        return try RichTextXML.element(entry.name, attributes: attributes, content: content.isEmpty ? nil : content)
    }

    private static func trim(_ value: String) -> String {
        value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
