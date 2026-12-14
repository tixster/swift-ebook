public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
    internal import Foundation
#else
    public import Foundation
#endif

extension EPUB {
    /// Local XHTML reading-order entries, including a cover page when it is in the spine.
    public var xhtmlReadingOrder: [SpineItem] {
        let ids = Set(
            resources.filter { resource in
                guard resource.mediaType == MediaType.xhtml, resource.id != navigationDocument?.id,
                    case .archive = resource.location
                else { return false }
                return true
            }.map(\.id)
        )
        return readingOrder.filter { ids.contains($0.resourceID) }
    }

    public final class Editor {
        /// Errors the operation can report.
        public enum Failure: Error, Equatable {
            /// A required element is absent.
            case missingElement(String)
            /// The index is out of range for the metadata entries.
            case invalidMetadataIndex(Int)
            /// The index is out of range for the spine.
            case invalidSpineIndex(Int)
            /// The identifier does not match a spine item.
            case unknownSpineItem(String)
            /// The content document is missing or is not editable as XHTML.
            case unknownContentDocument(String)
            /// The resource is protected and cannot be modified by the editor.
            case protectedResource(String)
            /// Other references prevent the resource from being removed.
            case sharedResource(String)
            /// Changing the identifier would affect resource decryption or font deobfuscation.
            case identifierUsedForEncryption
        }

        private typealias Element = PublicationXML.Element
        private static let opf = XMLNamespace.opf
        private static let dc = XMLNamespace.dublinCore

        public let version: Version
        public let packagePath: String
        private let package: PublicationXML
        private let navigationPath: String?
        private let archivePaths: [String]
        private let protectedPaths: Set<String>
        private let sharedPaths: Set<String>
        private let pathLayout: PathLayout
        private var originalIdentifier: String?
        private var replacements: [String: Data] = [:]
        private var removed: Set<String> = []
        private var newPaths: Set<String> = []
        private var navigationEdits: [EPUBNavigationEditor.Change] = []

        init(
            pathLayout: PathLayout,
            version: Version,
            packagePath: String,
            package: consuming PublicationXML,
            archivePaths: [String],
            navigationPath: String?,
            protectedPaths: Set<String>,
            sharedPaths: Set<String>
        ) throws {
            self.pathLayout = pathLayout
            self.version = version
            self.packagePath = packagePath
            self.archivePaths = archivePaths
            self.package = package
            self.navigationPath = navigationPath
            self.protectedPaths = protectedPaths
            self.sharedPaths = sharedPaths
            self.originalIdentifier = Self.identifier(in: self.package.root, container: dublinCore)
        }

        /// Ordered metadata entries. EPUB 2 wrapper elements are presented as their contained entries.
        public var metadataEntries: [MetadataEntry] {
            metadataLocations.map { EPUBMetadataMarkup.snapshot($0.entry) }
        }

        public var xhtmlReadingOrderIDs: [String] {
            spineItems.compactMap { item in
                guard let id = item.attributes[.idRef], xhtmlManifestItem(id) != nil else { return nil }
                return id
            }
        }

        /// - Parameters:
        ///   - entry: Metadata entry to insert or use as a replacement.
        @discardableResult
        public func addMetadata(_ entry: MetadataEntry) throws -> Self {
            let parent = try metadataParent(for: entry)
            try parent.insertChild(Self.metadataElement(entry))
            return self
        }

        /// Replaces the entry at the current index in `metadataEntries`.
        ///
        /// - Parameters:
        ///   - index: Zero-based position in the relevant ordered collection.
        ///   - entry: Metadata entry to insert or use as a replacement.
        @discardableResult
        public func replaceMetadata(at index: Int, with entry: MetadataEntry) throws -> Self {
            let (parent, original) = try metadataLocation(at: index)
            let replacement = try Self.metadataElement(entry)
            let destination = try metadataParent(for: entry)
            if destination == parent {
                try parent.replaceChild(original, with: replacement)
            } else {
                try parent.removeChild(original)
                try destination.insertChild(replacement)
            }
            return self
        }

        /// - Parameters:
        ///   - index: Zero-based position in the relevant ordered collection.
        ///   - change: Closure that edits the selected metadata entry.
        @discardableResult
        public func editMetadata(
            at index: Int,
            _ change: (MetadataEntry) throws -> MetadataEntry
        ) throws -> Self {
            let (_, element) = try metadataLocation(at: index)
            let original = EPUBMetadataMarkup.snapshot(element)
            let updated = try change(original)
            if original != updated { try replaceMetadata(at: index, with: updated) }
            return self
        }

        /// - Parameters:
        ///   - index: Zero-based position in the relevant ordered collection.
        @discardableResult
        public func removeMetadata(at index: Int) throws -> Self {
            let (parent, entry) = try metadataLocation(at: index)
            try parent.removeChild(entry)
            return self
        }

        /// Updates the primary title and retains its attributes and refinements.
        ///
        /// - Parameters:
        ///   - title: Title of the publication or content item.
        @discardableResult
        public func setTitle(_ title: String) throws -> Self {
            try setPrimaryValue(.title, to: title)
        }

        /// - Parameters:
        ///   - language: Language tag for the publication or content.
        @discardableResult
        public func setLanguage(_ language: LanguageTag) throws -> Self {
            try setLanguage(language.rawValue)
        }

        /// - Parameters:
        ///   - identifier: Publication identifier to store in the package or document metadata.
        @discardableResult
        public func setIdentifier(_ identifier: PublicationIdentifier) throws -> Self {
            try setIdentifier(identifier.rawValue)
        }

        /// - Parameters:
        ///   - language: Language tag for the publication or content.
        @discardableResult
        public func setLanguage(_ language: String) throws -> Self {
            try setPrimaryValue(.language, to: language)
        }

        /// Updates the identifier referenced by the OPF's unique-identifier attribute.
        ///
        /// - Parameters:
        ///   - identifier: Publication identifier to store in the package or document metadata.
        @discardableResult
        public func setIdentifier(_ identifier: String) throws -> Self {
            try Self.requireValue(identifier, field: "identifier")
            guard let id = package.root.attributes[.uniqueIdentifier], let dublinCore else {
                throw Failure.missingElement("unique-identifier")
            }
            if let element = dublinCore.all("identifier", in: Self.dc).first(where: { $0.attributes[.id] == id }) {
                guard element.replaceText(with: identifier) else { throw CreationError.invalidMetadata("identifier") }
            } else {
                try addMetadata(.dublinCore(.identifier, identifier, attributes: [MarkupAttribute.id.rawValue: id]))
            }
            return self
        }

        /// - Parameters:
        ///   - prefixes: Vocabulary prefixes and their namespace URIs.
        @discardableResult
        public func setMetadataPrefixes(_ prefixes: String?) throws -> Self {
            guard version == .epub3 || prefixes == nil else { throw CreationError.invalidMetadata("prefix") }
            try package.root.setAttribute("prefix", to: prefixes)
            return self
        }

        /// Inserts an authored XHTML content document. The optional index is among local XHTML spine entries.
        ///
        /// - Parameters:
        ///   - content: Content to store, in document order when supplied as an array.
        ///   - index: Zero-based position in the relevant ordered collection.
        ///   - stylesheets: Stylesheets to attach or link to the generated content.
        @discardableResult
        public func insertContentDocument(
            _ content: XHTMLContentDocument,
            at index: Int? = nil,
            stylesheets: [String] = []
        ) throws -> Self {
            try insertXHTML(
                id: content.id,
                navigationLabel: content.navigationLabel,
                document: authoredXHTML(for: content, stylesheets: stylesheets),
                isLinear: content.isLinear,
                at: index
            )
        }

        /// Inserts a complete XHTML document alongside the selected OPF.
        ///
        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - navigationLabel: Table of contents label. The document title is used when omitted.
        ///   - document: XHTML document to add, insert, or use as a replacement.
        ///   - isLinear: Whether the document belongs to the main reading order.
        ///   - index: Zero-based position in the relevant ordered collection.
        @discardableResult
        public func insertXHTML(
            id: String? = nil,
            navigationLabel: String? = nil,
            document: XHTMLDocument,
            isLinear: Bool = true,
            at index: Int? = nil
        ) throws -> Self {
            try insertXHTML(
                id: id,
                navigationLabel: navigationLabel,
                document: document,
                isLinear: isLinear,
                at: index,
                generatedPath: nil
            )
        }

        @discardableResult
        private func insertXHTML(
            id: String?,
            navigationLabel: String?,
            document: XHTMLDocument,
            isLinear: Bool = true,
            at index: Int? = nil,
            generatedPath: String?
        ) throws -> Self {
            let documents = xhtmlReadingOrderIDs
            let index = index ?? documents.count
            guard (0...documents.count).contains(index) else { throw Failure.invalidSpineIndex(index) }
            let registry = chapterRegistry()
            let id = id ?? registry.nextChapterID(path: registry.defaultEPUBPath)
            let navigationLabel = navigationLabel ?? document.chapterTitle(number: index + 1)
            guard PublicationXML.isNCName(id) else { throw CreationError.invalidIdentifier(id) }
            if package.root.path(to: { $0.matchesID(id) }) != nil { throw CreationError.duplicateIdentifier(id) }
            try Self.requireValue(navigationLabel, field: "navigation label")
            let relative = try generatedPath ?? registry.epubPath(id: id, title: navigationLabel) { document.data }
            let href = EPUBArchive.href(for: relative)
            guard let path = EPUBArchive.resolve(href, relativeTo: packagePath),
                EPUBPackageWriter.isResourcePath(path)
            else {
                throw CreationError.invalidPath(href)
            }
            guard let manifest, let spine else { throw Failure.missingElement("manifest or spine") }
            guard !manifest.all("item", in: Self.opf).contains(where: { location(of: $0) == path }) else {
                throw CreationError.duplicatePath(path)
            }
            let nextID = documents.indices.contains(index) ? documents[index] : nil
            let before = nextID.flatMap { id in spineItems.first { $0.attributes[.idRef] == id } }
            let nextPath = nextID.flatMap(xhtmlManifestItem).flatMap(location)
            let item = try Self.element(
                "item",
                attributes: [
                    MarkupAttribute.id.rawValue: id, MarkupAttribute.href.rawValue: href, "media-type": MediaType.xhtml,
                ]
            )
            let itemref = try Self.element(
                "itemref",
                attributes: ["idref": id, "linear": isLinear ? nil : "no"]
                    .compactMapValues { $0 }
            )
            try manifest.insertChild(item)
            try spine.insertChild(itemref, before: before)
            replacements[path] = document.data
            if !removed.contains(path) { newPaths.insert(path) }
            removed.remove(path)
            navigationEdits.append(.add(id: id, path: path, title: navigationLabel, before: nextPath))
            return self
        }

        /// Replaces the XHTML, reading linearity and TOC label while retaining the document's manifest ID and path.
        ///
        /// - Parameters:
        ///   - content: Content to store, in document order when supplied as an array.
        ///   - stylesheets: Stylesheets to attach or link to the generated content.
        @discardableResult
        public func replaceContentDocument(
            with content: XHTMLContentDocument,
            stylesheets: [String] = []
        ) throws -> Self {
            try Self.requireValue(content.navigationLabel, field: "navigation label")
            try replaceXHTML(id: content.id, with: authoredXHTML(for: content, stylesheets: stylesheets))
            try setSpineItemLinearity(id: content.id, isLinear: content.isLinear)
            return try setNavigationLabel(id: content.id, to: content.navigationLabel)
        }

        /// Replaces the complete XHTML at its existing path, retaining its OPF and TOC entries.
        ///
        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - document: XHTML document to add, insert, or use as a replacement.
        @discardableResult
        public func replaceXHTML(id: String, with document: XHTMLDocument) throws -> Self {
            _ = try contentDocumentPath(id)
            return try replaceResourceData(id: id, with: document.data)
        }

        /// Replaces the bytes of a local manifest resource while retaining its path and manifest attributes.
        ///
        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - data: Bytes of the publication or resource being read or stored.
        @discardableResult
        public func replaceResourceData(id: String, with data: Data) throws -> Self {
            guard let item = manifest?.all("item", in: Self.opf).first(where: { $0.matchesID(id) }),
                let path = location(of: item)
            else { throw EPUB.Failure.unknownResource(id) }
            if protectedPaths.contains(path) { throw Failure.protectedResource(path) }
            if sharedPaths.contains(path) { throw Failure.sharedResource(path) }
            replacements[path] = data
            return self
        }

        /// Renames the document's whole-document TOC labels. Fragment labels and XHTML are retained.
        ///
        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - title: Title of the publication or content item.
        @discardableResult
        public func setNavigationLabel(id: String, to title: String) throws -> Self {
            try Self.requireValue(title, field: "document title")
            navigationEdits.append(.rename(path: try contentDocumentPath(id), title: title))
            return self
        }

        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - isLinear: Whether the document belongs to the main reading order.
        @discardableResult
        public func setSpineItemLinearity(id: String, isLinear: Bool) throws -> Self {
            let matches = spineItems.filter { $0.attributes[.idRef] == id }
            guard !matches.isEmpty else { throw Failure.unknownSpineItem(id) }
            for item in matches {
                try item.setAttribute("linear", to: isLinear ? nil : "no")
            }
            return self
        }

        /// Moves a spine entry to a new index in the reading order. The navigation document is independent.
        ///
        /// - Parameters:
        ///   - source: Zero-based index of the spine item to move.
        ///   - destination: Zero-based destination index in the spine.
        @discardableResult
        public func moveSpineItem(from source: Int, to destination: Int) throws -> Self {
            guard let spine else { throw Failure.missingElement("spine") }
            var items = spineItems
            guard items.indices.contains(source) else { throw Failure.invalidSpineIndex(source) }
            guard items.indices.contains(destination) else { throw Failure.invalidSpineIndex(destination) }
            guard source != destination else { return self }
            let item = items.remove(at: source)
            try spine.removeChild(item)
            try spine.insertChild(item, before: items.indices.contains(destination) ? items[destination] : nil)
            return self
        }

        /// Removes the document and its navigation references. Other references must be repaired within the batch.
        ///
        /// - Parameters:
        ///   - id: Identifier used to address this item.
        @discardableResult
        public func removeContentDocument(id: String) throws -> Self {
            let path = try contentDocumentPath(id)
            if protectedPaths.contains(path) { throw Failure.protectedResource(path) }
            if let item = xhtmlManifestItem(id) { try manifest?.removeChild(item) }
            for item in spineItems where item.attributes[.idRef] == id { try spine?.removeChild(item) }
            if let guide = package.root.first("guide", in: Self.opf) {
                for reference in guide.all("reference", in: Self.opf)
                where reference.attributes[.href].flatMap({ Self.localPath($0, relativeTo: packagePath) }) == path {
                    try guide.removeChild(reference)
                }
                if guide.all("reference", in: Self.opf).isEmpty { try package.root.removeChild(guide) }
            }
            replacements.removeValue(forKey: path)
            if newPaths.remove(path) == nil && !sharedPaths.contains(path) { removed.insert(path) }
            navigationEdits.append(.remove(path: path))
            return self
        }

        func patch(
            modifiedAt: Date,
            archive: EPUBArchive
        ) throws -> (replacements: [String: Data], removed: Set<String>) {
            if !newPaths.isEmpty {
                var paths = Set(archive.filePaths.filter { !removed.contains($0) }.map(EPUBPackageWriter.caseFold))
                for path in newPaths.sorted() {
                    guard paths.insert(EPUBPackageWriter.caseFold(path)).inserted else {
                        throw CreationError.duplicatePath(path)
                    }
                }
            }
            guard let metadata else { throw Failure.missingElement("metadata") }
            let identifier = Self.identifier(in: self.package.root, container: dublinCore)
            for (field, value) in [
                ("title", primaryValue(.title)), ("language", primaryValue(.language)),
                ("identifier", identifier),
            ] {
                try Self.requireValue(value ?? "", field: field)
            }
            let identifierChanged = identifier != originalIdentifier
            if identifierChanged && !protectedPaths.isEmpty { throw Failure.identifierUsedForEncryption }
            if version == .epub3 {
                guard modifiedAt.timeIntervalSinceReferenceDate.isFinite else {
                    throw CreationError.invalidModificationDate
                }
                let property = EPUBMetadataMarkup.modifiedProperty
                let elements = metadata.all(.meta, in: Self.opf).filter {
                    $0.attributes[.property] == property && $0.attributes[.refines] == nil
                }
                let stamp = modifiedAt.formatted(.iso8601)
                if let element = elements.first {
                    guard elements.count == 1, element.replaceText(with: stamp) else {
                        throw CreationError.invalidMetadata(property)
                    }
                } else {
                    try metadata.insertChild(Self.metadataElement(.property(property, stamp)))
                }
            }

            try validateMetadataReferences()
            guard spineItems.contains(where: { $0.attributes[.linear] != "no" }) else {
                throw CreationError.invalidReadingOrder("spine")
            }
            var output = replacements
            output[packagePath] = try package.serialized()
            func checkEditable(_ path: String) throws {
                if protectedPaths.contains(path) { throw Failure.protectedResource(path) }
                if sharedPaths.contains(path) { throw Failure.sharedResource(path) }
            }
            func updateNavigation(at path: String, version: Version) throws {
                try checkEditable(path)
                let navigation: PublicationXML
                if let data = output[path] {
                    navigation = try PublicationXML(data: data)
                } else {
                    navigation = try archive.xml(path)
                }
                try EPUBNavigationEditor.apply(
                    navigationEdits,
                    to: navigation.root,
                    path: path,
                    version: version,
                    identifier: identifierChanged ? identifier : nil
                )
                output[path] = try navigation.serialized()
            }
            if !navigationEdits.isEmpty || (version == .epub2 && identifierChanged) {
                guard let path = navigationPath else { throw Failure.missingElement("navigation") }
                try updateNavigation(at: path, version: version)
            }
            if version == .epub3, let ncxPath = legacyNavigationPath {
                if let navigationPath, replacements[ncxPath] == nil,
                    replacements[navigationPath] != nil, let data = output[navigationPath],
                    let title = primaryValue(.title), let language = primaryValue(.language), let identifier,
                    let ncx = try EPUBNCXWriter.make(
                        from: PublicationXML(data: data).root,
                        navigationPath: navigationPath,
                        path: ncxPath,
                        title: title,
                        language: language,
                        identifier: identifier
                    )
                {
                    try checkEditable(ncxPath)
                    output[ncxPath] = ncx
                } else if !navigationEdits.isEmpty || identifierChanged {
                    try updateNavigation(at: ncxPath, version: .epub2)
                }
            }
            return (output, removed)
        }

        private var metadata: Element? { package.root.first("metadata", in: Self.opf) }
        private var dublinCore: Element? { metadata?.first("dc-metadata", in: Self.opf) ?? metadata }
        private var manifest: Element? { package.root.first("manifest", in: Self.opf) }
        private var spine: Element? { package.root.first("spine", in: Self.opf) }
        private var spineItems: [Element] { spine?.all("itemref", in: Self.opf) ?? [] }

        private var legacyNavigationPath: String? {
            guard let id = spine?.attributes[.toc],
                let item = manifest?.all("item", in: Self.opf).first(where: {
                    $0.matchesID(id) && $0.attributes[.mediaType] == MediaType.ncx
                })
            else { return nil }
            return location(of: item)
        }

        private var metadataLocations: [(parent: Element, entry: Element)] {
            guard let metadata else { return [] }
            return metadata.elements.flatMap { element -> [(parent: Element, entry: Element)] in
                if version == .epub2
                    && (element.matches("dc-metadata", in: Self.opf)
                        || element.matches("x-metadata", in: Self.opf))
                {
                    return element.elements.map { (element, $0) }
                }
                return [(metadata, element)]
            }
        }

        private func metadataLocation(at index: Int) throws -> (parent: Element, entry: Element) {
            let locations = metadataLocations
            guard locations.indices.contains(index) else { throw Failure.invalidMetadataIndex(index) }
            return locations[index]
        }

        private func metadataParent(for entry: MetadataEntry) throws -> Element {
            guard let metadata else { throw Failure.missingElement("metadata") }
            guard version == .epub2 else { return metadata }
            if entry.namespace == Self.dc { return dublinCore ?? metadata }
            return metadata.first("x-metadata", in: Self.opf) ?? metadata
        }

        private func setPrimaryValue(_ field: DublinCoreField, to value: String) throws -> Self {
            try Self.requireValue(value, field: field.rawValue)
            if let element = dublinCore?.first(field.rawValue, in: Self.dc) {
                guard element.replaceText(with: value) else { throw CreationError.invalidMetadata(field.rawValue) }
            } else {
                try addMetadata(.dublinCore(field, value))
            }
            return self
        }

        private func primaryValue(_ field: DublinCoreField) -> String? {
            dublinCore?.first(field.rawValue, in: Self.dc)?.text
        }

        private static func identifier(in root: Element, container: Element?) -> String? {
            guard let id = root.attributes[.uniqueIdentifier] else { return nil }
            return container?.all("identifier", in: dc).first { $0.attributes[.id] == id }?.text
        }

        private func validateMetadataReferences() throws {
            var ids: Set<String> = []
            var elements = [package.root]
            while let element = elements.popLast() {
                if let id = element.attributes[.id] ?? element.attributes[.xmlID] {
                    guard ids.insert(id).inserted else { throw CreationError.duplicateIdentifier(id) }
                }
                elements.append(contentsOf: element.elements)
            }
            for entry in metadataEntries {
                if let reference = entry.refines, reference.hasPrefix("#"), !ids.contains(String(reference.dropFirst()))
                {
                    throw CreationError.unresolvedReference(id: entry.id ?? entry.name, reference: reference)
                }
            }
        }

        private func authoredXHTML(for content: XHTMLContentDocument, stylesheets: [String]) throws -> XHTMLDocument {
            try Self.requireValue(content.title, field: "document title")
            return try EPUB.makeXHTML(
                content,
                content: EPUB.documentContent(content, version: version),
                language: primaryValue(.language) ?? "",
                stylesheets: stylesheets,
                version: version
            )
        }

        private func xhtmlManifestItem(_ id: String) -> Element? {
            manifest?.all("item", in: Self.opf).first { item in
                item.matchesID(id) && item.attributes[.mediaType] == MediaType.xhtml
                    && location(of: item).map { $0 != navigationPath } == true
            }
        }

        private func contentDocumentPath(_ id: String) throws -> String {
            guard spineItems.contains(where: { $0.attributes[.idRef] == id }),
                let item = xhtmlManifestItem(id), let path = location(of: item)
            else { throw Failure.unknownContentDocument(id) }
            return path
        }

        private func location(of item: Element) -> String? {
            guard let href = item.attributes[.href],
                case let .archive(path) = EPUBPackageReader.location(of: href, relativeTo: packagePath)
            else { return nil }
            return path
        }

        private static func localPath(_ href: String, relativeTo path: String) -> String? {
            if case let .local(path, _) = EPUBArchive.linkDestination(href, relativeTo: path) { return path }
            return nil
        }

        private static func requireValue(_ value: String, field: String) throws {
            guard value.contains(where: { !$0.isWhitespace }) else { throw CreationError.missingField(field) }
        }

        private static func element(_ name: String, attributes: [String: String]) throws -> Element {
            let attributes = attributes.merging(["xmlns": opf]) { _, namespace in namespace }
            let markup = try RichTextXML.element(name, attributes: attributes, content: nil)
            return try PublicationXML(data: Data(markup.utf8)).root
        }

        private static func metadataElement(_ entry: MetadataEntry) throws -> Element {
            for id in EPUBMetadataMarkup.identifiers(in: [entry]) where !PublicationXML.isNCName(id) {
                throw CreationError.invalidIdentifier(id)
            }
            let markup = try EPUBMetadataMarkup.markup(entry)
            let root = try PublicationXML(
                data: Data("<metadata xmlns=\"\(opf)\">\(markup)</metadata>".utf8)
            ).root
            guard let element = root.elements.first else { throw CreationError.invalidMetadata(entry.name) }
            return element
        }
    }
}

extension EPUB.Editor {
    private func chapterRegistry() -> BookAssets {
        let registry = BookAssets(layout: pathLayout)
        if pathLayout.naming != .sequential { registry.reservePath("footnotes.xhtml") }
        func reserve(_ element: PublicationXML.Element) {
            if let id = element.attributes[.id] { registry.reserve(id) }
            for child in element.elements { reserve(child) }
        }
        reserve(package.root)
        let directory = packagePath.dropLast(packagePath.reversed().prefix { $0 != "/" }.count)
        for path in archivePaths + Array(newPaths) where !removed.contains(path) && path.hasPrefix(directory) {
            registry.reservePath(String(path.dropFirst(directory.count)))
        }
        return registry
    }

    func registry(for book: EPUB) -> BookAssets {
        let registry = chapterRegistry()
        for item in book.resources {
            guard case let .archive(path) = item.location else { continue }
            let relative = EPUBArchive.href(for: path, relativeTo: packagePath).removingPercentEncoding ?? path
            if !protectedPaths.contains(path) {
                registry.include(item.id, path: relative, type: item.publicationMediaType) {
                    try book.resourceData(id: item.id)
                }
            }
        }
        return registry
    }

    private func archivePath(_ relative: String) throws -> String {
        guard let path = EPUBArchive.resolve(EPUBArchive.href(for: relative), relativeTo: packagePath),
            EPUBPackageWriter.isResourcePath(path)
        else { throw EPUB.CreationError.invalidPath(relative) }
        return path
    }

    private func addFile(id: String, path: String, type: PublicationMediaType, data: Data) throws {
        guard let manifest else { throw Failure.missingElement("manifest") }
        let absolute = try archivePath(path)
        guard !manifest.all("item", in: Self.opf).contains(where: { location(of: $0) == absolute }) else {
            throw EPUB.CreationError.duplicatePath(absolute)
        }
        let element = try Self.element(
            "item",
            attributes: ["id": id, "href": EPUBArchive.href(for: path), "media-type": type.rawValue]
        )
        try manifest.insertChild(element)
        replacements[absolute] = data
        newPaths.insert(absolute)
    }

    func install(_ assets: BookAssets) throws {
        for file in assets.additions { try addFile(id: file.id, path: file.path, type: file.type, data: file.data) }
    }

    private func unusedID(_ base: String) -> String {
        var id = base
        while package.root.path(to: { $0.matchesID(id) }) != nil { id += "-" }
        return id
    }

    func insertChapter(_ document: EPUB.XHTMLContentDocument, stylesheets: [String]) throws {
        try Self.requireValue(document.title, field: "document title")
        var document = document
        document.generatedPath = try document.generatedLocation(
            using: chapterRegistry(),
            version: version,
            language: primaryValue(.language) ?? "und"
        )
        let content = try EPUB.documentContent(document, version: version)
        let paths =
            manifest?.all("item", in: Self.opf).compactMap { $0.attributes[.href]?.removingPercentEncoding } ?? []
        var notes = EPUBNotes(documentContent: [content], paths: paths)
        let language = primaryValue(.language) ?? "und"
        let xhtml = try EPUB.makeXHTML(
            document,
            content: notes.replacingReferences(in: content, from: document.href),
            language: language,
            stylesheets: stylesheets,
            version: version
        )
        try insertXHTML(id: document.id, navigationLabel: document.title, document: xhtml, generatedPath: document.path)
        if !notes.isEmpty {
            let id = unusedID("footnotes")
            let asset = try notes.asset(
                id: id,
                title: "Notes",
                language: language,
                stylesheets: stylesheets,
                version: version
            )
            guard case let .file(path, bytes) = asset.source else { throw Failure.missingElement("notes") }
            try addFile(id: id, path: path, type: .xhtml, data: bytes)
            try spine?.insertChild(Self.element("itemref", attributes: ["idref": id, "linear": "no"]))
        }
    }

    func appendImage(
        _ file: BookAssets.File,
        in id: String,
        alt: String,
        attributes: [String: String],
        book: EPUB
    ) throws {
        let path = try contentDocumentPath(id)
        let xml = try PublicationXML(data: book.resourceData(id: id))
        guard let body = xml.root.first(.body, in: XMLNamespace.xhtml) else { throw Failure.missingElement("body") }
        var attrs = attributes
        attrs[.src] = EPUBArchive.href(for: try archivePath(file.path), relativeTo: path)
        attrs[.alt] = alt.isEmpty ? attributes[.alt] ?? "" : alt
        let image = try RichTextXML.element(.img, attributes: attrs, content: nil)
        let markup = try RichTextXML.element(.p, attributes: ["xmlns": XMLNamespace.xhtml], content: image)
        try body.insertChild(PublicationXML(data: Data(markup.utf8)).root)
        try replaceResourceData(id: id, with: xml.serialized())
    }

    func linkStyle(_ file: BookAssets.File, in id: String, book: EPUB) throws {
        let source = try contentDocumentPath(id)
        let xml = try PublicationXML(data: replacements[source] ?? book.resourceData(id: id))
        guard let head = xml.root.first(.head, in: XMLNamespace.xhtml) else { throw Failure.missingElement("head") }
        let path = try archivePath(file.path)
        let href = EPUBArchive.href(for: path, relativeTo: source)
        if head.all(.link, in: XMLNamespace.xhtml).contains(where: {
            $0.attributes["rel"] == "stylesheet" && $0.attributes[.href] == href
        }) {
            return
        }
        let markup = try RichTextXML.element(
            .link,
            attributes: [
                "xmlns": XMLNamespace.xhtml,
                "rel": "stylesheet", "type": "text/css", "href": href,
            ],
            content: nil
        )
        try head.insertChild(PublicationXML(data: Data(markup.utf8)).root)
        try replaceResourceData(id: id, with: xml.serialized())
    }

    func designateCover(_ file: BookAssets.File, attributes: [String: String], book: EPUB) throws {
        guard let metadata, let manifest, let spine else { throw Failure.missingElement("metadata, manifest or spine") }
        let parent = metadata.first("x-metadata", in: Self.opf) ?? metadata
        let entries = parent.all(.meta, in: Self.opf).filter { $0.attributes[.name] == "cover" }
        if entries.isEmpty {
            try parent.insertChild(Self.element("meta", attributes: ["name": "cover", "content": file.id]))
        }
        for entry in entries { try entry.setAttribute("content", to: file.id) }
        if version == .epub3 {
            for item in manifest.all("item", in: Self.opf) {
                var values = (item.attributes["properties"] ?? "").split(whereSeparator: \.isWhitespace).filter {
                    $0 != "cover-image"
                }
                if item.matchesID(file.id) { values.append("cover-image") }
                try item.setAttribute("properties", to: values.isEmpty ? nil : values.joined(separator: " "))
            }
        }
        var attrs = attributes
        attrs["alt"] = attrs["alt"] ?? book.title ?? "Cover"
        let imagePath = try archivePath(file.path)
        let knownPage = book.resources.first {
            $0.id.hasPrefix("cover-page") && $0.mediaType == MediaType.xhtml && $0.href.hasSuffix("cover.xhtml")
        }
        if let page = knownPage, case let .archive(path) = page.location {
            let xml = try PublicationXML(data: book.resourceData(id: page.id))
            if let old = book.coverImage, case let .archive(oldPath) = old.location,
                let image = xml.root.path(to: { node in
                    guard node.matches(.img, in: XMLNamespace.xhtml), let src = node.attributes[.src] else {
                        return false
                    }
                    return Self.localPath(src, relativeTo: path) == oldPath
                })?.last
            {
                attrs["src"] = EPUBArchive.href(for: imagePath, relativeTo: path)
                for (key, value) in attrs {
                    guard PublicationXML.isQualifiedName(key) else { throw RichTextError.invalidAttributeName(key) }
                    try image.setAttribute(key, to: value)
                }
                try replaceResourceData(id: page.id, with: xml.serialized())
                return
            }
        }
        let id = unusedID("cover-page")
        var path = "cover.xhtml"
        let paths = Set(manifest.all("item", in: Self.opf).compactMap { $0.attributes[.href]?.lowercased() })
        while paths.contains(path) { path = "new-" + path }
        attrs["src"] = EPUBArchive.href(for: imagePath, relativeTo: try archivePath(path))
        let image = RichText.element(.init(.image, attributes: attrs))
        let page = try EPUB.XHTMLDocument(
            title: book.title ?? "Cover",
            language: book.languages.first ?? "und",
            blocks: [TextBlock(content: [image])],
            version: version
        )
        try addFile(id: id, path: path, type: .xhtml, data: page.data)
        try spine.insertChild(Self.element("itemref", attributes: ["idref": id]), before: spineItems.first)
        if version == .epub2 {
            let guide =
                try package.root.first("guide", in: Self.opf)
                ?? package.root.insertChild(Self.element("guide", attributes: [:]))
            if let entry = guide.all("reference", in: Self.opf).first(where: { $0.attributes["type"] == "cover" }) {
                try entry.setAttribute("href", to: path)
            } else {
                try guide.insertChild(Self.element("reference", attributes: ["type": "cover", "href": path]))
            }
        }
    }
}
