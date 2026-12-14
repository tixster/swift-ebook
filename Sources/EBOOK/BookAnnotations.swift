public import Foundation

/// A single-chapter selection in the same UTF-16 coordinates as search.
public struct BookTextRange: Codable, Equatable, Sendable {
    public var start: BookLocator
    public var length: Int
    public var quote: String
    public var prefix: String
    public var suffix: String

    public init(start: BookLocator, length: Int, quote: String, prefix: String = "", suffix: String = "") {
        self.start = start
        self.length = length
        self.quote = quote
        self.prefix = prefix
        self.suffix = suffix
    }
}

extension EBOOK.SearchResult {
    public var textRange: BookTextRange { .init(start: locator, length: range.length, quote: text) }
}

public struct BookBookmark: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var locator: BookLocator
    public var title: String

    public init(id: UUID = UUID(), locator: BookLocator, title: String) {
        self.id = id
        self.locator = locator
        self.title = title
    }
}

public struct BookHighlight: Codable, Equatable, Sendable, Identifiable {
    public enum Color: String, Codable, Sendable { case yellow, blue, green, pink, orange }
    public let id: UUID
    public var range: BookTextRange
    public var color: Color
    public var comment: String?

    public init(id: UUID = UUID(), range: BookTextRange, color: Color = .yellow, comment: String? = nil) {
        self.id = id
        self.range = range
        self.color = color
        self.comment = comment
    }
}

/// Store as a separate JSON file with JSONEncoder and JSONDecoder.
public struct BookAnnotations: Codable, Equatable, Sendable {
    public var publicationID: String
    public var bookmarks: [BookBookmark]
    public var highlights: [BookHighlight]

    public init(publicationID: String, bookmarks: [BookBookmark] = [], highlights: [BookHighlight] = []) {
        self.publicationID = publicationID
        self.bookmarks = bookmarks
        self.highlights = highlights
    }
}

extension EBOOK.Document {
    /// Capture neighboring text to distinguish repeated quotations after edits.
    public func textRange(_ range: NSRange) throws -> BookTextRange {
        let text = plainText()
        guard range.location >= 0, range.length > 0, range.location <= text.utf16.count,
            range.length <= text.utf16.count - range.location,
            let lower = String.Index(utf16Offset: range.location, in: text).samePosition(in: text),
            let upper = String.Index(utf16Offset: NSMaxRange(range), in: text).samePosition(in: text)
        else { throw EBOOK.Reader.LocationError.invalidOffset(range.location) }
        let selection = lower..<upper
        return .init(
            start: .init(chapterID: id, textOffset: range.location),
            length: range.length,
            quote: String(text[selection]),
            prefix: String(text[..<selection.lowerBound].suffix(32)),
            suffix: String(text[selection.upperBound...].prefix(32))
        )
    }

    /// Re-anchor an unchanged quotation. Ambiguous matches are deliberately left unresolved.
    public func restoring(_ selection: BookTextRange) -> BookTextRange? {
        guard !selection.quote.isEmpty else { return nil }
        let text = plainText()
        var cursor = text.startIndex
        var best: Range<String.Index>?
        var score = -1
        while let hit = text.range(of: selection.quote, range: cursor..<text.endIndex) {
            let left = zip(text[..<hit.lowerBound].reversed(), selection.prefix.reversed()).prefix(while: ==).count
            let right = zip(text[hit.upperBound...], selection.suffix).prefix(while: ==).count
            if left + right > score {
                best = hit
                score = left + right
            } else if left + right == score {
                best = nil
            }
            cursor = text.index(after: hit.lowerBound)
        }
        guard let best else { return nil }
        return try? textRange(NSRange(best, in: text))
    }
}
