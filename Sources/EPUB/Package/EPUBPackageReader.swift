import EBOOKCore

import struct Foundation.URLComponents

enum EPUBPackageReader {
    private static let opf = XMLNamespace.opf

    static func readManifest(
        from package: PublicationXML.Element,
        path: String,
        archive: EPUBArchive
    ) -> (ordered: [EPUB.Resource], byID: [String: EPUB.Resource], diagnostics: [EPUB.Diagnostic]) {
        var ordered: [EPUB.Resource] = []
        var byID: [String: EPUB.Resource] = [:]
        var locations: Set<EPUB.Resource.Location> = []
        var diagnostics: [EPUB.Diagnostic] = []
        let items = package.first("manifest", in: opf)?.all("item", in: opf) ?? []
        for item in items {
            let context = item.attributes["id"] ?? item.attributes["href"] ?? "manifest/item"
            guard let id = item.attributes["id"], !id.isEmpty,
                let href = item.attributes["href"], let location = location(of: href, relativeTo: path),
                let mediaType = item.attributes["media-type"], !mediaType.isEmpty
            else {
                diagnostics.append(EPUB.Diagnostic(code: .invalidManifestItem, context: context))
                continue
            }
            guard byID[id] == nil, locations.insert(location).inserted else {
                diagnostics.append(EPUB.Diagnostic(code: .duplicateManifestItem, context: context))
                continue
            }
            if case let .archive(path) = location, !archive.contains(path) {
                diagnostics.append(EPUB.Diagnostic(code: .missingResource, context: path))
            }
            let resource = EPUB.Resource(
                id: id,
                href: href,
                mediaType: mediaType,
                properties: tokens(item.attributes["properties"]),
                fallbackID: item.attributes["fallback"],
                fallbackStyleID: item.attributes["fallback-style"],
                requiredNamespace: item.attributes["required-namespace"],
                requiredModules: item.attributes["required-modules"].map(EPUBManifestFallback.modules) ?? [],
                mediaOverlayID: item.attributes["media-overlay"],
                location: location
            )
            ordered.append(resource)
            byID[id] = resource
        }
        return (ordered, byID, diagnostics)
    }

    static func readNavigationDocument(
        version: EPUB.Version,
        spine: PublicationXML.Element?,
        resources: [EPUB.Resource],
        byID: [String: EPUB.Resource],
        diagnostics: inout [EPUB.Diagnostic]
    ) -> EPUB.Resource? {
        switch version {
        case .epub2:
            if let resource = ncxResource(in: spine, byID: byID) { return resource }
            diagnostics.append(
                EPUB.Diagnostic(code: .missingNavigationDocument, context: spine?.attributes["toc"] ?? "spine/@toc")
            )
        case .epub3:
            let candidates = resources.filter { $0.properties.contains(EPUBManifestProperty.navigation) }
            if candidates.count == 1 { return candidates.first }
            diagnostics.append(EPUB.Diagnostic(code: .missingNavigationDocument, context: "manifest"))
        }
        return nil
    }

    static func ncxResource(in spine: PublicationXML.Element?, byID: [String: EPUB.Resource]) -> EPUB.Resource? {
        guard let id = spine?.attributes["toc"], let resource = byID[id], resource.mediaType == MediaType.ncx,
            case .archive = resource.location
        else { return nil }
        return resource
    }

    static func readSpine(
        from spine: PublicationXML.Element?,
        resources: [String: EPUB.Resource],
        renditionMarkup: EPUBRenditionMarkup?,
        diagnostics: inout [EPUB.Diagnostic]
    ) -> [EPUB.SpineItem] {
        let items = spine?.all("itemref", in: opf) ?? []
        if items.isEmpty { diagnostics.append(EPUB.Diagnostic(code: .missingSpine, context: "spine")) }
        return items.compactMap { item in
            guard let id = item.attributes["idref"], resources[id] != nil else {
                diagnostics.append(
                    EPUB.Diagnostic(code: .unresolvedSpineItem, context: item.attributes["idref"] ?? "itemref")
                )
                return nil
            }
            let properties = tokens(item.attributes["properties"])
            let settings = renditionMarkup?.readSpineItem(
                properties: properties,
                resourceID: id,
                diagnostics: &diagnostics
            )
            return EPUB.SpineItem(
                resourceID: id,
                isLinear: item.attributes["linear"] != "no",
                properties: properties,
                settings: settings ?? (EPUB.Rendition(), nil)
            )
        }
    }

    private static func tokens(_ text: String?) -> [String] {
        text?.split(whereSeparator: \.isWhitespace).map(String.init) ?? []
    }

    static func location(of href: String, relativeTo packagePath: String) -> EPUB.Resource.Location? {
        guard let url = URLComponents(string: href), !href.isEmpty else { return nil }
        if url.scheme != nil || url.host != nil { return .remote(href: href) }
        guard url.fragment == nil, url.query == nil else { return nil }
        guard !url.percentEncodedPath.isEmpty,
            let path = EPUBArchive.resolve(url.percentEncodedPath, relativeTo: packagePath)
        else { return nil }
        return .archive(path: path)
    }
}
