public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
    import Foundation
#else
    public import Foundation
#endif

extension EPUB {
    public enum CreationError: Error, Equatable {
        case missingField(String)
        case invalidIdentifier(String)
        case duplicateIdentifier(String)
        case invalidPath(String)
        case duplicatePath(String)
        case invalidResource(id: String, field: String)
        case fontObfuscationUnavailable(String)
        case invalidNavigation(String)
        case invalidCover(String)
        case invalidReadingOrder(String)
        case unresolvedReference(id: String, reference: String)
        case invalidModificationDate
        case renditionRequiresEPUB3
        case mediaOverlaysRequireEPUB3
        case packageCollectionsRequireEPUB3
        case landmarksRequireEPUB3
        case invalidMetadata(String)
    }

    public struct Asset: Sendable {
        public enum Source: Sendable {
            /// The original file bytes and the unescaped, root-relative path inside the EPUB.
            case file(path: String, data: Data)
            case remote(href: String)
        }

        public let id: String
        public let mediaType: PublicationMediaType
        public let source: Source
        public let properties: [String]
        public let fallbackID: String?
        public let fallbackStyleID: String?
        public let requiredNamespace: String?
        public let requiredModules: [String]
        public let mediaOverlayID: String?
        /// Applies IDPF obfuscation to an embedded font when the `EPUBFontObfuscation` package trait is enabled.
        public let obfuscateFont: Bool

        public init(
            id: String,
            mediaType: PublicationMediaType,
            source: Source,
            properties: [String] = [],
            fallbackID: String? = nil,
            fallbackStyleID: String? = nil,
            requiredNamespace: String? = nil,
            requiredModules: [String] = [],
            mediaOverlayID: String? = nil,
            obfuscateFont: Bool = false
        ) {
            self.id = id
            self.mediaType = mediaType
            self.source = source
            self.properties = properties
            self.fallbackID = fallbackID
            self.fallbackStyleID = fallbackStyleID
            self.requiredNamespace = requiredNamespace
            self.requiredModules = requiredModules
            self.mediaOverlayID = mediaOverlayID
            self.obfuscateFont = obfuscateFont
        }
    }

    /// Packages ready-to-use resources as EPUB 2 or EPUB 3.
    /// Supply a local NCX for EPUB 2 or a local XHTML navigation document for EPUB 3.
    /// For EPUB 2, the NCX's `dtb:uid` must match `identifier`. For EPUB 3, the packager
    /// derives a compatibility NCX from the XHTML table of contents when it has local links.
    public init(
        version: Version,
        title: String,
        language: LanguageTag,
        identifier: PublicationIdentifier,
        authors: [String] = [],
        assets: [Asset],
        readingOrder: [SpineItem],
        navigationID: String,
        coverImageID: String? = nil,
        guide: [GuideReference] = [],
        modifiedAt: Date = .now,
        rendition: Rendition = .init(),
        pageProgressionDirection: PageProgressionDirection? = nil,
        mediaOverlays: [MediaOverlay] = [],
        mediaOverlayMetadata: MediaOverlayMetadata = .init(),
        contributors: [Contributor] = [],
        collections: [Collection] = [],
        additionalMetadata: [MetadataEntry] = [],
        packageCollections: [PackageCollection] = [],
        metadataPrefixes: String? = nil
    ) throws {
        try self.init(
            version: version,
            title: title,
            language: language.rawValue,
            identifier: identifier.rawValue,
            authors: authors,
            assets: assets,
            readingOrder: readingOrder,
            navigationID: navigationID,
            coverImageID: coverImageID,
            guide: guide,
            modifiedAt: modifiedAt,
            rendition: rendition,
            pageProgressionDirection: pageProgressionDirection,
            mediaOverlays: mediaOverlays,
            mediaOverlayMetadata: mediaOverlayMetadata,
            contributors: contributors,
            collections: collections,
            additionalMetadata: additionalMetadata,
            packageCollections: packageCollections,
            metadataPrefixes: metadataPrefixes
        )
    }

    public init(
        version: Version,
        title: String,
        language: String,
        identifier: String,
        authors: [String] = [],
        assets: [Asset],
        readingOrder: [SpineItem],
        navigationID: String,
        coverImageID: String? = nil,
        guide: [GuideReference] = [],
        modifiedAt: Date = .now,
        rendition: Rendition = .init(),
        pageProgressionDirection: PageProgressionDirection? = nil,
        mediaOverlays: [MediaOverlay] = [],
        mediaOverlayMetadata: MediaOverlayMetadata = .init(),
        contributors: [Contributor] = [],
        collections: [Collection] = [],
        additionalMetadata: [MetadataEntry] = [],
        packageCollections: [PackageCollection] = [],
        metadataPrefixes: String? = nil
    ) throws {
        for (name, value) in [("title", title), ("language", language), ("identifier", identifier)] {
            guard value.contains(where: { !$0.isWhitespace }) else {
                throw CreationError.missingField(name)
            }
        }
        guard version == .epub3 || packageCollections.isEmpty else {
            throw CreationError.packageCollectionsRequireEPUB3
        }
        guard version == .epub3 || (rendition == Rendition() && pageProgressionDirection == nil) else {
            throw CreationError.renditionRequiresEPUB3
        }
        guard
            version == .epub3
                || (mediaOverlays.isEmpty && mediaOverlayMetadata == MediaOverlayMetadata())
        else {
            throw CreationError.mediaOverlaysRequireEPUB3
        }
        let prepared = try EPUBMediaOverlayWriter.prepare(
            assets: assets,
            overlays: mediaOverlays,
            metadata: mediaOverlayMetadata
        )
        let authoring = EPUBPackageWriter(version: version)
        let archive = try authoring.makeArchive(
            title: title,
            language: language,
            identifier: identifier,
            authors: authors,
            assets: prepared.assets,
            readingOrder: readingOrder,
            navigationID: navigationID,
            coverImageID: coverImageID,
            guide: guide,
            modifiedAt: modifiedAt,
            rendition: rendition,
            pageProgressionDirection: pageProgressionDirection,
            mediaOverlayMetadata: prepared.metadata,
            additionalMetadata: additionalMetadata,
            contributors: contributors,
            collections: collections,
            packageCollections: packageCollections,
            metadataPrefixes: metadataPrefixes
        )
        try self.init(
            archive: archive,
            packagePath: nil,
            mode: .strict,
            fixedLayoutValidation: .onOpen,
            mediaOverlayValidation: .onOpen
        )
        guard try !tableOfContents().isEmpty else { throw CreationError.invalidNavigation(navigationID) }
        try validatePageList(checkAnchors: true)
        try validatePackageCollectionLinks()
        try validateLandmarks(checkAnchors: true)
    }
}
