public import EBOOKCore

extension EPUB {
    public struct Resource: Equatable, Sendable {
        /// Location of an EPUB manifest resource.
        public enum Location: Hashable, Sendable {
            /// A resource located at a path inside the EPUB archive.
            case archive(path: String)
            /// A resource referenced by an external URL.
            case remote(href: String)
        }

        public let id: String
        public let href: String
        public let mediaType: String
        public var publicationMediaType: PublicationMediaType { .init(rawValue: mediaType) }
        public let properties: [String]
        public let fallbackID: String?
        public let fallbackStyleID: String?
        public let requiredNamespace: String?
        public let requiredModules: [String]
        public let mediaOverlayID: String?
        public let location: Location
    }

    public struct SpineItem: Equatable, Sendable {
        public let resourceID: String
        public let isLinear: Bool
        public let properties: [String]
        public let rendition: Rendition
        public let pagePlacement: PagePlacement?

        /// Creates a `SpineItem` value.
        ///
        /// - Parameters:
        ///   - resourceID: Manifest or resource ID used to find the target.
        ///   - isLinear: Whether the document belongs to the main reading order.
        ///   - properties: Vocabulary tokens to declare on the manifest item or spine item.
        ///   - rendition: Layout, orientation, and spread settings to apply.
        ///   - pagePlacement: Preferred left, right, or centered position in a spread.
        public init(
            resourceID: String,
            isLinear: Bool = true,
            properties: [String] = [],
            rendition: Rendition = .init(),
            pagePlacement: PagePlacement? = nil
        ) {
            let typed = EPUBRenditionMarkup.spineProperties(for: rendition, placement: pagePlacement)
            let flags = properties + typed.filter { !properties.contains($0) }
            var diagnostics: [Diagnostic] = []
            let settings = EPUBRenditionMarkup().readSpineItem(
                properties: flags,
                resourceID: resourceID,
                diagnostics: &diagnostics
            )
            self.init(resourceID: resourceID, isLinear: isLinear, properties: flags, settings: settings)
        }

        init(
            resourceID: String,
            isLinear: Bool,
            properties: [String],
            settings: (rendition: Rendition, placement: PagePlacement?)
        ) {
            self.resourceID = resourceID
            self.isLinear = isLinear
            self.properties = properties
            self.rendition = settings.rendition
            self.pagePlacement = settings.placement
        }
    }
}
