import FB2

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EBOOK {
    /// A fallback applied while projecting editable content into a publication.
    public enum ConversionWarning: Equatable, Sendable {
        case illustrationsOnly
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

    /// Reports selected FB2 fallbacks and image-only CBZ conversion. EPUB and Markdown return no warnings.
    /// Import losses and CSS fidelity are not assessed.
    public func convert(to format: Format) throws -> ConversionResult {
        switch format {
        case .cbz:
            return try ConversionResult(data: data(as: format), warnings: [.illustrationsOnly])
        case .epub, .markdown:
            return try ConversionResult(data: data(as: format), warnings: [])
        case let .fb2(container):
            let copy = try resolvingResources()
            let projection = try FB2Projection(book: copy, reporting: true)
            let data = try copy.fb2(using: projection).data(container: container)
            return ConversionResult(data: data, warnings: projection.warnings)
        }
    }
}

extension EBOOK {
    /// Detect the source format and write a new publication. Use a directory URL for split Markdown.
    @discardableResult
    public static func convert(from input: URL, to output: URL) throws -> [ConversionWarning] {
        try Self(contentsOf: input).export(to: output)
    }

    /// Infer the destination from its extension or directory URL. Never overwrite existing output.
    @discardableResult
    public func export(to output: URL) throws -> [ConversionWarning] {
        if output.hasDirectoryPath {
            try writeMarkdownDirectory(to: output)
            return []
        }
        guard let format = Format(filename: output.lastPathComponent) else { throw Failure.unknownFormat }
        let result = try convert(to: format)
        try result.data.write(to: output, options: .withoutOverwriting)
        return result.warnings
    }
}

extension EBOOK.Format {
    public init?(filename: String) {
        let name = filename.lowercased()
        if name.hasSuffix(".epub") {
            self = .epub
        } else if name.hasSuffix(".fb2.zip") {
            self = .fb2(.zip)
        } else if name.hasSuffix(".fb2") {
            self = .fb2()
        } else if name.hasSuffix(".md") || name.hasSuffix(".markdown") {
            self = .markdown
        } else if name.hasSuffix(".cbz") {
            self = .cbz
        } else {
            return nil
        }
    }
}
