@_exported public import EBOOKCore
import ZIPFoundation

#if canImport(FoundationEssentials)
    public import FoundationEssentials
    import class Foundation.FileHandle
#else
    public import Foundation
#endif

/// An EPUB 2 or EPUB 3 package with lazy access to its archive resources.
/// Copies can be edited independently.
public struct EPUB: Sendable, PublicationXPathQueryable {
    public typealias PathLayout = BookPathLayout
    /// OPF-relative paths for subsequent additions. Not persisted as publication metadata.
    public var pathLayout = PathLayout()
    var automaticStyleIDs: [String] = []
    public let version: Version
    public let packagePath: String
    public let packagePaths: [String]
    public let resources: [Resource]
    public let readingOrder: [SpineItem]
    public let rendition: Rendition
    public let pageProgressionDirection: PageProgressionDirection?
    public let mediaOverlayMetadata: MediaOverlayMetadata
    public let navigationDocument: Resource?
    package let legacyNavigationDocument: Resource?
    public let diagnostics: [Diagnostic]
    public let packageCollections: [PackageCollection]

    public var titles: [String] { access.withLock { _ in dublinCore?.all(.title, in: Self.dc).map(\.text) ?? [] } }
    public var title: String? { titles.first }
    public var authors: [String] { access.withLock { _ in unlockedAuthors } }

    public var packageMetadata: PackageMetadata {
        access.withLock { _ in unlockedPackageMetadata }
    }
    public var contributors: [Contributor] {
        access.withLock { _ in EPUBMetadataMarkup.contributors(in: metadataElement) }
    }
    public var translators: [Contributor] {
        contributors.filter { $0.roles.contains { $0.code == Contributor.Role.translator.code } }
    }
    public var illustrators: [Contributor] {
        contributors.filter { $0.roles.contains { $0.code == Contributor.Role.illustrator.code } }
    }
    public var series: [Collection] { collections.filter { $0.kind == .series } }
    public var collections: [Collection] {
        access.withLock { _ in
            EPUBMetadataMarkup.collections(in: metadataElement, prefixes: storage.package.root.attributes[.prefix])
        }
    }
    public var languages: [String] {
        access.withLock { _ in dublinCore?.all("language", in: Self.dc).map(\.text) ?? [] }
    }
    public var metadata: PublicationMetadata {
        access.withLock { _ in
            let metadata = unlockedPackageMetadata
            return EPUBMetadataMarkup.publicationMetadata(
                metadata,
                primaryIdentifier: unlockedIdentifier,
                contributors: EPUBMetadataMarkup.contributors(in: metadataElement),
                series: EPUBMetadataMarkup.collections(in: metadataElement, prefixes: metadata.prefixes)
                    .filter { $0.kind == .series },
                packagePath: packagePath
            )
        }
    }
    public var identifier: String? { access.withLock { _ in unlockedIdentifier } }

    public var languageTag: LanguageTag? { metadata.languageTag }
    public var publicationIdentifier: PublicationIdentifier? { identifier.map(PublicationIdentifier.init(rawValue:)) }

    public var coverImage: Resource? {
        access.withLock { _ in
            switch version {
            case .epub2:
                let properties = metadataElement?.first("x-metadata", in: Self.opf) ?? metadataElement
                let cover = properties?.all(.meta, in: Self.opf).first { $0.attributes[.name] == "cover" }
                guard let id = cover?.attributes[.content], let image = resourcesByID[id],
                    image.mediaType.hasPrefix(MediaType.imagePrefix)
                else { return nil }
                return image
            case .epub3:
                return resources.first { $0.properties.contains(EPUBManifestProperty.coverImage) }
            }
        }
    }

    public var guide: [GuideReference] { access.withLock { _ in unlockedGuide } }

    /// Opens the default package, or the given rootfile path in a multi-package container.
    ///
    /// - Parameters:
    ///   - url: URL to read from or write to.
    ///   - packagePath: Root-relative path of the OPF package document inside the archive.
    ///   - mode: Reading or validation mode to apply to the operation.
    ///   - linkValidation: When to validate internal publication links.
    ///   - fixedLayoutValidation: When to validate dimensions for fixed-layout resources.
    ///   - mediaOverlayValidation: When to validate media overlays.
    ///   - limits: Limits on the number of archive entries and their uncompressed sizes.
    public init(
        contentsOf url: URL,
        packagePath: String? = nil,
        mode: ReadingMode = .strict,
        linkValidation: LinkValidation = .onDemand,
        fixedLayoutValidation: FixedLayoutValidation = .onDemand,
        mediaOverlayValidation: MediaOverlayValidation = .onDemand,
        limits: ReadingLimits = .init()
    ) throws {
        try self.init(
            archive: Archive(url: url, accessMode: .read),
            packagePath: packagePath,
            mode: mode,
            linkValidation: linkValidation,
            fixedLayoutValidation: fixedLayoutValidation,
            mediaOverlayValidation: mediaOverlayValidation,
            limits: limits
        )
    }

    /// Opens the default package, or the given rootfile path in a multi-package container.
    ///
    /// - Parameters:
    ///   - data: Bytes of the publication or resource being read or stored.
    ///   - packagePath: Root-relative path of the OPF package document inside the archive.
    ///   - mode: Reading or validation mode to apply to the operation.
    ///   - linkValidation: When to validate internal publication links.
    ///   - fixedLayoutValidation: When to validate dimensions for fixed-layout resources.
    ///   - mediaOverlayValidation: When to validate media overlays.
    ///   - limits: Limits on the number of archive entries and their uncompressed sizes.
    public init(
        data: Data,
        packagePath: String? = nil,
        mode: ReadingMode = .strict,
        linkValidation: LinkValidation = .onDemand,
        fixedLayoutValidation: FixedLayoutValidation = .onDemand,
        mediaOverlayValidation: MediaOverlayValidation = .onDemand,
        limits: ReadingLimits = .init()
    ) throws {
        try self.init(
            archive: Archive(data: data, accessMode: .read),
            packagePath: packagePath,
            mode: mode,
            linkValidation: linkValidation,
            fixedLayoutValidation: fixedLayoutValidation,
            mediaOverlayValidation: mediaOverlayValidation,
            limits: limits
        )
    }

    /// Scans local links in the selected package, including its navigation and guide.
    public func linkDiagnostics() -> [LinkDiagnostic] { access.withLock { _ in unlockedLinkDiagnostics() } }

    /// Checks the dimensions of local fixed-layout documents in the selected package.
    /// Package declarations are checked separately and reported in `diagnostics`.
    public func fixedLayoutDiagnostics() -> [Diagnostic] { access.withLock { _ in unlockedFixedLayoutDiagnostics() } }

    /// Reads the dimensions from the XHTML or SVG document for a pre-paginated spine item.
    /// Returns nil when the item uses reflowable layout.
    ///
    /// - Parameters:
    ///   - item: Spine item whose effective settings or dimensions are requested.
    public func fixedLayoutDimensions(for item: SpineItem) throws -> FixedLayoutDimensions? {
        try access.withLock { _ in try unlockedFixedLayoutDimensions(for: item) }
    }

    /// Reads the SMIL document associated with a content resource.
    /// When recovery is requested, valid segments from a partially invalid document remain available.
    ///
    /// - Parameters:
    ///   - resourceID: Manifest or resource ID used to find the target.
    ///   - mode: Reading or validation mode to apply to the operation.
    public func mediaOverlay(for resourceID: String, mode: ReadingMode = .strict) throws -> MediaOverlay? {
        try access.withLock { _ in
            guard let content = resourcesByID[resourceID] else { throw Failure.unknownResource(resourceID) }
            guard version == .epub3, let id = content.mediaOverlayID else { return nil }
            guard EPUBMediaOverlayPackage.isContentDocument(content.mediaType), case .archive = content.location,
                let resource = resourcesByID[id]
            else {
                throw Failure.invalidBook([Diagnostic(code: .invalidMediaOverlayAssociation, context: resourceID)])
            }
            var reader = mediaOverlayReader()
            let result = try reader.read(resource)
            if mode == .strict && !result.diagnostics.isEmpty { throw Failure.invalidBook(result.diagnostics) }
            return result.overlay
        }
    }

    /// Checks SMIL structure, resources, anchors and clip times. OPF issues are available in `diagnostics`.
    public func mediaOverlayDiagnostics() -> [Diagnostic] { access.withLock { _ in unlockedMediaOverlayDiagnostics() } }

    /// Resolves an internal note link from an XHTML resource. An unmarked EPUB 2 anchor is also supported.
    ///
    /// - Parameters:
    ///   - reference: Note reference to resolve.
    ///   - resourceID: Manifest or resource ID used to find the target.
    public func resolveNote(_ reference: RichText.Inline, from resourceID: String) throws -> ResolvedNote {
        try access.withLock { _ in
            guard reference.kind == .link, let href = reference.href else {
                throw NoteResolutionError.invalidReference(reference.href)
            }
            guard let resource = resourcesByID[resourceID] else { throw Failure.unknownResource(resourceID) }
            let path = try resourcePath(for: resource)
            let reader = EPUBNoteReader { path in
                guard self.protections[path] == nil else { throw Failure.encryptedResource(path) }
                return try self.archive.xml(path).root
            }
            return try reader.resolve(href, from: path)
        }
    }

    /// Looks up a standalone image in the local manifest using the document's XHTML base URL.
    /// External images remain available as references through `image.source`.
    ///
    /// - Parameters:
    ///   - image: Image element or image value to use.
    ///   - resourceID: Manifest or resource ID used to find the target.
    public func resource(for image: XHTMLDocument.Image, from resourceID: String) throws -> Resource? {
        try access.withLock { _ in
            guard let document = resourcesByID[resourceID] else { throw Failure.unknownResource(resourceID) }
            let path = try resourcePath(for: document)
            guard protections[path] == nil else { throw Failure.encryptedResource(path) }
            let root = try archive.xml(path).root
            let base =
                XHTMLTextMarkup.baseHref(in: root).map {
                    EPUBArchive.linkDestination($0, relativeTo: path, allowDirectory: true)
                }
                ?? .local(path: path, fragment: nil)
            guard !image.source.isEmpty, case let .local(basePath, _) = base,
                case let .local(imagePath, _) = EPUBArchive.linkDestination(image.source, relativeTo: basePath)
            else {
                return nil
            }
            return resources.first { $0.location == .archive(path: imagePath) }
        }
    }

    func writeResource(_ resource: Resource, to handle: FileHandle) throws {
        let path = try resourcePath(for: resource)
        if protections[path] != nil {
            try handle.write(contentsOf: resourceData(id: resource.id))
            return
        }
        try access.withLock { _ in
            try archive.stream(path) { try handle.write(contentsOf: $0) }
        }
    }

    /// Returns a local manifest resource, restoring supported obfuscated fonts on demand.
    ///
    /// - Parameters:
    ///   - id: Identifier used to address this item.
    public func resourceData(id: String) throws -> Data {
        try access.withLock { _ in
            guard let resource = resourcesByID[id] else { throw Failure.unknownResource(id) }
            let path = try resourcePath(for: resource)
            guard let protection = protections[path] else { return try archive.read(path) }
            guard case let .font(algorithm) = protection, EPUBFontObfuscation.supports(mediaType: resource.mediaType)
            else {
                throw Failure.encryptedResource(path)
            }
            guard EPUBFontObfuscation.isEnabled else { throw Failure.fontObfuscationUnavailable(path) }
            let stored = try archive.read(path)
            guard let font = algorithm.transform(stored, identifier: unlockedIdentifier),
                EPUBFontObfuscation.hasFontHeader(font)
            else {
                throw Failure.invalidObfuscatedFont(path)
            }
            return font
        }
    }

    /// Returns the fallback resources in order, after the given manifest item.
    ///
    /// - Parameters:
    ///   - resourceID: Manifest or resource ID used to find the target.
    public func fallbackChain(for resourceID: String) throws -> [Resource] {
        guard let resource = resourcesByID[resourceID] else { throw Failure.unknownResource(resourceID) }
        return try EPUBManifestFallback.chain(from: resource, byID: resourcesByID)
    }

    /// Reads the hierarchy of links using the reading mode selected when opening the EPUB.
    public func tableOfContents() throws -> [NavigationItem] {
        try tableOfContentsWithDiagnostics().items
    }

    /// Reads the hierarchy of links together with its source resource and any recovery diagnostics.
    /// In recovery mode, an EPUB 3 book can use the NCX declared by `spine@toc` when XHTML navigation is unusable.
    public func tableOfContentsWithDiagnostics() throws -> TableOfContents {
        try access.withLock { _ in
            let resourcesByLocation = Dictionary(uniqueKeysWithValues: resources.map { ($0.location, $0) })
            let primary = Result {
                guard let navigationDocument else { throw Failure.invalidNavigationDocument }
                let items = try navigationItems(
                    in: navigationDocument,
                    version: version,
                    resources: resourcesByLocation
                )
                return TableOfContents(items: items, source: navigationDocument, diagnostics: [])
            }
            if case let .success(contents) = primary, !contents.items.isEmpty { return contents }
            guard readingMode == .recovery, let legacyNavigationDocument,
                case let .archive(path) = legacyNavigationDocument.location,
                let items = try? navigationItems(
                    in: legacyNavigationDocument,
                    version: .epub2,
                    resources: resourcesByLocation
                )
            else { return try primary.get() }
            return TableOfContents(
                items: items,
                source: legacyNavigationDocument,
                diagnostics: [Diagnostic(code: .navigationFallbackToNCX, context: path)]
            )
        }
    }

    /// Reads static page labels in publication order from the EPUB navigation document.
    ///
    /// - Parameters:
    ///   - mode: Reading or validation mode to apply to the operation.
    public func pageList(mode: ReadingMode = .strict) throws -> PageList? {
        try access.withLock { _ in try unlockedPageList(mode: mode) }
    }

    public func pageListDiagnostics() throws -> [Diagnostic] {
        try access.withLock { _ in
            let (path, root) = try navigationRoot()
            return EPUBPageListMarkup.read(root, version: version, path: path).diagnostics
        }
    }

    /// - Parameters:
    ///   - mode: Reading or validation mode to apply to the operation.
    public func landmarks(mode: ReadingMode = .strict) throws -> Landmarks? {
        try access.withLock { _ in
            let result = try unlockedLandmarks()
            if mode == .strict && !result.issues.isEmpty { throw Failure.invalidBook(result.issues) }
            return result.landmarks
        }
    }

    public func landmarkDiagnostics() throws -> [Diagnostic] {
        try access.withLock { _ in try unlockedLandmarks().issues }
    }

    /// Updates the first Dublin Core title. EPUB 3 also updates its package modification time.
    ///
    /// - Parameters:
    ///   - title: Title of the publication or content item.
    ///   - modifiedAt: Modification timestamp to record in the EPUB package.
    public mutating func replaceTitle(with title: String, modifiedAt: Date = .now) throws {
        if !isKnownUniquelyReferenced(&storage) {
            storage = try access.withLock { _ in try Storage(copying: storage) }
        }
        try access.withLock { _ in
            guard !archive.contains(EPUBArchive.Path.signatures) else { throw Failure.signedPublication }
            guard title.contains(where: { !$0.isWhitespace }),
                let titleElement = dublinCore?.first(.title, in: Self.dc)
            else {
                throw Failure.invalidReplacementTitle
            }
            switch version {
            case .epub2:
                guard titleElement.replaceText(with: title) else { throw Failure.invalidReplacementTitle }
            case .epub3:
                guard let metadataElement, let modified = Self.modifiedElement(in: metadataElement),
                    modified.elements.isEmpty, modifiedAt.timeIntervalSinceReferenceDate.isFinite,
                    titleElement.replaceText(with: title)
                else { throw Failure.invalidReplacementTitle }
                _ = modified.replaceText(with: modifiedAt.formatted(.iso8601))
            }
            storage.edited = true
        }
    }

    /// Queries the native OPF package.
    public func evaluateXPath(
        _ query: borrowing PublicationXPath, variables: PublicationXPath.Variables = [:]
    ) throws -> PublicationXPath.Result {
        try access.withLock { _ in try storage.package.evaluateXPath(query, variables: variables) }
    }

    // MARK: - Internal operations

    init(
        archive: Archive,
        packagePath: String?,
        mode: ReadingMode,
        linkValidation: LinkValidation = .onDemand,
        fixedLayoutValidation: FixedLayoutValidation = .onDemand,
        mediaOverlayValidation: MediaOverlayValidation = .onDemand,
        limits: ReadingLimits = .init()
    ) throws {
        let source = try EPUBArchive(archive, limits: limits)
        guard try source.read(EPUBArchive.Path.mimetype) == EPUBArchive.mimetype else { throw Failure.invalidMimetype }
        let container = try source.xml(EPUBArchive.Path.container).root
        guard container.matches("container", in: Self.ocf),
            let rootfiles = container.first("rootfiles", in: Self.ocf)
        else { throw Failure.invalidContainer }
        let paths = rootfiles.all("rootfile", in: Self.ocf).compactMap { rootfile -> String? in
            guard rootfile.attributes[.mediaType] == MediaType.opf else { return nil }
            return rootfile.attributes[.fullPath]
        }
        guard let selectedPath = packagePath ?? paths.first else { throw Failure.invalidContainer }
        guard paths.contains(selectedPath) else { throw Failure.packageNotInContainer(selectedPath) }

        let package = try source.xml(selectedPath)
        guard package.root.matches("package", in: Self.opf) else { throw Failure.invalidPackage(selectedPath) }
        let declaredVersion = package.root.attributes[.version]
        guard let version = declaredVersion.flatMap(Version.init(rawValue:)) else {
            throw Failure.unsupportedVersion(declaredVersion)
        }

        let manifest = EPUBPackageReader.readManifest(from: package.root, path: selectedPath, archive: source)
        var diagnostics = manifest.diagnostics
        diagnostics += EPUBManifestFallback.diagnostics(
            version: version,
            resources: manifest.ordered,
            byID: manifest.byID
        )
        let (packageCollections, collectionIssues) = EPUBPackageCollectionMarkup.read(package.root, version: version)
        diagnostics += collectionIssues
        let spine = package.root.first("spine", in: Self.opf)
        let renditionMarkup =
            version == .epub3 ? EPUBRenditionMarkup(prefixAttribute: package.root.attributes[.prefix]) : nil
        let rendition =
            renditionMarkup?.readMetadata(
                package.root.first("metadata", in: Self.opf)?.all(.meta, in: Self.opf) ?? [],
                diagnostics: &diagnostics
            ) ?? Rendition()
        let direction = renditionMarkup?.readDirection(
            spine?.attributes[.pageProgressionDirection],
            diagnostics: &diagnostics
        )
        let readingOrder = EPUBPackageReader.readSpine(
            from: spine,
            resources: manifest.byID,
            renditionMarkup: renditionMarkup,
            diagnostics: &diagnostics
        )
        let navigation = EPUBPackageReader.readNavigationDocument(
            version: version,
            spine: spine,
            resources: manifest.ordered,
            byID: manifest.byID,
            diagnostics: &diagnostics
        )
        diagnostics += Self.metadataDiagnostics(for: package.root, version: version)
        let overlayMetadata =
            version == .epub3
            ? EPUBMediaOverlayPackage.read(
                elements: package.root.first("metadata", in: Self.opf)?.all(.meta, in: Self.opf) ?? [],
                prefixAttribute: package.root.attributes[.prefix],
                resources: manifest.ordered,
                byID: manifest.byID,
                diagnostics: &diagnostics
            ) : MediaOverlayMetadata()
        if mode == .strict && !diagnostics.isEmpty { throw Failure.invalidBook(diagnostics) }

        self.storage = Storage(archive: source, package: package)
        self.version = version
        self.packagePath = selectedPath
        self.packagePaths = paths
        self.resources = manifest.ordered
        self.resourcesByID = manifest.byID
        self.readingOrder = readingOrder
        self.rendition = rendition
        self.pageProgressionDirection = direction
        self.mediaOverlayMetadata = overlayMetadata
        self.navigationDocument = navigation
        self.legacyNavigationDocument =
            version == .epub3 ? EPUBPackageReader.ncxResource(in: spine, byID: manifest.byID) : nil
        self.diagnostics = diagnostics
        self.packageCollections = packageCollections
        self.readingMode = mode
        self.protections = try Self.readProtections(in: source)
        if fixedLayoutValidation == .onOpen {
            let issues = fixedLayoutDiagnostics()
            if mode == .strict && !issues.isEmpty { throw Failure.invalidBook(issues) }
        }
        if mediaOverlayValidation == .onOpen {
            let issues = mediaOverlayDiagnostics()
            if mode == .strict && !issues.isEmpty { throw Failure.invalidBook(issues) }
        }
        if linkValidation == .onOpen {
            if mode == .strict {
                try validatePageList(checkAnchors: false)
                try validateLandmarks(checkAnchors: false)
            }
            let issues = linkDiagnostics()
            if mode == .strict && !issues.isEmpty { throw Failure.invalidLinks(issues) }
        }
    }

    func validatePackageCollectionLinks() throws {
        let hrefs = EPUBPackageCollectionMarkup.hrefs(in: packageCollections)
        guard !hrefs.isEmpty else { return }
        try access.withLock { _ in
            var validator = EPUBLinkValidator(
                archive: archive,
                resources: resources,
                protectedPaths: Set(protections.keys)
            )
            let issues = validator.validateNavigationLinks(hrefs, from: packagePath, relativeTo: packagePath)
            guard issues.isEmpty else { throw Failure.invalidLinks(issues) }
        }
    }

    func validateLandmarks(checkAnchors: Bool) throws {
        try access.withLock { _ in try unlockedValidateLandmarks(checkAnchors: checkAnchors) }
    }

    func validatePageList(checkAnchors: Bool) throws {
        try access.withLock { _ in try unlockedValidatePageList(checkAnchors: checkAnchors) }
    }

    func writeArchive(to output: Archive, compression: PublicationCompression) throws {
        try access.withLock { _ in
            guard diagnostics.isEmpty else { throw Failure.invalidBook(diagnostics) }
            let layoutIssues = unlockedFixedLayoutDiagnostics()
            guard layoutIssues.isEmpty else { throw Failure.invalidBook(layoutIssues) }
            let overlayIssues = unlockedMediaOverlayDiagnostics()
            guard overlayIssues.isEmpty else { throw Failure.invalidBook(overlayIssues) }
            try unlockedValidatePageList(checkAnchors: false)
            try unlockedValidateLandmarks(checkAnchors: false)
            let issues = unlockedLinkDiagnostics()
            guard issues.isEmpty else { throw Failure.invalidLinks(issues) }
            let encrypted = Set(protections.compactMap { path, protection in protection == .external ? path : nil })
            try archive.copy(
                to: output,
                replacing: storage.edited ? [packagePath: storage.package.serialized()] : [:],
                storing: encrypted,
                compression: compression == .stored ? .none : .deflate
            )
        }
    }

    /// Applies a batch of edits to the selected package and returns a new validated EPUB.
    ///
    /// - Parameters:
    ///   - modifiedAt: Modification timestamp to record in the EPUB package.
    ///   - changes: Closure that updates the selected value.
    public func edit(modifiedAt: Date = .now, _ changes: (Editor) throws -> Void) throws -> EPUB {
        let editor = try access.withLock { _ in
            guard !archive.contains(EPUBArchive.Path.signatures) else { throw Failure.signedPublication }
            return try Editor(
                pathLayout: pathLayout,
                version: version,
                packagePath: packagePath,
                package: storage.package.cloned(),
                archivePaths: Array(archive.filePaths),
                navigationPath: navigationDocument.map(resourcePath(for:)),
                protectedPaths: Set(protections.keys),
                sharedPaths: sharedResourcePaths()
            )
        }
        try changes(editor)
        let output = try Archive(accessMode: .create)
        try access.withLock { _ in
            let patch = try editor.patch(modifiedAt: modifiedAt, archive: archive)
            let encrypted = Set(protections.compactMap { path, protection in protection == .external ? path : nil })
            try archive.copy(to: output, replacing: patch.replacements, removing: patch.removed, storing: encrypted)
        }
        var result = try EPUB(
            archive: output,
            packagePath: packagePath,
            mode: .strict,
            linkValidation: .onOpen,
            fixedLayoutValidation: .onOpen,
            mediaOverlayValidation: .onOpen
        )
        guard try !result.tableOfContents().isEmpty else { throw Failure.invalidNavigationDocument }
        try result.validatePackageCollectionLinks()
        result.pathLayout = pathLayout
        result.automaticStyleIDs = automaticStyleIDs
        return result
    }

    private func sharedResourcePaths() throws -> Set<String> {
        var paths: Set<String> = []
        for path in packagePaths where path != packagePath {
            let root = try archive.xml(path).root
            for item in root.first("manifest", in: Self.opf)?.all("item", in: Self.opf) ?? [] {
                if let href = item.attributes[.href],
                    case let .archive(file) = EPUBPackageReader.location(of: href, relativeTo: path)
                {
                    paths.insert(file)
                }
            }
        }
        return paths
    }

    // MARK: - Private state

    private var storage: Storage
    private var access: AdaptiveLock<Void> { storage.access }
    private var archive: EPUBArchive { storage.archive }
    private let readingMode: ReadingMode
    package let resourcesByID: [String: Resource]
    private let protections: [String: ResourceProtection]

    // The lock protects the XML, caches, and ZIP handle. Detached storage still shares the ZIP handle and its lock.
    private final class Storage: @unchecked Sendable {
        let access: AdaptiveLock<Void>
        let archive: EPUBArchive
        let package: PublicationXML
        var edited = false
        var cachedLinkDiagnostics: [LinkDiagnostic]?
        var cachedFixedLayoutDiagnostics: [Diagnostic]?
        var cachedMediaOverlayDiagnostics: [Diagnostic]?
        var cachedNavigationRoots: [String: PublicationXML.Element] = [:]

        init(archive: EPUBArchive, package: consuming PublicationXML) {
            self.access = AdaptiveLock(())
            self.archive = archive
            self.package = package
        }

        init(copying source: Storage) throws {
            access = source.access
            archive = source.archive
            package = try source.package.cloned()
            edited = source.edited
            cachedLinkDiagnostics = source.cachedLinkDiagnostics
            cachedFixedLayoutDiagnostics = source.cachedFixedLayoutDiagnostics
            cachedMediaOverlayDiagnostics = source.cachedMediaOverlayDiagnostics
            cachedNavigationRoots = source.cachedNavigationRoots
        }
    }

    private static let ocf = XMLNamespace.ocf
    private static let opf = XMLNamespace.opf
    private static let dc = XMLNamespace.dublinCore

    private static let xmlEncryption = XMLNamespace.encryption

    private enum ResourceProtection: Equatable, Sendable {
        case font(EPUBFontObfuscation)
        case external
    }
}

// MARK: - Private implementation

extension EPUB {
    private var metadataElement: PublicationXML.Element? { storage.package.root.first("metadata", in: Self.opf) }
    private var dublinCore: PublicationXML.Element? { Self.dublinCoreContainer(in: metadataElement, version: version) }

    private var unlockedPackageMetadata: PackageMetadata {
        PackageMetadata(
            prefixes: storage.package.root.attributes[.prefix],
            attributes: metadataElement?.attributes ?? [:],
            entries: metadataElement?.elements.map(EPUBMetadataMarkup.snapshot) ?? []
        )
    }

    private var unlockedAuthors: [String] {
        EPUBMetadataMarkup.contributors(in: metadataElement).filter {
            ($0.kind == .creator && $0.roles.isEmpty) || $0.roles.contains { $0.code == Contributor.Role.author.code }
        }.map(\.name)
    }

    private var unlockedIdentifier: String? {
        guard let id = storage.package.root.attributes[.uniqueIdentifier] else { return nil }
        return dublinCore?.all("identifier", in: Self.dc).first { $0.attributes[.id] == id }?.text
    }

    private var unlockedGuide: [GuideReference] {
        let references = storage.package.root.first("guide", in: Self.opf)?.all("reference", in: Self.opf) ?? []
        return references.compactMap { reference in
            guard let type = reference.attributes[.type], let href = reference.attributes[.href] else { return nil }
            return GuideReference(type: type, title: reference.attributes[.title], href: href)
        }
    }

    private func unlockedLinkDiagnostics() -> [LinkDiagnostic] {
        if let issues = storage.cachedLinkDiagnostics { return issues }
        var validator = EPUBLinkValidator(archive: archive, resources: resources, protectedPaths: Set(protections.keys))
        let issues = validator.validate(
            guide: unlockedGuide,
            collectionHrefs: EPUBPackageCollectionMarkup.hrefs(in: packageCollections),
            packagePath: packagePath
        )
        storage.cachedLinkDiagnostics = issues
        return issues
    }

    private func unlockedFixedLayoutDiagnostics() -> [Diagnostic] {
        if let issues = storage.cachedFixedLayoutDiagnostics { return issues }
        let issues = readingOrder.flatMap { item -> [Diagnostic] in
            do {
                _ = try unlockedFixedLayoutDimensions(for: item)
                return []
            } catch Failure.encryptedResource {
                return []
            } catch let Failure.invalidBook(diagnostics) {
                return diagnostics
            } catch {
                return [Diagnostic(code: .invalidFixedLayoutResource, context: item.resourceID)]
            }
        }
        storage.cachedFixedLayoutDiagnostics = issues
        return issues
    }

    private func unlockedFixedLayoutDimensions(for item: SpineItem) throws -> FixedLayoutDimensions? {
        guard effectiveRendition(for: item).layout == .prePaginated else { return nil }
        let resource = try fixedLayoutResource(startingAt: item.resourceID)
        let path = try resourcePath(for: resource)
        if protections[path] != nil { throw Failure.encryptedResource(path) }
        let root = try archive.xml(path).root
        do {
            return try EPUBFixedLayoutMarkup.read(root, mediaType: resource.mediaType)
        } catch EPUBFixedLayoutMarkup.Problem.missingDimensions {
            throw Failure.invalidBook([Diagnostic(code: .missingFixedLayoutDimensions, context: resource.id)])
        } catch EPUBFixedLayoutMarkup.Problem.invalidDimensions {
            throw Failure.invalidBook([Diagnostic(code: .invalidFixedLayoutDimensions, context: resource.id)])
        }
    }

    private func fixedLayoutResource(startingAt id: String) throws -> Resource {
        var currentID: String? = id
        var visited: Set<String> = []
        while let candidate = currentID, visited.insert(candidate).inserted, let resource = resourcesByID[candidate] {
            if resource.mediaType == MediaType.xhtml || resource.mediaType == MediaType.svg {
                return resource
            }
            currentID = resource.fallbackID
        }
        throw Failure.invalidBook([Diagnostic(code: .invalidFixedLayoutResource, context: id)])
    }

    private func unlockedMediaOverlayDiagnostics() -> [Diagnostic] {
        if let issues = storage.cachedMediaOverlayDiagnostics { return issues }
        guard version == .epub3 else { return [] }
        let overlays = resources.filter { $0.mediaType == MediaType.smil }
        guard !overlays.isEmpty else { return [] }
        var reader = mediaOverlayReader()
        let issues = overlays.flatMap { overlay -> [Diagnostic] in
            do {
                return try reader.read(overlay).diagnostics
            } catch Failure.encryptedResource {
                return []
            } catch {
                return [Diagnostic(code: .invalidMediaOverlayDocument, context: overlay.href)]
            }
        }
        storage.cachedMediaOverlayDiagnostics = issues
        return issues
    }

    private func mediaOverlayReader() -> EPUBMediaOverlayReader {
        EPUBMediaOverlayReader(archive: archive, resources: resources, protectedPaths: Set(protections.keys))
    }

    private func unlockedPageList(mode: ReadingMode) throws -> PageList? {
        let (path, root) = try navigationRoot()
        let result = EPUBPageListMarkup.read(root, version: version, path: path)
        if mode == .strict && !result.diagnostics.isEmpty { throw Failure.invalidBook(result.diagnostics) }
        return result.list
    }

    private func unlockedValidateLandmarks(checkAnchors: Bool) throws {
        let result = try unlockedLandmarks()
        guard result.issues.isEmpty else { throw Failure.invalidBook(result.issues) }
        if checkAnchors, let path = result.path, let base = result.base, !result.hrefs.isEmpty {
            var validator = EPUBLinkValidator(
                archive: archive,
                resources: resources,
                protectedPaths: Set(protections.keys)
            )
            let issues = validator.validateNavigationLinks(result.hrefs, from: path, relativeTo: base)
            guard issues.isEmpty else { throw Failure.invalidLinks(issues) }
        }
    }

    private func unlockedLandmarks() throws -> (
        landmarks: Landmarks?, issues: [Diagnostic], path: String?, base: String?, hrefs: [String]
    ) {
        guard version == .epub3, let navigationDocument, case let .archive(path) = navigationDocument.location,
            protections[path] == nil
        else { return (nil, [], nil, nil, []) }
        let (_, root) = try navigationRoot()
        let (landmarks, structureIssues) = EPUBLandmarkMarkup.read(root, path: path)
        guard let landmarks else { return (nil, structureIssues, path, nil, []) }
        let base =
            XHTMLTextMarkup.baseHref(in: root).map {
                EPUBArchive.linkDestination($0, relativeTo: path, allowDirectory: true)
            } ?? .local(path: path, fragment: nil)
        let relativeTo: String?
        if case let .local(file, _) = base { relativeTo = file } else { relativeTo = nil }
        let permitted = spinePaths(contentOnly: true)
        struct Target: Hashable {
            let file: String
            let fragment: [UInt8]
            let role: Landmark.Role
        }
        var seen: Set<Target> = []
        var hrefs: [String] = []
        var issues = structureIssues
        func check(_ entries: [Landmark]) {
            for entry in entries {
                if let href = entry.href {
                    if let relativeTo,
                        case let .local(file, fragment) = EPUBArchive.linkDestination(href, relativeTo: relativeTo),
                        permitted.contains(file)
                    {
                        var duplicate = false
                        for role in entry.roles {
                            if !seen.insert(Target(file: file, fragment: Array((fragment ?? "").utf8), role: role))
                                .inserted
                            {
                                duplicate = true
                            }
                        }
                        if duplicate {
                            issues.append(.init(code: .invalidLandmark, context: "\(path): duplicate \(href)"))
                        }
                        hrefs.append(href)
                    } else {
                        issues.append(.init(code: .invalidLandmark, context: "\(path): \(href)"))
                    }
                }
                check(entry.children)
            }
        }
        check(landmarks.entries)
        return (landmarks, issues, path, relativeTo, hrefs)
    }

    private func spinePaths(contentOnly: Bool) -> Set<String> {
        var paths: Set<String> = []
        var visited: Set<String> = []
        for entry in readingOrder {
            var nextID: String? = entry.resourceID
            while let id = nextID, visited.insert(id).inserted, let resource = resourcesByID[id] {
                if case let .archive(file) = resource.location,
                    !contentOnly || EPUBMediaOverlayPackage.isContentDocument(resource.mediaType)
                {
                    paths.insert(file)
                }
                nextID = resource.fallbackID
            }
        }
        return paths
    }

    private func navigationItems(
        in resource: Resource,
        version: Version,
        resources: [Resource.Location: Resource]
    ) throws -> [NavigationItem] {
        let (path, root) = try navigationRoot(for: resource)
        let base: EPUBArchive.LinkDestination =
            if version == .epub3, let href = XHTMLTextMarkup.baseHref(in: root) {
                EPUBArchive.linkDestination(href, relativeTo: path, allowDirectory: true)
            } else {
                .local(path: path, fragment: nil)
            }
        return try EPUBNavigationReader.tableOfContents(in: root, version: version) { href in
            guard case let .local(basePath, _) = base,
                case let .local(path, fragment) = EPUBArchive.linkDestination(href, relativeTo: basePath)
            else { return nil }
            return NavigationTarget(path: path, resource: resources[.archive(path: path)], fragment: fragment)
        }
    }

    private func navigationRoot(for resource: Resource? = nil) throws -> (String, PublicationXML.Element) {
        guard let resource = resource ?? navigationDocument else { throw Failure.invalidNavigationDocument }
        let path = try resourcePath(for: resource)
        guard protections[path] == nil else { throw Failure.encryptedResource(path) }
        if let root = storage.cachedNavigationRoots[path] { return (path, root) }
        let root = try archive.xml(path).root
        storage.cachedNavigationRoots[path] = root
        return (path, root)
    }

    private func unlockedValidatePageList(checkAnchors: Bool) throws {
        guard let navigationDocument, case let .archive(path) = navigationDocument.location,
            protections[path] == nil, let pages = try unlockedPageList(mode: .strict)?.pages
        else { return }
        let (_, root) = try navigationRoot()
        let base: EPUBArchive.LinkDestination =
            if version == .epub3, let href = XHTMLTextMarkup.baseHref(in: root) {
                EPUBArchive.linkDestination(href, relativeTo: path, allowDirectory: true)
            } else {
                .local(path: path, fragment: nil)
            }
        var permitted: Set<String> = []
        if version == .epub3 {
            permitted = spinePaths(contentOnly: false)
        } else {
            for resource in resources
            where [MediaType.xhtml, MediaType.dtbook, MediaType.legacyOEB].contains(resource.mediaType) {
                if case let .archive(file) = resource.location { permitted.insert(file) }
            }
        }
        let diagnostics = pages.compactMap { page -> Diagnostic? in
            if case let .local(relativeTo, _) = base,
                case let .local(file, fragment) = EPUBArchive.linkDestination(page.href, relativeTo: relativeTo),
                permitted.contains(file), version == .epub3 || fragment?.isEmpty == false
            {
                return nil
            }
            return Diagnostic(code: .invalidPageReference, context: "\(path): \(page.href)")
        }
        guard diagnostics.isEmpty else { throw Failure.invalidBook(diagnostics) }
        if checkAnchors, case let .local(relativeTo, _) = base {
            var validator = EPUBLinkValidator(
                archive: archive,
                resources: resources,
                protectedPaths: Set(protections.keys)
            )
            let issues = validator.validateNavigationLinks(pages.map(\.href), from: path, relativeTo: relativeTo)
            if !issues.isEmpty { throw Failure.invalidLinks(issues) }
        }
    }

    private func resourcePath(for resource: Resource) throws -> String {
        switch resource.location {
        case let .archive(path):
            return path
        case let .remote(href):
            throw Failure.remoteResource(href)
        }
    }

    private static func metadataDiagnostics(for package: PublicationXML.Element, version: Version) -> [Diagnostic] {
        guard let metadata = package.first("metadata", in: opf),
            let dublinCore = dublinCoreContainer(in: metadata, version: version)
        else {
            return [Diagnostic(code: .missingMetadata, context: "metadata")]
        }
        let id = package.attributes[.uniqueIdentifier]
        var missing: [String] = []
        if dublinCore.first(.title, in: dc) == nil { missing.append("dc:title") }
        if dublinCore.first("language", in: dc) == nil { missing.append("dc:language") }
        if id == nil || !dublinCore.all("identifier", in: dc).contains(where: { $0.attributes[.id] == id }) {
            missing.append("unique-identifier")
        }
        if version == .epub3 && modifiedElement(in: metadata) == nil {
            missing.append(EPUBMetadataMarkup.modifiedProperty)
        }
        return missing.map { Diagnostic(code: .missingMetadata, context: $0) }
    }

    private static func dublinCoreContainer(
        in metadata: PublicationXML.Element?,
        version: Version
    ) -> PublicationXML.Element? {
        if version == .epub2, let legacy = metadata?.first("dc-metadata", in: opf) { return legacy }
        return metadata
    }

    private static func modifiedElement(in metadata: PublicationXML.Element) -> PublicationXML.Element? {
        let elements = metadata.all(.meta, in: opf).filter {
            $0.attributes[.property] == EPUBMetadataMarkup.modifiedProperty && $0.attributes[.refines] == nil
        }
        return elements.count == 1 ? elements.first : nil
    }

    private static func readProtections(in archive: EPUBArchive) throws -> [String: ResourceProtection] {
        let path = EPUBArchive.Path.encryption
        guard archive.contains(path) else { return [:] }
        let root = try archive.xml(path).root
        var protections: [String: ResourceProtection] = [:]
        for entry in root.all("EncryptedData", in: xmlEncryption) {
            guard
                let cipher = entry.first("CipherData", in: xmlEncryption)?.first("CipherReference", in: xmlEncryption),
                let uri = cipher.attributes["URI"],
                case let .archive(path) = EPUBPackageReader.location(of: uri, relativeTo: "")
            else { continue }
            let method = entry.first("EncryptionMethod", in: xmlEncryption)?.attributes["Algorithm"]
            let algorithm = method.flatMap(EPUBFontObfuscation.init(rawValue:))
            let protection: ResourceProtection = algorithm.map { .font($0) } ?? .external
            if let existing = protections[path], existing != protection {
                protections[path] = .external
            } else {
                protections[path] = protection
            }
        }
        return protections
    }
}

extension EPUB {
    /// CFI steps count element siblings, including non-linear itemrefs.
    package func cfiSpinePaths() -> [String: String] {
        access.withLock { _ in
            let children = storage.package.root.elements
            guard let index = children.firstIndex(where: { $0.localName == "spine" }) else { return [:] }
            var paths: [String: String] = [:]
            for (position, item) in children[index].elements.enumerated() where item.localName == "itemref" {
                if let id = item.attributes["idref"], paths[id] == nil {
                    paths[id] = "/\(2 * (index + 1))/\(2 * (position + 1))!"
                }
            }
            return paths
        }
    }
}
