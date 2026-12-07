@_exported public import EBOOKCore
public import Foundation

/// An editable book that can be opened from or exported to an EPUB or FictionBook publication.
public struct EBOOK: Sendable {
    public var metadata: PublicationMetadata
    public var documents: [Document]
    public var resources: [Resource]
    /// Targets are URI references relative to the publication root.
    public var navigation: [NavigationItem]
    public var coverResourceID: String?

    let generatedIdentifier = "urn:uuid:" + UUID().uuidString.lowercased()

    public init(
        metadata: PublicationMetadata,
        documents: [Document] = [],
        resources: [Resource] = [],
        navigation: [NavigationItem] = [],
        coverResourceID: String? = nil
    ) {
        self.metadata = metadata
        self.documents = documents
        self.resources = resources
        self.navigation = navigation
        self.coverResourceID = coverResourceID
    }

    public enum Failure: Error, Equatable {
        case missingField(String)
        case duplicateID(String)
        case duplicatePath(String)
        case invalidDocument(String)
        case invalidResource(String)
        case invalidMetadata(String)
        case unknownDocument(String)
        case unknownResource(String)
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

        /// The XHTML body or the contents of the document's root for other markup.
        public var content: [Node] {
            get { root[child: "body"]?.children ?? root.children }
            set {
                if root[child: "body"] != nil {
                    root[child: "body"]?.children = newValue
                } else {
                    root.children = newValue
                }
            }
        }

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

        public init(
            id: String,
            title: String,
            path: String? = nil,
            language: String? = nil,
            readingOrder: ReadingOrder = .linear,
            content: [Node]
        ) {
            var attributes = ["xmlns": XMLNamespace.xhtml, "xmlns:epub": XMLNamespace.epub]
            attributes["xml:lang"] = language
            attributes["lang"] = language
            self.init(
                id: id,
                title: title,
                path: path,
                readingOrder: readingOrder,
                root: .init(
                    "html",
                    attributes: attributes,
                    children: [
                        .element(.init("head", children: [.element(.init("title", text: title))])),
                        .element(.init("body", children: content)),
                    ]
                )
            )
        }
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
        public enum Source: Equatable, Sendable {
            /// The path is unescaped and relative to the publication root.
            case file(path: String, data: Data)
            case remote(href: String)
        }

        public var id: String
        public var mediaType: MediaType
        public var source: Source
        public var properties: [ManifestProperty]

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

        public init(title: String, target: String? = nil, children: [NavigationItem] = []) {
            self.title = title
            self.target = target
            self.children = children
        }
    }
}
