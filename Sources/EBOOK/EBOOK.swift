@_exported public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

/// An editable book that can be opened from or exported to an EPUB or FictionBook publication.
public struct EBOOK: Sendable {
    public typealias PathLayout = BookPathLayout
    /// Applies to subsequently generated paths. Existing files keep their locations.
    public var pathLayout: PathLayout
    public var metadata: PublicationMetadata
    public var documents: [Document]
    public var resources: [Resource]
    /// Targets are URI references relative to the publication root.
    public var navigation: [NavigationItem]
    public var coverResourceID: String?
    /// EPUB 3 page turns, independent of the order of chapters and the direction of the text.
    public var pageProgressionDirection: PageProgressionDirection?

    public internal(set) var coverAttributes: [String: String] = [:]
    var globalStylesheetIDs: [String] = []
    let generatedIdentifier = "urn:uuid:" + UUID().uuidString.lowercased()

    /// Creates a `EBOOK` value.
    ///
    /// - Parameters:
    ///   - metadata: Bibliographic or package metadata to store.
    ///   - documents: Content documents in reading order.
    ///   - resources: Resources associated with the publication’s content.
    ///   - navigation: Navigation entries in display order.
    ///   - coverResourceID: ID of the cover image in the book’s resources.
    ///   - pathLayout: Directories and naming strategy for generated chapters and assets.
    public init(
        metadata: PublicationMetadata,
        documents: [Document] = [],
        resources: [Resource] = [],
        navigation: [NavigationItem] = [],
        coverResourceID: String? = nil,
        pathLayout: PathLayout = .init()
    ) {
        self.pathLayout = pathLayout
        self.metadata = metadata
        self.documents = documents
        self.resources = resources
        self.navigation = navigation
        self.coverResourceID = coverResourceID
    }

    /// Errors the operation can report.
    public enum Failure: Error, Equatable {
        /// The input has no recognized publication signature.
        case unknownFormat
        /// A required field was omitted or left empty.
        case missingField(String)
        /// Multiple publication items use the same identifier.
        case duplicateID(String)
        /// Another resource uses the same archive path.
        case duplicatePath(String)
        /// The content document is invalid.
        case invalidDocument(String)
        /// The resource is malformed or missing a required field.
        case invalidResource(String)
        /// A metadata entry is invalid or cannot be serialized.
        case invalidMetadata(String)
        /// The document ID does not exist in the book.
        case unknownDocument(String)
        /// The requested resource was not found.
        case unknownResource(String)
        case resourceInUse(String)
        /// The element ID was not found in the specified document.
        case unknownElement(documentID: String, elementID: String)
    }

    /// An ordered document with editable XML. Authored content normally uses XHTML.
    public struct Document: Equatable, Sendable {
        public var id: String
        public var path: String
        public var title: String
        public var readingOrder: ReadingOrder
        public var mediaType: MediaType
        public var properties: [ManifestProperty]

        /// Nil marks a document outside the reading order, such as linked supplementary XHTML.
        public var isLinear: Bool? {
            get { readingOrder.isLinear }
            set { readingOrder = .init(isLinear: newValue) }
        }
        public var root: Element

        // Block authors choose the visible title independently of the navigation label.
        var usesBodyTitle = false
        var fixedPage = false

        /// The XHTML body or the contents of the document's root for other markup.
        public var content: [Node] {
            get { root[child: .body]?.children ?? root.children }
            set {
                if root[child: .body] != nil {
                    root[child: .body]?.children = newValue
                } else {
                    root.children = newValue
                }
            }
        }

        /// Creates a `Document` value.
        ///
        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - title: Title of the publication or content item.
        ///   - path: File or resource path, relative to the publication root where applicable.
        ///   - readingOrder: Order or linearity of content in the publication.
        ///   - mediaType: MIME type of the content or resource.
        ///   - properties: Vocabulary tokens to declare on the manifest item or spine item.
        ///   - root: Root element of the chapter’s content tree.
        public init(
            id: String,
            title: String,
            path: String? = nil,
            readingOrder: ReadingOrder = .linear,
            mediaType: MediaType = .xhtml,
            properties: [ManifestProperty] = [],
            root: Element
        ) {
            self.id = id
            self.path = path ?? id + ".xhtml"
            self.title = title
            self.readingOrder = readingOrder
            self.mediaType = mediaType
            self.properties = properties
            self.root = root
        }

        /// Creates a `Document` value.
        ///
        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - title: Title of the publication or content item.
        ///   - path: File or resource path, relative to the publication root where applicable.
        ///   - language: Language tag for the publication or content.
        ///   - readingOrder: Order or linearity of content in the publication.
        ///   - content: Content to store, in document order when supplied as an array.
        public init(
            id: String,
            title: String,
            path: String? = nil,
            language: String? = nil,
            readingOrder: ReadingOrder = .linear,
            content: [Node]
        ) {
            var attributes = ["xmlns": XMLNamespace.xhtml, "xmlns:epub": XMLNamespace.epub]
            attributes[.xmlLang] = language
            attributes[.lang] = language
            self.init(
                id: id,
                title: title,
                path: path,
                readingOrder: readingOrder,
                root: .init(
                    "html",
                    attributes: attributes,
                    children: [
                        .element(.init(.head, children: [.element(.init(.title, text: title))])),
                        .element(.init(.body, children: content)),
                    ]
                )
            )
        }
        /// Creates a `Document` value.
        ///
        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - title: Title of the publication or content item.
        ///   - path: File or resource path, relative to the publication root where applicable.
        ///   - isLinear: Whether the document belongs to the main reading order.
        ///   - mediaType: MIME type of the content or resource.
        ///   - properties: Vocabulary tokens to declare on the manifest item or spine item.
        ///   - root: Root element of the chapter’s content tree.
        public init(
            id: String,
            title: String,
            path: String? = nil,
            isLinear: Bool?,
            mediaType: MediaType = .xhtml,
            properties: [ManifestProperty] = [],
            root: Element
        ) {
            self.init(
                id: id,
                title: title,
                path: path,
                readingOrder: .init(isLinear: isLinear),
                mediaType: mediaType,
                properties: properties,
                root: root
            )
        }

        /// Creates a `Document` value.
        ///
        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - title: Title of the publication or content item.
        ///   - path: File or resource path, relative to the publication root where applicable.
        ///   - language: Language tag for the publication or content.
        ///   - isLinear: Whether the document belongs to the main reading order.
        ///   - content: Content to store, in document order when supplied as an array.
        public init(
            id: String,
            title: String,
            path: String? = nil,
            language: String? = nil,
            isLinear: Bool?,
            content: [Node]
        ) {
            self.init(
                id: id,
                title: title,
                path: path,
                language: language,
                readingOrder: .init(isLinear: isLinear),
                content: content
            )
        }
    }

    public struct Resource: Equatable, Sendable {
        /// Where the resource bytes are stored or referenced.
        public enum Source: Equatable, Sendable {
            /// The path is unescaped and relative to the publication root.
            case file(path: String, data: Data)
            /// A resource referenced by an external URL.
            case remote(href: String)
        }

        public var id: String
        public var mediaType: MediaType
        public var source: Source
        public var properties: [ManifestProperty]

        /// Creates a `Resource` value.
        ///
        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - mediaType: MIME type of the content or resource.
        ///   - source: Source of the resource or item to move.
        ///   - properties: Vocabulary tokens to declare on the manifest item or spine item.
        public init(id: String, mediaType: MediaType, source: Source, properties: [ManifestProperty] = []) {
            self.id = id
            self.mediaType = mediaType
            self.source = source
            self.properties = properties
        }
    }

    public struct NavigationItem: Equatable, Sendable {
        public var title: String
        public var target: String?
        public var children: [NavigationItem]

        /// Creates a `NavigationItem` value.
        ///
        /// - Parameters:
        ///   - title: Title of the publication or content item.
        ///   - target: Destination of the navigation item.
        ///   - children: Nested elements or entries in document order.
        public init(title: String, target: String? = nil, children: [NavigationItem] = []) {
            self.title = title
            self.target = target
            self.children = children
        }
    }
}
