public import EBOOKCore

public import Foundation

extension EBOOK {
    /// Collects chapters, illustrations and metadata into an editable book.
    public final class Builder {
        private var book: EBOOK

        public init(metadata: PublicationMetadata) {
            book = EBOOK(metadata: metadata)
        }

        public convenience init(
            title: String,
            authors: [String] = [],
            language: LanguageTag,
            identifier: PublicationIdentifier? = nil
        ) {
            self.init(
                title: title,
                authors: authors,
                language: language.rawValue,
                identifier: identifier?.rawValue
            )
        }

        public convenience init(
            title: String,
            authors: [String] = [],
            language: String? = nil,
            identifier: String? = nil
        ) {
            self.init(metadata: .init(title: title, authors: authors, language: language, identifier: identifier))
        }

        public convenience init(title: String, authors: [String] = [], identifier: PublicationIdentifier) {
            self.init(metadata: .init(title: title, authors: authors, identifier: identifier))
        }

        public init(editing book: EBOOK) {
            self.book = book
        }

        @discardableResult
        public func addChapter(_ chapter: Document) throws -> Self {
            book = try book.addingChapter(chapter)
            return self
        }

        @discardableResult
        public func addChapter(
            id: String,
            title: String,
            path: String? = nil,
            language: String? = nil,
            readingOrder: ReadingOrder = .linear,
            content: [Node] = []
        ) throws -> Self {
            book = try book.addingChapter(
                id: id,
                title: title,
                path: path,
                language: language,
                readingOrder: readingOrder,
                content: content
            )
            return self
        }

        @discardableResult
        public func editChapter(id: String, _ changes: (inout Document) throws -> Void) throws -> Self {
            book = try book.editingChapter(id: id, changes)
            return self
        }

        @discardableResult
        public func editElement(
            id elementID: String,
            in chapterID: String,
            _ changes: (inout Element) throws -> Void
        ) throws -> Self {
            book = try book.editingElement(id: elementID, in: chapterID, changes)
            return self
        }

        @discardableResult
        public func addIllustration(
            id: String,
            data: Data,
            mediaType: MediaType,
            path: String? = nil,
            to chapterID: String,
            inElement elementID: String? = nil,
            alternativeText: String = ""
        ) throws -> Self {
            book = try book.addingIllustration(
                id: id,
                data: data,
                mediaType: mediaType,
                path: path,
                to: chapterID,
                inElement: elementID,
                alternativeText: alternativeText
            )
            return self
        }

        @discardableResult
        public func replaceIllustration(id: String, with data: Data) throws -> Self {
            book = try book.replacingIllustration(id: id, with: data)
            return self
        }

        @discardableResult
        public func editMetadata(_ changes: (inout PublicationMetadata) throws -> Void) rethrows -> Self {
            book = try book.editingMetadata(changes)
            return self
        }

        @discardableResult
        public func setCover(resourceID: String?) throws -> Self {
            book = try book.settingCover(resourceID: resourceID)
            return self
        }

        /// Returns a snapshot. Each output format applies its own validation on export.
        public func build() -> EBOOK { book }
    }
}
