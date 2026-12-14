import FB2

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EBOOK {
    /// A fallback applied while projecting editable content into FictionBook.
    public enum ConversionWarning: Equatable, Sendable {
        case unresolvedLink(document: String, href: String)
        case imageReplaced(document: String, source: String?)
        case unsupportedElement(document: String, name: String)
        case flattenedSection(document: String, id: String?)
        case listConvertedToText(document: String)
    }

    /// Serialized output and the fallbacks encountered during export.
    public struct ConversionResult: Sendable {
        public let data: Data
        public let warnings: [ConversionWarning]

        /// Atomically writes the serialized publication.
        public func write(to url: URL) throws {
            try data.write(to: url, options: .atomic)
        }
    }

    /// Reports selected FB2 export fallbacks. EPUB uses native validation and returns no warnings.
    /// Import losses and CSS fidelity are not assessed.
    public func convert(to format: Format) throws -> ConversionResult {
        switch format {
        case .epub:
            return try ConversionResult(data: data(as: format), warnings: [])
        case let .fb2(container):
            let copy = try resolvingResources()
            let projection = try FB2Projection(book: copy, reporting: true)
            let data = try copy.fb2(using: projection).data(container: container)
            return ConversionResult(data: data, warnings: projection.warnings)
        }
    }
}
