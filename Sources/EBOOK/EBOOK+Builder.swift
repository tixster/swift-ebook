public import EBOOKCore

public import Foundation

extension EBOOK {
    /// Collects chapters, illustrations and metadata into an editable book.
    public final class Builder {
        private var book: EBOOK

        /// Creates a `Builder` value.
        ///
        /// - Parameters:
        ///   - metadata: Bibliographic or package metadata to store.
        public init(metadata: PublicationMetadata) {
            book = EBOOK(metadata: metadata)
        }

        /// Creates a `Builder` value.
        ///
        /// - Parameters:
        ///   - title: Title of the publication or content item.
        ///   - authors: Publication or section authors in display order.
        ///   - language: Language tag for the publication or content.
        ///   - identifier: Publication identifier to store in the package or document metadata.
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

        /// Creates a `Builder` value.
        ///
        /// - Parameters:
        ///   - title: Title of the publication or content item.
        ///   - authors: Publication or section authors in display order.
        ///   - language: Language tag for the publication or content.
        ///   - identifier: Publication identifier to store in the package or document metadata.
        public convenience init(
            title: String,
            authors: [String] = [],
            language: String? = nil,
            identifier: String? = nil
        ) {
            self.init(metadata: .init(title: title, authors: authors, language: language, identifier: identifier))
        }

        /// Creates a `Builder` value.
        ///
        /// - Parameters:
        ///   - title: Title of the publication or content item.
        ///   - authors: Publication or section authors in display order.
        ///   - identifier: Publication identifier to store in the package or document metadata.
        public convenience init(title: String, authors: [String] = [], identifier: PublicationIdentifier) {
            self.init(metadata: .init(title: title, authors: authors, identifier: identifier))
        }

        /// Creates a `Builder` value.
        ///
        /// - Parameters:
        ///   - book: Publication to import or edit.
        public init(editing book: EBOOK) {
            self.book = book
        }

        /// - Parameters:
        ///   - chapter: Chapter to append to the book.
        @discardableResult
        public func addChapter(_ chapter: Document) throws -> Self {
            book = try book.addingChapter(chapter)
            return self
        }

        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - title: Title of the publication or content item.
        ///   - path: File or resource path, relative to the publication root where applicable.
        ///   - language: Language tag for the publication or content.
        ///   - readingOrder: Order or linearity of content in the publication.
        ///   - content: Content to store, in document order when supplied as an array.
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

        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - changes: Closure that updates the selected value.
        @discardableResult
        public func editChapter(id: String, _ changes: (inout Document) throws -> Void) throws -> Self {
            book = try book.editingChapter(id: id, changes)
            return self
        }

        /// - Parameters:
        ///   - elementID: ID of the element in the selected document.
        ///   - chapterID: ID of the chapter containing the target.
        ///   - changes: Closure that updates the selected value.
        @discardableResult
        public func editElement(
            id elementID: String,
            in chapterID: String,
            _ changes: (inout Element) throws -> Void
        ) throws -> Self {
            book = try book.editingElement(id: elementID, in: chapterID, changes)
            return self
        }

        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - data: Bytes of the publication or resource being read or stored.
        ///   - mediaType: MIME type of the content or resource.
        ///   - path: File or resource path, relative to the publication root where applicable.
        ///   - chapterID: ID of the chapter containing the target.
        ///   - elementID: ID of the element in the selected document.
        ///   - alternativeText: Text to use as an accessible alternative to the image.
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

        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - data: Bytes of the publication or resource being read or stored.
        @discardableResult
        public func replaceIllustration(id: String, with data: Data) throws -> Self {
            book = try book.replacingIllustration(id: id, with: data)
            return self
        }

        /// - Parameters:
        ///   - changes: Closure that updates the selected value.
        @discardableResult
        public func editMetadata(_ changes: (inout PublicationMetadata) throws -> Void) rethrows -> Self {
            book = try book.editingMetadata(changes)
            return self
        }

        /// - Parameters:
        ///   - resourceID: Manifest or resource ID used to find the target.
        @discardableResult
        public func setCover(resourceID: String?) throws -> Self {
            book = try book.settingCover(resourceID: resourceID)
            return self
        }

        /// Returns a snapshot. Each output format applies its own validation on export.
        public func build() -> EBOOK { book }
    }
}
