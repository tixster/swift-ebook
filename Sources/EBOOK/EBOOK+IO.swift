import CBZ
public import EBOOKCore
import EPUB
public import FB2

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EBOOK {
    /// Output format and packaging for a serialized book.
    public enum Format: Equatable, Sendable {
        /// EPUB output.
        case epub
        /// UTF-8 Markdown with one top-level heading per chapter.
        case markdown
        /// ZIP archive of raster pages.
        case cbz
        /// FictionBook output with the specified container.
        case fb2(FB2.Container = .xml)
    }

    /// Creates a `EBOOK` value.
    ///
    /// - Parameters:
    ///   - url: URL to read from or write to.
    ///   - format: Publication format or output variant.
    public init(contentsOf url: URL, as format: Format) throws {
        switch format {
        case .markdown:
            try self.init(
                markdownURL: url,
                isDirectory: FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
                    == .typeDirectory
            )
        case .cbz:
            try self.init(cbz: Data(contentsOf: url), title: url.deletingPathExtension().lastPathComponent)
        case .epub: try self.init(epub: EPUB(contentsOf: url))
        case .fb2: try self.init(fb2: FB2(contentsOf: url))
        }
    }

    /// Creates a `EBOOK` value.
    ///
    /// - Parameters:
    ///   - data: Bytes of the publication or resource being read or stored.
    ///   - format: Publication format or output variant.
    public init(data: Data, as format: Format) throws {
        switch format {
        case .markdown:
            guard let source = String(data: data, encoding: .utf8) else { throw Failure.invalidDocument("UTF-8") }
            try self.init(markdown: source)
        case .cbz: try self.init(cbz: data)
        case .epub: try self.init(epub: EPUB(data: data))
        case .fb2: try self.init(fb2: FB2(data: data))
        }
    }

    /// - Parameters:
    ///   - format: Publication format or output variant.
    ///   - compression: ZIP entry compression, ignored for raw XML.
    public func data(as format: Format, compression: PublicationCompression = .deflate) throws -> Data {
        switch format {
        case .markdown: Data(try resolvingResources().markdown().utf8)
        case .cbz: try cbz().data(compression: compression)
        case .epub: try epub().data(compression: compression)
        case let .fb2(container): try fb2().data(container: container, compression: compression)
        }
    }

    /// - Parameters:
    ///   - url: URL to read from or write to.
    ///   - format: Publication format or output variant.
    ///   - compression: ZIP entry compression, ignored for raw XML.
    public func write(to url: URL, as format: Format, compression: PublicationCompression = .deflate) throws {
        switch format {
        case .markdown where url.hasDirectoryPath: try writeMarkdownDirectory(to: url)
        case .markdown, .cbz: try data(as: format, compression: compression).write(to: url, options: .atomic)
        case .epub: try epub().write(to: url, compression: compression)
        case let .fb2(container): try fb2().write(to: url, container: container, compression: compression)
        }
    }
}
