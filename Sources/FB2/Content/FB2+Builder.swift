public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension FB2 {
    /// Collects the content and optional metadata for a new FictionBook.
    public final class Builder {
        public var description: Description
        public var body = Body(sections: [])
        public var notesBody: Body?
        public var cover: Image?
        public var stylesheets: [Stylesheet] = []
        public var attachments: [Attachment] = []

        /// Creates a `Builder` value.
        ///
        /// - Parameters:
        ///   - title: Title of the publication or content item.
        ///   - language: Language tag for the publication or content.
        ///   - authors: Publication or section authors in display order.
        ///   - identifier: Publication identifier to store in the package or document metadata.
        public convenience init(
            title: String,
            language: LanguageTag,
            authors: [Author],
            identifier: PublicationIdentifier = .custom(UUID().uuidString)
        ) {
            self.init(
                title: title,
                language: language.rawValue,
                authors: authors,
                identifier: identifier.rawValue
            )
        }

        /// Creates a `Builder` value.
        ///
        /// - Parameters:
        ///   - title: Title of the publication or content item.
        ///   - language: Language tag for the publication or content.
        ///   - authors: Publication or section authors in display order.
        ///   - identifier: Publication identifier to store in the package or document metadata.
        public init(title: String, language: String, authors: [Author], identifier: String = UUID().uuidString) {
            description = FB2.creationDescription(
                title: title,
                language: language,
                authors: authors,
                identifier: identifier,
                createdAt: .now
            )
        }

        /// Creates a `Builder` value.
        ///
        /// - Parameters:
        ///   - description: FictionBook description containing bibliographic and document metadata.
        public init(description: Description) {
            self.description = description
        }

        /// - Parameters:
        ///   - changes: Closure that updates the selected value.
        @discardableResult
        public func editMetadata(_ changes: (inout Description) throws -> Void) rethrows -> Self {
            var value = description
            try changes(&value)
            description = value
            return self
        }

        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - title: Title of the publication or content item.
        ///   - blocks: Content blocks in reading order.
        @discardableResult
        public func addSection(id: String? = nil, title: String? = nil, blocks: [Section.Block]) -> Self {
            addSection(.init(id: id, title: title, blocks: blocks))
        }

        /// - Parameters:
        ///   - section: FictionBook section to add or location of the containing section.
        @discardableResult
        public func addSection(_ section: Section) -> Self {
            body.sections.append(section)
            return self
        }

        /// - Parameters:
        ///   - section: FictionBook section to add or location of the containing section.
        @discardableResult
        public func addNote(_ section: Section) -> Self {
            if notesBody == nil { notesBody = Body(sections: []) }
            notesBody?.sections.append(section)
            return self
        }

        /// - Parameters:
        ///   - image: Image element or image value to use.
        @discardableResult
        public func setCover(_ image: Image?) -> Self {
            cover = image
            return self
        }

        /// - Parameters:
        ///   - stylesheet: Stylesheet to embed in the FictionBook document.
        @discardableResult
        public func addStylesheet(_ stylesheet: Stylesheet) -> Self {
            stylesheets.append(stylesheet)
            return self
        }

        /// - Parameters:
        ///   - attachment: Binary attachment to embed.
        @discardableResult
        public func addAttachment(_ attachment: Attachment) -> Self {
            attachments.append(attachment)
            return self
        }

        public func build() throws -> FB2 {
            try FB2(
                description: description,
                body: body,
                notesBody: notesBody,
                cover: cover,
                stylesheets: stylesheets,
                attachments: attachments
            )
        }
    }
}
