public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
    import Foundation
#else
    public import Foundation
#endif

extension EPUB {
    /// Errors reported when creating or packaging a publication.
    public enum CreationError: Error, Equatable {
        /// A required field was omitted or left empty.
        case missingField(String)
        /// The supplied identifier is incompatible with the required identifier syntax.
        case invalidIdentifier(String)
        /// The identifier is already used by another item in the package.
        case duplicateIdentifier(String)
        /// The resource path is invalid for the archive.
        case invalidPath(String)
        /// Another resource uses the same archive path.
        case duplicatePath(String)
        /// The resource is malformed or missing a required field.
        case invalidResource(id: String, field: String)
        /// The requested font obfuscation is unavailable for the resource or build configuration.
        case fontObfuscationUnavailable(String)
        /// The navigation document is missing, unsupported, or incompatible with the selected version.
        case invalidNavigation(String)
        /// The cover reference does not point to a valid image resource.
        case invalidCover(String)
        /// The spine does not describe a usable reading order.
        case invalidReadingOrder(String)
        /// The item references an identifier or location that does not exist in the package.
        case unresolvedReference(id: String, reference: String)
        /// The modification timestamp cannot be serialized in the OPF.
        case invalidModificationDate
        /// The requested rendition settings require EPUB 3.
        case renditionRequiresEPUB3
        /// Media overlays require EPUB 3.
        case mediaOverlaysRequireEPUB3
        /// Package collections require EPUB 3.
        case packageCollectionsRequireEPUB3
        /// Landmarks navigation requires EPUB 3.
        case landmarksRequireEPUB3
        /// A metadata entry is invalid or cannot be serialized.
        case invalidMetadata(String)
    }

    public struct Asset: Sendable {
        /// Where the resource bytes are stored or referenced.
        public enum Source: Sendable {
            /// The original file bytes and the unescaped, root-relative path inside the EPUB.
            case file(path: String, data: Data)
            /// A resource referenced by an external URL.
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

        /// Creates a `Asset` value.
        ///
        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - mediaType: MIME type of the content or resource.
        ///   - source: Source of the resource or item to move.
        ///   - properties: Vocabulary tokens to declare on the manifest item or spine item.
        ///   - fallbackID: Manifest ID of the next resource in the fallback chain.
        ///   - fallbackStyleID: Manifest ID of the EPUB 2 fallback stylesheet.
        ///   - requiredNamespace: EPUB 2 namespace required to render the resource.
        ///   - requiredModules: EPUB 2 modules required to render the resource.
        ///   - mediaOverlayID: Manifest ID of the media overlay for this resource.
        ///   - obfuscateFont: Whether to apply IDPF font obfuscation when the package trait is enabled.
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
    ///
    /// - Parameters:
    ///   - version: Format version to use.
    ///   - title: Title of the publication or content item.
    ///   - language: Primary BCP 47 language tag for the publication.
    ///   - identifier: Publication identifier to store in the package or document metadata.
    ///   - authors: Publication or section authors in display order.
    ///   - assets: Prepared resources to include in the EPUB manifest.
    ///   - readingOrder: Spine items in reading order.
    ///   - navigationID: Manifest ID of the NCX or XHTML navigation document.
    ///   - coverImageID: Manifest ID of the cover image.
    ///   - guide: EPUB 2 guide references.
    ///   - modifiedAt: Modification timestamp to record in the EPUB package.
    ///   - rendition: Layout, orientation, and spread settings to apply.
    ///   - pageProgressionDirection: Direction in which pages advance.
    ///   - mediaOverlays: Media overlays that synchronize audio with publication text.
    ///   - mediaOverlayMetadata: Playback metadata for the publication’s media overlays.
    ///   - contributors: Contributor records and roles to write to the OPF.
    ///   - collections: Series or other collection memberships to record in the OPF.
    ///   - additionalMetadata: Extra OPF metadata entries to write in order.
    ///   - packageCollections: OPF package collections to include in EPUB 3.
    ///   - metadataPrefixes: Prefix declarations to write on the EPUB 3 package element.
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

    /// Creates a `EPUB` value.
    ///
    /// - Parameters:
    ///   - version: Format version to use.
    ///   - title: Title of the publication or content item.
    ///   - language: Primary BCP 47 language tag for the publication.
    ///   - identifier: Publication identifier to store in the package or document metadata.
    ///   - authors: Publication or section authors in display order.
    ///   - assets: Prepared resources to include in the EPUB manifest.
    ///   - readingOrder: Spine items in reading order.
    ///   - navigationID: Manifest ID of the NCX or XHTML navigation document.
    ///   - coverImageID: Manifest ID of the cover image.
    ///   - guide: EPUB 2 guide references.
    ///   - modifiedAt: Modification timestamp to record in the EPUB package.
    ///   - rendition: Layout, orientation, and spread settings to apply.
    ///   - pageProgressionDirection: Direction in which pages advance.
    ///   - mediaOverlays: Media overlays that synchronize audio with publication text.
    ///   - mediaOverlayMetadata: Playback metadata for the publication’s media overlays.
    ///   - contributors: Contributor records and roles to write to the OPF.
    ///   - collections: Series or other collection memberships to record in the OPF.
    ///   - additionalMetadata: Extra OPF metadata entries to write in order.
    ///   - packageCollections: OPF package collections to include in EPUB 3.
    ///   - metadataPrefixes: Prefix declarations to write on the EPUB 3 package element.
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
