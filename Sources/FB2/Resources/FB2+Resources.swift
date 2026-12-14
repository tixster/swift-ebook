public import EBOOKCore

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

extension FB2 {
    public struct Resource: Equatable, Sendable {
        public let id: String
        public let mediaType: String
        public var publicationMediaType: PublicationMediaType { .init(rawValue: mediaType) }
    }

    /// Packaging for the FictionBook XML document.
    public enum Container: Equatable, Sendable {
        /// A plain FictionBook XML file.
        case xml
        /// A ZIP archive containing a FictionBook XML file.
        case zip
    }
}

extension FB2: PublicationResourceProviding {
    /// Selects embedded binaries and stylesheets. Illustrations include images in notes.
    public func resources(matching filter: ResourceFilter) -> [PublicationResource] {
        let binaries = resources
        var items = binaries.filter { filter.matches($0.publicationMediaType) }.map { resource in
            PublicationResource(id: resource.id, mediaType: resource.publicationMediaType) {
                try resourceData(id: resource.id)
            }.streaming { try writeResource(id: resource.id, to: $0) }
        }
        switch filter {
        case .cover, .illustrations:
            let references = filter == .cover ? coverImageReferences : imageReferences
            return PublicationResource.ordered(items, by: references.compactMap(FB2LinkValidator.fragment))
        default:
            var ids = Set(binaries.map(\.id))
            for (index, sheet) in stylesheets.enumerated() where filter.matches(sheet.publicationMediaType) {
                var id = "stylesheet-\(index + 1)"
                while !ids.insert(id).inserted { id += "-" }
                items.append(.init(id: id, mediaType: sheet.publicationMediaType) { Data(sheet.content.utf8) })
            }
            return items
        }
    }
}
