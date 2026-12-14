import EBOOKCore
public import Foundation

extension EBOOK {
    public struct SearchOptions: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let caseInsensitive = Self(rawValue: 1)
        public static let wholeWords = Self(rawValue: 2)
        public static let diacriticInsensitive = Self(rawValue: 4)
        public static let regularExpression = Self(rawValue: 8)
        public static let includingSupplementary = Self(rawValue: 16)
    }

    public struct SearchResult: Sendable, Equatable {
        public let chapterID: String
        public let chapterTitle: String
        /// UTF-16 range in the chapter's plainText().
        public let range: NSRange
        public let text: String
        public let context: String
    }

    public enum SearchError: Error, Equatable {
        case emptyQuery
        case structuralBoundary(chapterID: String)
    }

    /// Searches linear chapters in order, or one explicitly selected document.
    public func search(
        _ query: String,
        in chapterID: String? = nil,
        options: SearchOptions = [],
        contextLength: Int = 40
    ) throws -> [SearchResult] {
        let pattern = try TextPattern(query, options)
        return try selectedDocuments(chapterID, options).flatMap {
            documents[$0].matches(pattern, contextLength: contextLength)
        }
    }

    /// Replaces nonempty matches with literal text. A cross-inline replacement inherits the first run's markup.
    /// Matches spanning structural line or cell breaks throw to avoid merging unrelated blocks.
    public func replacingText(
        _ query: String,
        with replacement: String,
        in chapterID: String? = nil,
        options: SearchOptions = []
    ) throws -> Self {
        let pattern = try TextPattern(query, options)
        var copy = self
        for index in try selectedDocuments(chapterID, options) {
            copy.documents[index] = try documents[index].replacing(pattern, with: replacement)
        }
        return copy
    }

    private func selectedDocuments(_ id: String?, _ options: SearchOptions) throws -> [Int] {
        if let id {
            guard let index = documents.firstIndex(where: { $0.id.utf8.elementsEqual(id.utf8) }) else {
                throw Failure.unknownDocument(id)
            }
            return [index]
        }
        return documents.indices.filter {
            options.contains(.includingSupplementary) || documents[$0].readingOrder == .linear
        }
    }
}

private struct TextPattern {
    let regex: NSRegularExpression
    let fold: Bool

    init(_ query: String, _ options: EBOOK.SearchOptions) throws {
        guard !query.isEmpty else { throw EBOOK.SearchError.emptyQuery }
        fold = options.contains(.diacriticInsensitive)
        let needle = fold ? query.folding(options: .diacriticInsensitive, locale: nil) : query
        guard !needle.isEmpty else { throw EBOOK.SearchError.emptyQuery }
        var pattern = options.contains(.regularExpression) ? needle : NSRegularExpression.escapedPattern(for: needle)
        if options.contains(.wholeWords) {
            pattern = #"(?<![\p{L}\p{M}\p{N}_])(?:"# + pattern + #")(?![\p{L}\p{M}\p{N}_])"#
        }
        regex = try NSRegularExpression(
            pattern: pattern,
            options: options.contains(.caseInsensitive) ? .caseInsensitive : []
        )
    }

    func ranges(in text: String) -> [NSRange] {
        var subject = text
        var offsets: [Int] = []
        if fold {
            subject = ""
            offsets = [0]
            var original = 0
            for character in text {
                let part = String(character).folding(options: .diacriticInsensitive, locale: nil)
                subject += part
                original += character.utf16.count
                offsets += repeatElement(original, count: part.utf16.count)
            }
        }
        return regex.matches(in: subject, range: NSRange(location: 0, length: subject.utf16.count)).compactMap {
            match in
            var range = match.range
            guard range.length > 0 else { return nil }
            if fold {
                let start = offsets[range.location]
                range = NSRange(location: start, length: offsets[range.upperBound] - start)
            }
            guard range.length > 0, Range(range, in: text) != nil else { return nil }
            return range
        }
    }
}

extension EBOOK.Document {
    public func search(
        _ query: String,
        options: EBOOK.SearchOptions = [],
        contextLength: Int = 40
    ) throws -> [EBOOK.SearchResult] {
        try matches(TextPattern(query, options), contextLength: contextLength)
    }

    public func replacingText(
        _ query: String,
        with replacement: String,
        options: EBOOK.SearchOptions = []
    ) throws -> Self {
        try replacing(TextPattern(query, options), with: replacement)
    }

    fileprivate func matches(_ pattern: TextPattern, contextLength: Int) -> [EBOOK.SearchResult] {
        let text = plainText()
        let radius = max(0, contextLength)
        return pattern.ranges(in: text).compactMap { range in
            guard let indices = Range(range, in: text) else { return nil }
            let start = text.index(indices.lowerBound, offsetBy: -radius, limitedBy: text.startIndex) ?? text.startIndex
            let end = text.index(indices.upperBound, offsetBy: radius, limitedBy: text.endIndex) ?? text.endIndex
            return .init(
                chapterID: id,
                chapterTitle: title,
                range: range,
                text: String(text[indices]),
                context: String(text[start..<end])
            )
        }
    }

    fileprivate func replacing(_ pattern: TextPattern, with replacement: String) throws -> Self {
        let projection = DocumentText(root, tracking: true)
        var edits: [[Int]: [(NSRange, String)]] = [:]
        var cursor = 0
        for range in pattern.ranges(in: projection.value) {
            var covered = range.location
            var first = true
            while cursor < projection.segments.count && projection.segments[cursor].output.upperBound <= range.location
            { cursor += 1 }
            for segment in projection.segments[cursor...] {
                if segment.output.location >= range.upperBound { break }
                guard let overlap = range.intersection(segment.output), overlap.length > 0 else { continue }
                if overlap.location > covered { throw EBOOK.SearchError.structuralBoundary(chapterID: id) }
                covered = max(covered, overlap.upperBound)
                let local = NSRange(
                    location: segment.source.location + overlap.location - segment.output.location,
                    length: segment.output.length == segment.source.length ? overlap.length : segment.source.length
                )
                edits[segment.path, default: []].append((local, first ? replacement : ""))
                first = false
            }
            guard covered == range.upperBound else { throw EBOOK.SearchError.structuralBoundary(chapterID: id) }
        }
        guard !edits.isEmpty else { return self }
        var path: [Int] = []
        func revised(_ text: String) -> String {
            guard let changes = edits[path] else { return text }
            let source = text as NSString
            var end = 0
            var result = ""
            for (range, replacement) in changes {
                result += source.substring(with: NSRange(location: end, length: range.location - end)) + replacement
                end = range.upperBound
            }
            return result + source.substring(from: end)
        }
        func edit(_ element: inout EBOOK.Element) {
            if let alt = element.attributes[.alt], edits[path] != nil { element.attributes[.alt] = revised(alt) }
            for index in element.children.indices {
                path.append(index)
                switch element.children[index] {
                case let .text(value): if edits[path] != nil { element.children[index] = .text(revised(value)) }
                case var .element(child):
                    edit(&child)
                    element.children[index] = .element(child)
                case .comment, .processingInstruction: break
                }
                path.removeLast()
            }
        }
        var copy = self
        edit(&copy.root)
        return copy
    }
}

extension EBOOK.SearchResult {
    /// Use with a reader of the same edition and text projection.
    public var locator: BookLocator { BookLocator(chapterID: chapterID, textOffset: range.location) }
}

extension EBOOK.Reader {
    /// Searches primary chapters on demand. Supplementary documents are outside Reader's reading order.
    public func search(
        _ query: String,
        options: EBOOK.SearchOptions = [],
        contextLength: Int = 40,
        limit: Int = .max
    ) -> SearchResults {
        SearchResults(chapters: chapters, query: query, options: options, contextLength: contextLength, limit: limit)
    }

    /// Buffers matches for at most one chapter. Invalid queries throw on the first request.
    public struct SearchResults: AsyncSequence, Sendable {
        public typealias Element = EBOOK.SearchResult
        fileprivate let chapters: Chapters
        fileprivate let query: String
        fileprivate let options: EBOOK.SearchOptions
        fileprivate let contextLength: Int
        fileprivate let limit: Int

        public func makeAsyncIterator() -> AsyncIterator {
            AsyncIterator(search: self, remaining: limit)
        }

        public struct AsyncIterator: AsyncIteratorProtocol {
            fileprivate let search: SearchResults
            fileprivate var remaining: Int
            fileprivate var pattern: TextPattern?
            fileprivate var index = 0
            fileprivate var pending: ArraySlice<Element> = []

            public mutating func next() async throws -> Element? {
                guard remaining > 0 else { return nil }
                try Task.checkCancellation()
                let pattern = try self.pattern ?? TextPattern(search.query, search.options)
                self.pattern = pattern
                while pending.isEmpty {
                    guard index < search.chapters.count else { return nil }
                    let chapter = try search.chapters.chapter(at: index)
                    index += 1
                    pending = chapter.matches(pattern, contextLength: search.contextLength)[...]
                    try Task.checkCancellation()
                }
                remaining -= 1
                return pending.popFirst()
            }
        }
    }
}
