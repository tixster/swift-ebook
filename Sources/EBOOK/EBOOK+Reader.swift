public import EBOOKCore
import EPUB
import FB2

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EBOOK {
    /// Read-only, on-demand access. EPUB keeps its archive open. FB2 retains the parsed XML
    /// and projects individual sections without importing every chapter or decoding all attachments into storage.
    public struct Reader: Sendable, PublicationResourceProviding {
        public struct Options: Sendable {
            public var limits: ReadingLimits
            public var cacheBytes: Int

            /// A zero cache budget disables caching. Limits apply to uncompressed input, not process memory.
            public init(limits: ReadingLimits = .init(), cacheBytes: Int = 0) {
                self.limits = limits
                self.cacheBytes = cacheBytes
            }
        }

        enum Source: Sendable {
            case epub(EPUB)
            case fb2(FB2)
        }

        let source: Source
        private let cache: ResourceCache
        public let metadata: PublicationMetadata
        public let format: Format
        public let chapters: Chapters

        public var cachedBytes: Int { cache.bytes }
        public var cacheHits: Int { cache.hits }
        public func clearCache() { cache.clear() }

        public init(contentsOf url: URL, options: Options = .init()) throws {
            let format = try EBOOK.detectFormat(of: url, limits: options.limits)
            switch format {
            case .markdown, .cbz:
                let book: EBOOK
                if format == .markdown {
                    let directory =
                        try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
                        == .typeDirectory
                    book = try EBOOK(markdownURL: url, isDirectory: directory, limits: options.limits)
                } else {
                    book = try EBOOK(
                        cbz: Data(contentsOf: url),
                        title: url.deletingPathExtension().lastPathComponent,
                        limits: options.limits
                    )
                }
                try self.init(.epub(book.epub()), format, options)
            case .epub: try self.init(.epub(EPUB(contentsOf: url, limits: options.limits)), format, options)
            case .fb2: try self.init(.fb2(FB2(contentsOf: url, limits: options.limits)), format, options)
            }
        }

        public init(data: Data, options: Options = .init()) throws {
            try self.init(data: data, as: EBOOK.detectFormat(of: data, limits: options.limits), options: options)
        }

        /// Pass .markdown explicitly for UTF-8 input without a filename.
        public init(data: Data, as format: Format, options: Options = .init()) throws {
            switch format {
            case .markdown, .cbz:
                if format == .markdown { try options.limits.check(UInt64(data.count)) }
                let book =
                    format == .cbz ? try EBOOK(cbz: data, limits: options.limits) : try EBOOK(data: data, as: format)
                try self.init(.epub(book.epub()), format, options)
            case .epub: try self.init(.epub(EPUB(data: data, limits: options.limits)), format, options)
            case .fb2: try self.init(.fb2(FB2(data: data, limits: options.limits)), format, options)
            }
        }

        private init(_ source: Source, _ format: Format, _ options: Options) {
            self.source = source
            self.format = format
            let cache = ResourceCache(capacity: options.cacheBytes)
            self.cache = cache
            switch source {
            case let .epub(book):
                metadata = book.metadata
                let manifest = book.resourcesByID
                let entries = book.readingOrder.compactMap { entry -> EPUB.Resource? in
                    guard entry.isLinear, let item = manifest[entry.resourceID],
                        case .archive = item.location, item.id != book.navigationDocument?.id,
                        [MediaType.xhtml, MediaType.html, MediaType.svg, MediaType.dtbook].contains(
                            item.publicationMediaType
                        )
                    else { return nil }
                    return item
                }
                chapters = Chapters(ids: entries.map(\.id)) { i in
                    let item = entries[i]
                    guard case let .archive(path) = item.location else { throw Failure.invalidDocument(item.id) }
                    let data = try cache.read(item.id) { try book.resourceData(id: item.id) }
                    let root = try Element(PublicationXML(data: data, html: item.publicationMediaType == .html).root)
                    let title = root[child: .head]?[child: .title]?.text ?? root[child: .title]?.text ?? item.id
                    return Document(
                        id: item.id,
                        title: title,
                        path: path,
                        mediaType: item.publicationMediaType,
                        root: root
                    )
                }
            case let .fb2(book):
                metadata = book.metadata
                let entries = book.chapterIndex
                var used = Set(entries.compactMap(\.id))
                let ids = entries.enumerated().map { index, entry in
                    entry.id ?? EBOOK.allocateID("chapter-1-\(index + 1)", used: &used)
                }
                chapters = Chapters(ids: ids) { i in
                    let entry = entries[i]
                    return try book.readChapter(entry.index) { section in
                        Document(
                            id: ids[i],
                            title: entry.title ?? "Chapter \(i + 1)",
                            path: "section-\(i + 1).xml",
                            mediaType: .xml,
                            root: Element(section, standalone: true)
                        )
                    }
                }
            }
        }

        /// Primary reading order. Documents contain native markup, including FB2 section elements.
        public struct Chapters: AsyncSequence, Sendable {
            public typealias Element = EBOOK.Document
            public let ids: [String]
            public var count: Int { ids.count }
            private let indicesByID: [String: Int]

            fileprivate init(ids: [String], load: @escaping @Sendable (Int) throws -> Element) {
                self.ids = ids
                self.load = load
                indicesByID = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            }

            func index(of id: String) throws -> Int {
                guard let index = indicesByID[id] else { throw EBOOK.Failure.unknownDocument(id) }
                return index
            }

            fileprivate let load: @Sendable (Int) throws -> Element

            public func chapter(at index: Int) throws -> Element {
                guard (0..<count).contains(index) else { throw EBOOK.Failure.unknownDocument(String(index)) }
                return try load(index)
            }

            public struct AsyncIterator: AsyncIteratorProtocol {
                fileprivate let chapters: Chapters
                fileprivate var index = 0
                public mutating func next() async throws -> Element? {
                    guard index < chapters.count else { return nil }
                    try Task.checkCancellation()
                    let chapter = try chapters.chapter(at: index)
                    index += 1
                    return chapter
                }
            }

            public func makeAsyncIterator() -> AsyncIterator { AsyncIterator(chapters: self) }
        }

        public func resources(matching filter: ResourceFilter, in chapterID: String) throws -> [PublicationResource] {
            let items: [PublicationResource]
            switch source {
            case let .epub(book): items = try book.resources(matching: filter, in: chapterID)
            case let .fb2(book): items = try book.resources(matching: filter, in: chapterID)
            }
            return cached(items)
        }

        private func cached(_ items: [PublicationResource]) -> [PublicationResource] {
            items.map { item in
                // Inline IDs are scoped to one selection and can repeat in other chapters.
                if case .epub = source, item.path == nil { return item }
                return item.cached(in: cache)
            }
        }

        public func resources(matching filter: ResourceFilter) throws -> [PublicationResource] {
            let items: [PublicationResource]
            switch source {
            case let .epub(book): items = try book.resources(matching: filter)
            case let .fb2(book): items = book.resources(matching: filter)
            }
            return cached(items)
        }
    }
}
