import EBOOKCore
public import EPUB

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EPUB {
    /// Rebuilds an EPUB 2 publication as EPUB 3 using the editable book model.
    /// An existing EPUB 3 publication is returned directly.
    ///
    /// - Parameters:
    ///   - modifiedAt: Modification timestamp to record in the EPUB package.
    public func convertedToEPUB3(modifiedAt: Date = .now) throws -> EPUB {
        guard version == .epub2 else { return self }
        return try EBOOK(epub: self).epub(version: .epub3, modifiedAt: modifiedAt)
    }
}

extension EBOOK {
    public typealias PageProgressionDirection = EPUB.PageProgressionDirection

    /// Inserts complete XHTML and derives the chapter title from the document when omitted.
    public func addingChapter(
        _ document: EPUB.XHTMLDocument,
        id: String? = nil,
        title: String? = nil,
        path: String? = nil,
        readingOrder: ReadingOrder = .linear
    ) throws -> Self {
        let id = id ?? nextChapterID(explicitPath: path)
        return try addingChapter(
            explicitPath: path,
            document:
                Document(
                    id: id,
                    title: title ?? document.chapterTitle(number: chapters.count + 1),
                    path: path,
                    readingOrder: readingOrder,
                    root: Element.parse(document.data)
                )
        )
    }

    /// Creates a `EBOOK` value.
    ///
    /// - Parameters:
    ///   - book: Publication to import or edit.
    public init(epub book: EPUB) throws {
        let metadata = book.metadata
        var documents: [Document] = []
        var resources: [Resource] = []
        var documentOrder: [String: Int] = [:]
        var spine: [String: EPUB.SpineItem] = [:]
        for (index, item) in book.readingOrder.enumerated() where documentOrder[item.resourceID] == nil {
            documentOrder[item.resourceID] = index
            spine[item.resourceID] = item
        }

        let nativeNavigation = try book.tableOfContents()
        var labels: [String: String] = [:]
        func navigationItem(_ item: EPUB.NavigationItem) -> NavigationItem {
            let target: String?
            if let destination = item.target {
                let path = destination.path
                if labels[path] == nil { labels[path] = item.title }
                target = PublicationURL.href(for: path) + (destination.fragment.map(fragmentHref) ?? "")
            } else {
                target = item.href
            }
            return .init(title: item.title, target: target, children: item.children.map(navigationItem))
        }
        let navigation = nativeNavigation.map(navigationItem)
        let legacyNavigationID = book.legacyNavigationDocument?.id

        for resource in book.resources {
            if resource.id == legacyNavigationID { continue }
            let isNavigation = resource.id == book.navigationDocument?.id
            if isNavigation && (book.version == .epub2 || spine[resource.id] == nil) { continue }
            switch resource.location {
            case let .archive(path):
                let data = try book.resourceData(id: resource.id)
                let editable =
                    resource.publicationMediaType == .html || resource.mediaType == MediaType.xhtml.rawValue
                    || (spine[resource.id] != nil
                        && [MediaType.svg.rawValue, MediaType.dtbook.rawValue].contains(resource.mediaType))
                if editable {
                    let root = try Element(
                        PublicationXML(data: data, html: resource.publicationMediaType == .html).root
                    )
                    let title =
                        labels[path] ?? root[child: .head]?[child: .title]?.text
                        ?? root[child: .title]?.text ?? resource.id
                    documents.append(
                        .init(
                            id: resource.id,
                            title: title,
                            path: path,
                            readingOrder: .init(isLinear: spine[resource.id]?.isLinear),
                            mediaType: .init(rawValue: resource.mediaType),
                            properties: resource.properties.map(ManifestProperty.init(rawValue:)),
                            root: root
                        )
                    )
                    if let item = spine[resource.id] {
                        documents[documents.count - 1].fixedPage = book.effectiveRendition(for: item).layout == .prePaginated
                    }
                } else {
                    resources.append(
                        .init(
                            id: resource.id,
                            mediaType: .init(rawValue: resource.mediaType),
                            source: .file(path: path, data: data),
                            properties: resource.properties.map(ManifestProperty.init(rawValue:))
                        )
                    )
                }
            case let .remote(href):
                resources.append(
                    .init(
                        id: resource.id,
                        mediaType: .init(rawValue: resource.mediaType),
                        source: .remote(href: href),
                        properties: resource.properties.map(ManifestProperty.init(rawValue:))
                    )
                )
            }
        }
        let index = Dictionary(uniqueKeysWithValues: book.resources.enumerated().map { ($1.id, $0) })
        documents.sort { a, b in
            let left = documentOrder[a.id] ?? book.readingOrder.count + (index[a.id] ?? 0)
            let right = documentOrder[b.id] ?? book.readingOrder.count + (index[b.id] ?? 0)
            return left < right
        }
        let cover = book.coverImage?.id
        self.init(
            metadata: metadata,
            documents: documents,
            resources: resources,
            navigation: navigation,
            coverResourceID: cover
        )
        pageProgressionDirection = book.pageProgressionDirection
    }

    /// Builds a new EPUB from this book's content and metadata.
    ///
    /// - Parameters:
    ///   - version: Format version to use.
    ///   - modifiedAt: Modification timestamp to record in the EPUB package.
    public func epub(version: EPUB.Version = .epub3, modifiedAt: Date = .now) throws -> EPUB {
        try resolvingResources().exportEPUB(version: version, modifiedAt: modifiedAt, profiles: .init([]))
    }

    func exportEPUB(version: EPUB.Version, modifiedAt: Date, profiles: EPUBProfiles) throws -> EPUB {
        var copy = self
        if !coverAttributes.isEmpty, let coverResourceID,
            let cover = resources.first(where: { $0.id == coverResourceID }),
            case let .file(path, _) = cover.source
        {
            let page = try copy.availableLocation(
                prefix: "cover-page",
                directory: pathLayout.chapters.isEmpty ? "text" : pathLayout.chapters,
                ext: "xhtml"
            )
            var attrs = coverAttributes
            attrs[.src] = PublicationURL.href(for: path, relativeTo: page.path)
            attrs[.alt] = attrs[.alt] ?? metadata.title ?? ""
            let document = Document(
                id: page.id,
                title: metadata.title ?? "Cover",
                path: page.path,
                language: metadata.language,
                readingOrder: .nonLinear,
                content: [.element(.init(.img, attributes: attrs))]
            )
            copy.documents.insert(document, at: 0)
            try copy.linkStylesheets(in: 0)
        }
        var result = try copy.makeEPUB(version: version, modifiedAt: modifiedAt, profiles: profiles)
        result.pathLayout = pathLayout
        return result
    }

    private func makeEPUB(version: EPUB.Version, modifiedAt: Date, profiles: EPUBProfiles) throws -> EPUB {
        let title = try requiredTitle()
        let language = metadata.language ?? "und"
        let identifier = metadata.identifier ?? generatedIdentifier
        var assets = try epubAssets(for: version)
        var ids = Set(assets.map(\.id))
        let navExtension = version == .epub2 ? ".ncx" : ".xhtml"
        var paths = Set(
            assets.compactMap { asset -> String? in
                if case let .file(path, _) = asset.source, path.lowercased().hasSuffix(navExtension) {
                    String(path.dropLast(navExtension.count)).lowercased()
                } else {
                    nil
                }
            }
        )
        let navID = Self.allocateID("navigation", used: &ids)
        let navPath = Self.allocateID("navigation", used: &paths) + navExtension
        let items = navigation.isEmpty ? defaultNavigation() : navigation
        var nav = try navigationDocument(items: items, at: navPath, identifier: identifier, version: version)
        try addProfileLandmarks(profiles, navigation: &nav, path: navPath)
        let navMediaType: MediaType = version == .epub2 ? .ncx : .xhtml
        assets.append(
            .init(id: navID, mediaType: navMediaType, source: .file(path: navPath, data: try nav.data()))
        )
        var readingOrder = documents.compactMap { document in
            document.isLinear.map {
                EPUB.SpineItem(resourceID: document.id, isLinear: $0,
                    rendition: version == .epub3 && document.fixedPage ? .init(layout: .prePaginated) : .init())
            }
        }
        if profiles.kindle {
            readingOrder.insert(.init(resourceID: navID), at: readingOrder.firstIndex(where: \.isLinear) ?? 0)
        }
        let cover: String?
        if let coverResourceID, let resource = resources.first(where: { $0.id == coverResourceID }) {
            cover =
                assets.first(where: { asset in
                    if case let .file(path, _) = resource.source, case let .file(assetPath, _) = asset.source {
                        return path == assetPath
                    }
                    return asset.id == coverResourceID
                })?.id
        } else {
            cover = coverResourceID
        }
        return try EPUB(
            version: version,
            title: title,
            language: language,
            identifier: identifier,
            assets: assets,
            readingOrder: readingOrder,
            navigationID: navID,
            coverImageID: cover,
            modifiedAt: modifiedAt,
            pageProgressionDirection: version == .epub3 ? pageProgressionDirection : nil,
            contributors: EPUBMetadata.contributors(for: metadata),
            collections: EPUBMetadata.collections(for: metadata, reservedIDs: Set(assets.map(\.id))),
            additionalMetadata: EPUBMetadata.entries(for: metadata, version: version, assets: assets),
            metadataPrefixes: EPUBMetadata.prefixes(for: metadata)
        )
    }

    private func epubAssets(for version: EPUB.Version) throws -> [EPUB.Asset] {
        var ids: Set<String> = []
        var paths: Set<String> = []
        func index(id: String, path: String?) throws {
            guard ids.insert(id).inserted else { throw Failure.duplicateID(id) }
            if let path, !paths.insert(path).inserted { throw Failure.duplicatePath(path) }
        }

        let logicalIDs = documents.map(\.id) + resources.map(\.id)
        var reservedIDs: Set<String> = []
        for id in logicalIDs where !reservedIDs.insert(id).inserted { throw Failure.duplicateID(id) }
        var assets: [EPUB.Asset] = []
        for document in documents {
            try index(id: document.id, path: document.path)
            let root = document.root
            let inferred = manifestProperties(root, mediaType: document.mediaType)
            let assetSource = EPUB.Asset.Source.file(path: document.path, data: try root.data())
            let properties = flags(
                document.properties + inferred.filter { !document.properties.contains($0) },
                for: version
            )
            assets.append(
                .init(
                    id: document.id,
                    mediaType: document.mediaType,
                    source: assetSource,
                    properties: properties.map(\.rawValue)
                )
            )
        }
        for resource in resources {
            let source: EPUB.Asset.Source
            let assetID: String
            switch resource.source {
            case let .file(path, data):
                assetID =
                    PublicationXML.isNCName(resource.id) ? resource.id : Self.allocateID("asset", used: &reservedIDs)
                try index(id: assetID, path: path)
                source = .file(path: path, data: data)
            case let .remote(href):
                assetID = resource.id
                try index(id: assetID, path: nil)
                source = .remote(href: href)
            }
            assets.append(
                .init(
                    id: assetID,
                    mediaType: resource.mediaType,
                    source: source,
                    properties: flags(resource.properties, for: version).map(\.rawValue)
                )
            )
        }
        return assets
    }

    private func manifestProperties(_ root: Element, mediaType: MediaType) -> [ManifestProperty] {
        guard mediaType == .xhtml else { return [] }
        var flags: Set<ManifestProperty> = []
        for element in root.descendants() {
            switch element.tag {
            case .svg: flags.insert(.svg)
            case .math: flags.insert(.mathML)
            case .script, .form: flags.insert(.scripted)
            default: break
            }
            if element.attributes.keys.contains(where: { $0.hasPrefix("on") }) { flags.insert(.scripted) }
            for key in [MarkupAttribute.src, .poster, .data] {
                if let location = element.attributes[key], location.hasPrefix("https:") || location.hasPrefix("http:") {
                    flags.insert(.remoteResources)
                }
            }
        }
        return flags.sorted { $0.rawValue < $1.rawValue }
    }

    func defaultNavigation() -> [NavigationItem] {
        documents.filter { $0.readingOrder == .linear }.map {
            .init(title: $0.title, target: PublicationURL.href(for: $0.path))
        }
    }

    private func flags(_ properties: [ManifestProperty], for version: EPUB.Version) -> [ManifestProperty] {
        version == .epub2 ? [] : properties.filter { $0 != .navigation && $0 != .coverImage }
    }

    private func navigationDocument(
        items: [NavigationItem],
        at path: String,
        identifier: String,
        version: EPUB.Version
    ) throws -> Element {
        guard !items.isEmpty else { throw Failure.missingField("navigation") }
        func relative(_ href: String) -> String {
            if case let .local(destination, fragment) = PublicationURL.linkDestination(
                href,
                relativeTo: "navigation.xhtml"
            ) {
                return PublicationURL.href(for: destination, relativeTo: path) + (fragment.map(fragmentHref) ?? "")
            }
            return href
        }
        if version == .epub2 {
            var playOrder = 0
            func point(_ item: NavigationItem) -> [Node] {
                guard let target = item.target else { return item.children.flatMap(point) }
                playOrder += 1
                let count = playOrder
                return [
                    .element(
                        Element(
                            "navPoint",
                            attributes: [
                                MarkupAttribute.id.rawValue: "ebook-nav-\(count)", "playOrder": String(count),
                            ],
                            children: [
                                .element(Element("navLabel", children: [.element(Element("text", text: item.title))])),
                                .element(
                                    Element("content", attributes: [MarkupAttribute.src.rawValue: relative(target)])
                                ),
                            ] + item.children.flatMap(point)
                        )
                    )
                ]
            }
            func depth(_ items: [NavigationItem]) -> Int {
                items.map { ($0.target == nil ? 0 : 1) + depth($0.children) }.max() ?? 0
            }
            let head = Element(
                .head,
                children: [
                    ("dtb:uid", identifier), ("dtb:depth", String(depth(items))),
                    ("dtb:totalPageCount", "0"), ("dtb:maxPageNumber", "0"),
                ].map { name, value in .element(Element(.meta, attributes: [.name: name, .content: value])) }
            )
            let title = Element("docTitle", children: [.element(Element("text", text: metadata.title ?? "Contents"))])
            return Element(
                "ncx",
                attributes: ["xmlns": XMLNamespace.ncx, "version": "2005-1"],
                children: [
                    .element(head), .element(title), .element(Element("navMap", children: items.flatMap(point))),
                ]
            )
        }
        func list(_ items: [NavigationItem]) -> Element {
            Element(
                .ol,
                children: items.map { item in
                    let label =
                        item.target.map { Element(.a, text: item.title, attributes: [.href: relative($0)]) }
                        ?? Element(.span, text: item.title)
                    let nested = item.children.isEmpty ? [] : [list(item.children)]
                    return .element(Element(.li, children: ([label] + nested).map(Node.element)))
                }
            )
        }
        let generated = Element(
            .nav,
            attributes: [MarkupAttribute.epubType.rawValue: "toc"],
            children: [
                .element(Element(.h1, text: metadata.title ?? "Contents")), .element(list(items)),
            ]
        )
        return Document(
            id: "navigation",
            title: metadata.title ?? "Contents",
            language: metadata.language,
            content: [.element(generated)]
        ).root
    }

}
