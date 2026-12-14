public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EPUB {
    /// Collects XHTML content documents, metadata and resources for a new EPUB and generates its navigation on build.
    public final class Builder {
        public var version: Version
        public var title: String
        public var language: String
        public var authors: [String]
        public var identifier: String
        public var languageTag: LanguageTag {
            get { .init(rawValue: language) }
            set { language = newValue.rawValue }
        }
        public var publicationIdentifier: PublicationIdentifier {
            get { .init(rawValue: identifier) }
            set { identifier = newValue.rawValue }
        }
        public var modifiedAt: Date = .now
        public var contentDocuments: [XHTMLContentDocument] = []
        public var cover: Cover?
        public let pathLayout: PathLayout
        public var assets: [Asset] = []
        public var stylesheets: [String] = []
        public var contentsTitle = "Contents"
        public var notesTitle = "Notes"
        public var mediaOverlays: [MediaOverlay] = []
        public var mediaOverlayMetadata: MediaOverlayMetadata = .init()
        public var pageList: PageList?
        public var landmarks: Landmarks?
        public var contributors: [Contributor] = []
        public var collections: [Collection] = []
        public var additionalMetadata: [MetadataEntry] = []
        public var packageCollections: [PackageCollection] = []
        public var metadataPrefixes: String?
        public var rendition: Rendition = .init()
        public var pageProgressionDirection: PageProgressionDirection?

        /// Creates a `Builder` value.
        ///
        /// - Parameters:
        ///   - title: Title of the publication or content item.
        ///   - language: Primary BCP 47 language tag for the publication.
        ///   - authors: Publication or section authors in display order.
        ///   - version: Format version to use.
        ///   - identifier: Unique package identifier. The default generates a new UUID.
        ///   - pathLayout: Directories and naming strategy for generated chapters and assets.
        public convenience init(
            title: String,
            language: LanguageTag,
            authors: [String] = [],
            version: Version = .epub3,
            identifier: PublicationIdentifier = .uuid(UUID()),
            pathLayout: PathLayout = .init()
        ) {
            self.init(
                title: title,
                language: language.rawValue,
                authors: authors,
                version: version,
                identifier: identifier.rawValue,
                pathLayout: pathLayout
            )
        }

        /// Creates a `Builder` value.
        ///
        /// - Parameters:
        ///   - title: Title of the publication or content item.
        ///   - language: Primary BCP 47 language tag for the publication.
        ///   - authors: Publication or section authors in display order.
        ///   - version: Format version to use.
        ///   - identifier: Unique package identifier. The default generates a new UUID.
        ///   - pathLayout: Directories and naming strategy for generated chapters and assets.
        public init(
            title: String,
            language: String,
            authors: [String] = [],
            version: Version = .epub3,
            identifier: String = "urn:uuid:\(UUID().uuidString.lowercased())",
            pathLayout: PathLayout = .init()
        ) {
            self.pathLayout = pathLayout
            self.version = version
            self.title = title
            self.language = language
            self.authors = authors
            self.identifier = identifier
        }

        /// - Parameters:
        ///   - document: XHTML document to add, insert, or use as a replacement.
        @discardableResult
        public func addContentDocument(_ document: XHTMLContentDocument) -> Self {
            contentDocuments.append(document)
            return self
        }

        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - title: Title of the publication or content item.
        ///   - includeTitleHeading: Insert the title unless the first block is a heading.
        ///   - blocks: Text blocks in reading order.
        ///   - isLinear: Whether the document belongs to the main reading order.
        @discardableResult
        public func addContentDocument(
            id: String? = nil,
            title: String,
            includeTitleHeading: Bool = true,
            blocks: [TextBlock],
            isLinear: Bool = true
        ) -> Self {
            addContentDocument(
                .init(
                    id: id ?? nextContentID(),
                    title: title,
                    includeTitleHeading: includeTitleHeading,
                    blocks: blocks,
                    isLinear: isLinear
                )
            )
        }

        /// - Parameters:
        ///   - entry: Metadata entry to insert or use as a replacement.
        @discardableResult
        public func addMetadata(_ entry: MetadataEntry) -> Self {
            additionalMetadata.append(entry)
            return self
        }

        /// - Parameters:
        ///   - asset: Resource to include in the EPUB manifest.
        @discardableResult
        public func addAsset(_ asset: Asset) -> Self {
            assets.append(asset)
            return self
        }

        /// - Parameters:
        ///   - href: Link target, resolved relative to the containing document when relative.
        @discardableResult
        public func addStylesheet(_ href: String) -> Self {
            stylesheets.append(href)
            return self
        }

        /// - Parameters:
        ///   - cover: Cover image to embed, or nil to omit it.
        @discardableResult
        public func setCover(_ cover: Cover?) -> Self {
            self.cover = cover
            return self
        }

        public func build() throws -> EPUB {
            let paths = registry(includingChapters: false)
            if pathLayout.naming != .sequential {
                for path in ["navigation.xhtml", "footnotes.xhtml", EPUBArchive.Path.coverPage] {
                    paths.reservePath(path)
                }
            }
            var documents = contentDocuments
            for i in documents.indices {
                let document = documents[i]
                documents[i].generatedPath = try document.generatedLocation(
                    using: paths,
                    version: version,
                    language: language
                )
            }
            var result = try EPUB(
                version: version,
                title: title,
                language: language,
                authors: authors,
                contentDocuments: documents,
                cover: cover,
                assets: assets,
                stylesheets: stylesheets,
                contentsTitle: contentsTitle,
                notesTitle: notesTitle,
                identifier: identifier,
                modifiedAt: modifiedAt,
                mediaOverlays: mediaOverlays,
                mediaOverlayMetadata: mediaOverlayMetadata,
                pageList: pageList,
                landmarks: landmarks,
                contributors: contributors,
                collections: collections,
                additionalMetadata: additionalMetadata,
                packageCollections: packageCollections,
                metadataPrefixes: metadataPrefixes,
                rendition: rendition,
                pageProgressionDirection: pageProgressionDirection
            )
            result.pathLayout = pathLayout
            result.automaticStyleIDs = assets.compactMap { asset in
                guard case let .file(path, _) = asset.source, asset.mediaType == .css,
                    stylesheets.contains(EPUBArchive.href(for: path))
                else { return nil }
                return asset.id
            }
            return result
        }
    }
}
