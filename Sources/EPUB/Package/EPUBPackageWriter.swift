import EBOOKCore
import ZIPFoundation

#if canImport(FoundationEssentials)
    import FoundationEssentials
    import Foundation
#else
    import Foundation
#endif

struct EPUBPackageWriter {
    let version: EPUB.Version

    private typealias Asset = EPUB.Asset
    private typealias CreationError = EPUB.CreationError
    private static let container = """
        <?xml version="1.0" encoding="UTF-8"?>
        <container version="1.0" xmlns="\(XMLNamespace.ocf)">
        <rootfiles><rootfile full-path="\(EPUBArchive.Path.defaultPackage)" media-type="\(MediaType.opf)"/></rootfiles>
        </container>
        """

    func makeArchive(
        title: String,
        language: String,
        identifier: String,
        authors: [String],
        assets: [EPUB.Asset],
        readingOrder: [EPUB.SpineItem],
        navigationID: String,
        coverImageID: String?,
        guide: [EPUB.GuideReference],
        modifiedAt: Date,
        rendition: EPUB.Rendition,
        pageProgressionDirection: EPUB.PageProgressionDirection?,
        mediaOverlayMetadata: EPUB.MediaOverlayMetadata,
        additionalMetadata: [EPUB.MetadataEntry],
        contributors: [EPUB.Contributor],
        collections: [EPUB.Collection],
        packageCollections: [EPUB.PackageCollection],
        metadataPrefixes: String?
    ) throws -> Archive {
        let index = try indexAssets(assets)
        let navType = version == .epub2 ? MediaType.ncx : MediaType.xhtml
        guard let nav = index[navigationID], nav.mediaType.rawValue == navType,
            case .file(let navigationPath, let navigationData) = nav.source
        else {
            throw CreationError.invalidNavigation(navigationID)
        }
        if version == .epub2 {
            let namespace = XMLNamespace.ncx
            let navigation = try? PublicationXML(data: navigationData)
            let head = navigation?.root.first(.head, in: namespace)
            guard
                head?.all(.meta, in: namespace).contains(where: {
                    $0.attributes[.name] == "dtb:uid" && $0.attributes[.content] == identifier
                }) == true
            else { throw CreationError.invalidNavigation(navigationID) }
        }
        if let coverImageID {
            guard let image = index[coverImageID], image.mediaType.rawValue.hasPrefix(MediaType.imagePrefix),
                case .file = image.source
            else {
                throw CreationError.invalidCover(coverImageID)
            }
        }
        try validateReadingOrder(readingOrder, index: index)
        var identifiers = Set(index.keys)
        let metadataIDs =
            EPUBMetadataMarkup.identifiers(in: additionalMetadata)
            + contributors.compactMap(\.id) + collections.compactMap(\.id)
            + EPUBPackageCollectionMarkup.identifiers(in: packageCollections)
        for id in metadataIDs {
            guard PublicationXML.isNCName(id) else { throw CreationError.invalidIdentifier(id) }
            guard identifiers.insert(id).inserted else { throw CreationError.duplicateIdentifier(id) }
        }
        let packageID = EPUBMetadataMarkup.allocate("publication-id", in: &identifiers)
        let extra = try EPUBMetadataMarkup.write(
            contributors: contributors,
            collections: collections,
            additional: additionalMetadata,
            version: version,
            identifiers: &identifiers
        )
        let collectionXML = try EPUBPackageCollectionMarkup.write(packageCollections)
        let hasLegacyCover = additionalMetadata.contains { $0.kind == .legacy("cover") }
        let metadata = try metadata(
            packageID: packageID,
            title: title,
            language: language,
            identifier: identifier,
            authors: authors,
            coverImageID: coverImageID,
            hasLegacyCover: hasLegacyCover,
            modifiedAt: modifiedAt,
            rendition: rendition,
            mediaOverlayMetadata: mediaOverlayMetadata,
            extra: extra
        )
        let legacyNavigation: Asset?
        if version == .epub3, let root = try? PublicationXML(data: navigationData).root {
            let path = Self.legacyNavigationPath(avoiding: assets)
            if let data = try? EPUBNCXWriter.make(
                from: root,
                navigationPath: navigationPath,
                path: path,
                title: title,
                language: language,
                identifier: identifier
            ) {
                let id = EPUBMetadataMarkup.allocate("ncx", in: &identifiers)
                legacyNavigation = Asset(id: id, mediaType: .ncx, source: .file(path: path, data: data))
            } else {
                legacyNavigation = nil
            }
        } else {
            legacyNavigation = nil
        }

        let archive = try Archive(accessMode: .create)
        try EPUBArchive.add(EPUBArchive.mimetype, path: EPUBArchive.Path.mimetype, compression: .none, to: archive)
        try EPUBArchive.add(Data(Self.container.utf8), path: EPUBArchive.Path.container, to: archive)
        var obfuscatedPaths: [String] = []
        let publishedAssets = assets + (legacyNavigation.map { [$0] } ?? [])
        let manifest = try publishedAssets.map { asset in
            let href: String
            switch asset.source {
            case .file(let path, let data):
                href = EPUBArchive.href(for: path)
                if asset.obfuscateFont {
                    guard
                        let obfuscated = EPUBFontObfuscation.idpf.transform(data, identifier: identifier)
                    else {
                        throw CreationError.invalidResource(id: asset.id, field: "obfuscateFont")
                    }
                    try EPUBArchive.add(obfuscated, path: path, to: archive)
                    obfuscatedPaths.append(href)
                } else {
                    try EPUBArchive.add(data, path: path, to: archive)
                }
            case .remote(let link):
                href = link
            }
            if (asset.properties.contains(EPUBManifestProperty.navigation) && asset.id != navigationID)
                || (asset.properties.contains(EPUBManifestProperty.coverImage) && asset.id != coverImageID)
            {
                throw CreationError.invalidResource(id: asset.id, field: "properties")
            }
            return manifestItem(
                asset,
                href: href,
                navigationID: navigationID,
                coverImageID: coverImageID
            )
        }.joined()
        if !obfuscatedPaths.isEmpty {
            try EPUBArchive.add(
                EPUBFontObfuscation.idpfEncryptionDocument(paths: obfuscatedPaths),
                path: EPUBArchive.Path.encryption,
                to: archive
            )
        }
        let spineAttributes =
            attribute(.toc, version == .epub2 ? navigationID : legacyNavigation?.id)
            + attribute(.pageProgressionDirection, pageProgressionDirection?.rawValue)
        let spine = readingOrder.map { item in
            let linear = item.isLinear ? "" : attribute(.linear, "no")
            return
                "<itemref\(attribute(.idRef, item.resourceID))\(linear)\(properties(item.properties))/>"
        }.joined()
        let guideReferences = guide.map { reference in
            "<reference" + attribute(.type, reference.type) + attribute(.title, reference.title)
                + attribute(.href, reference.href) + "/>"
        }.joined()
        let guideXML = guideReferences.isEmpty ? "" : "<guide>\(guideReferences)</guide>"
        let package = """
            <?xml version="1.0" encoding="UTF-8"?>
            <package xmlns="\(XMLNamespace.opf)" version="\(version.rawValue)"\(attribute(.uniqueIdentifier, packageID))\(attribute(.prefix, version == .epub3 ? metadataPrefixes : nil))>
            \(metadata)<manifest>\(manifest)</manifest><spine\(spineAttributes)>\(spine)</spine>\(guideXML)\(collectionXML)
            </package>
            """
        try EPUBArchive.add(Data(package.utf8), path: EPUBArchive.Path.defaultPackage, to: archive)
        return archive
    }

    private static func legacyNavigationPath(avoiding assets: [Asset]) -> String {
        var used = Set(
            assets.compactMap { asset -> String? in
                guard case .file(let path, _) = asset.source, let root = path.split(separator: "/").first else {
                    return nil
                }
                let name = caseFold(String(root))
                return name.hasSuffix(".ncx") ? String(name.dropLast(4)) : nil
            }
        )
        return EPUBMetadataMarkup.allocate("toc", in: &used) + ".ncx"
    }

    private func indexAssets(_ assets: [Asset]) throws -> [String: Asset] {
        var index: [String: Asset] = [:]
        var paths: Set<String> = []
        var directories: [String: String] = [:]
        for asset in assets {
            guard PublicationXML.isNCName(asset.id) else {
                throw CreationError.invalidIdentifier(asset.id)
            }
            guard index[asset.id] == nil else { throw CreationError.duplicateIdentifier(asset.id) }
            let mediaType = asset.mediaType.rawValue.split(separator: "/", omittingEmptySubsequences: false)
            guard mediaType.count == 2, mediaType.allSatisfy({ !$0.isEmpty }),
                !asset.mediaType.rawValue.contains(where: \.isWhitespace)
                    || EPUBMediaOverlayPackage.isAudio(asset.mediaType.rawValue)
            else {
                throw CreationError.invalidResource(id: asset.id, field: "media-type")
            }
            if version == .epub2 && (!asset.properties.isEmpty || asset.mediaOverlayID != nil) {
                throw CreationError.invalidResource(
                    id: asset.id,
                    field: "EPUB 3 properties or media overlay"
                )
            }
            if asset.obfuscateFont {
                guard case .file(_, let data) = asset.source,
                    EPUBFontObfuscation.supports(mediaType: asset.mediaType.rawValue),
                    EPUBFontObfuscation.hasFontHeader(data)
                else {
                    throw CreationError.invalidResource(id: asset.id, field: "obfuscateFont")
                }
                guard EPUBFontObfuscation.isEnabled else { throw CreationError.fontObfuscationUnavailable(asset.id) }
            }
            switch asset.source {
            case .file(let path, _):
                guard Self.isResourcePath(path) else { throw CreationError.invalidPath(path) }
                let key = Self.caseFold(path)
                guard paths.insert(key).inserted, directories[key] == nil else {
                    throw CreationError.duplicatePath(path)
                }
                let components = path.split(separator: "/")
                var directory = ""
                for component in components.dropLast() {
                    directory += directory.isEmpty ? String(component) : "/\(component)"
                    let folded = Self.caseFold(directory)
                    guard !paths.contains(folded),
                        (directories[folded] ?? directory).utf8.elementsEqual(directory.utf8)
                    else {
                        throw CreationError.duplicatePath(path)
                    }
                    directories[folded] = directory
                }
            case .remote(let href):
                guard let url = URLComponents(string: href), url.host != nil,
                    let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http"
                else {
                    throw CreationError.invalidResource(id: asset.id, field: MarkupAttribute.href.rawValue)
                }
            }
            index[asset.id] = asset
        }
        for asset in assets {
            for reference in [asset.fallbackID, asset.mediaOverlayID].compactMap({ $0 }) {
                guard reference != asset.id, index[reference] != nil else {
                    throw CreationError.unresolvedReference(id: asset.id, reference: reference)
                }
            }
            guard asset.requiredModules.allSatisfy(EPUBManifestFallback.isModuleName) else {
                throw CreationError.invalidResource(id: asset.id, field: "required-modules")
            }
        }
        return index
    }

    private func validateReadingOrder(
        _ readingOrder: [EPUB.SpineItem],
        index: [String: Asset]
    )
        throws
    {
        guard readingOrder.contains(where: \.isLinear) else {
            throw CreationError.invalidReadingOrder("spine")
        }
        for item in readingOrder {
            guard let resource = index[item.resourceID], case .file = resource.source,
                version == .epub3 || item.properties.isEmpty
            else {
                throw CreationError.invalidReadingOrder(item.resourceID)
            }
        }
    }

    private func metadata(
        packageID: String,
        title: String,
        language: String,
        identifier: String,
        authors: [String],
        coverImageID: String?,
        hasLegacyCover: Bool,
        modifiedAt: Date,
        rendition: EPUB.Rendition,
        mediaOverlayMetadata: EPUB.MediaOverlayMetadata,
        extra: String
    ) throws -> String {
        var value = """
            <metadata xmlns:dc="\(XMLNamespace.dublinCore)" xmlns:opf="\(XMLNamespace.opf)">
            <dc:identifier\(attribute(.id, packageID))>\(PublicationXML.escape(identifier))</dc:identifier>
            <dc:title>\(PublicationXML.escape(title))</dc:title><dc:language>\(PublicationXML.escape(language))</dc:language>
            """
        for name in authors {
            guard name.contains(where: { !$0.isWhitespace }) else {
                throw CreationError.missingField("author")
            }
            value += "<dc:creator>\(PublicationXML.escape(name))</dc:creator>"
        }
        if let coverImageID, version == .epub2 || !hasLegacyCover {
            value += "<meta name=\"cover\"\(attribute(.content, coverImageID))/>"
        }
        if version == .epub3 {
            guard modifiedAt.timeIntervalSinceReferenceDate.isFinite else {
                throw CreationError.invalidModificationDate
            }
            value +=
                "<meta property=\"\(EPUBMetadataMarkup.modifiedProperty)\">\(modifiedAt.formatted(.iso8601))</meta>"
            value += EPUBRenditionMarkup.metadata(for: rendition)
            value += try EPUBMediaOverlayPackage.markup(for: mediaOverlayMetadata)
        }
        return value + extra + "</metadata>"
    }

    private func manifestItem(
        _ asset: Asset,
        href: String,
        navigationID: String,
        coverImageID: String?
    )
        -> String
    {
        var flags = asset.properties.filter {
            $0 != EPUBManifestProperty.navigation && $0 != EPUBManifestProperty.coverImage
        }
        if version == .epub3 {
            if asset.id == navigationID { flags.append(EPUBManifestProperty.navigation) }
            if asset.id == coverImageID { flags.append(EPUBManifestProperty.coverImage) }
        }
        return "<item" + attribute(.id, asset.id) + attribute(.href, href)
            + attribute(.mediaType, asset.mediaType.rawValue)
            + attribute(.fallback, asset.fallbackID) + attribute(.mediaOverlay, asset.mediaOverlayID)
            + attribute(.fallbackStyle, asset.fallbackStyleID)
            + attribute(.requiredNamespace, asset.requiredNamespace)
            + attribute(
                .requiredModules,
                asset.requiredModules.isEmpty ? nil : asset.requiredModules.joined(separator: ", ")
            )
            + properties(flags) + "/>"
    }

    private func properties(_ flags: [String]) -> String {
        flags.isEmpty ? "" : attribute(.properties, flags.joined(separator: " "))
    }

    private func attribute(_ name: MarkupAttribute, _ value: String?) -> String {
        guard let value else { return "" }
        return " \(name.rawValue)=\"\(PublicationXML.escape(value, attribute: true))\""
    }

    static func caseFold(_ name: String) -> String {
        name.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
    }

    static func isResourcePath(_ path: String) -> Bool {
        let folded = caseFold(path)
        let root = folded.prefix(while: { $0 != "/" })
        guard !EPUBArchive.Path.reservedRoots.contains(String(root)), path.utf8.count <= 65_535 else {
            return false
        }
        return path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy { component in
            !component.isEmpty && !component.hasSuffix(".") && component.utf8.count <= 255
                && component.unicodeScalars.allSatisfy { scalar in
                    switch scalar.value {
                    case 0...31, 127...159, 0xE000...0xF8FF, 0xFDD0...0xFDEF: false
                    default:
                        scalar.value & 0xFFFF < 0xFFFE && !"\"*:<>?\\|".unicodeScalars.contains(scalar)
                    }
                }
        }
    }

}
