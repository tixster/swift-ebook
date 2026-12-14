public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension FB2 {
    /// Errors reported when creating or packaging a publication.
    public enum CreationError: Error, Equatable {
        /// A required field was omitted or left empty.
        case missingField(String)
        /// The genre code is not in the supported FictionBook vocabulary.
        case unknownGenre(String)
        /// The author information does not meet FictionBook requirements.
        case invalidAuthor
        /// The section does not contain any content.
        case emptySection
        /// The section ends after its leading image without content.
        case missingSectionContentAfterImage
        /// The supplied media type is unsupported for an embedded image.
        case invalidImageType(String)
        /// The image contains no data.
        case emptyImage
        /// The creation date cannot be formatted for the publication.
        case invalidCreationDate
        /// A metadata entry is invalid or cannot be serialized.
        case invalidMetadata(String)
        /// The inline markup cannot be represented in FictionBook.
        case unsupportedInlineMarkup(RichText.Inline.Kind)
        /// The content identifier is invalid for the document.
        case invalidContentIdentifier(String)
        /// More than one item uses the same content identifier.
        case duplicateContentIdentifier(String)
    }

    public struct Image: Equatable, Sendable {
        public let data: Data
        public let mediaType: String
        public var publicationMediaType: PublicationMediaType { .init(rawValue: mediaType) }
        public let alternativeText: String?

        /// Creates a `Image` value.
        ///
        /// - Parameters:
        ///   - data: Bytes of the publication or resource being read or stored.
        ///   - mediaType: MIME type of the content or resource.
        ///   - alternativeText: Text to use as an accessible alternative to the image.
        public init(data: Data, mediaType: PublicationMediaType, alternativeText: String? = nil) {
            self.init(
                data: data,
                mediaType: mediaType.rawValue,
                alternativeText: alternativeText
            )
        }

        /// Creates a `Image` value.
        ///
        /// - Parameters:
        ///   - data: Bytes of the publication or resource being read or stored.
        ///   - mediaType: MIME type of the content or resource.
        ///   - alternativeText: Text to use as an accessible alternative to the image.
        public init(data: Data, mediaType: String, alternativeText: String? = nil) {
            self.data = data
            self.mediaType = mediaType
            self.alternativeText = alternativeText
        }
    }

    public struct Attachment: Equatable, Sendable {
        public let id: String
        public let mediaType: String
        public var publicationMediaType: PublicationMediaType { .init(rawValue: mediaType) }
        public let data: Data

        /// Creates a `Attachment` value.
        ///
        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - mediaType: MIME type of the content or resource.
        ///   - data: Bytes of the publication or resource being read or stored.
        public init(id: String, mediaType: PublicationMediaType, data: Data) {
            self.init(
                id: id,
                mediaType: mediaType.rawValue,
                data: data
            )
        }

        /// Creates a `Attachment` value.
        ///
        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - mediaType: MIME type of the content or resource.
        ///   - data: Bytes of the publication or resource being read or stored.
        public init(id: String, mediaType: String, data: Data) {
            self.id = id
            self.mediaType = mediaType
            self.data = data
        }
    }

    public struct Stylesheet: Equatable, Sendable {
        public let mediaType: String
        public var publicationMediaType: PublicationMediaType { .init(rawValue: mediaType) }
        public let content: String

        /// Creates a `Stylesheet` value.
        ///
        /// - Parameters:
        ///   - mediaType: MIME type of the content or resource.
        ///   - content: Content to store, in document order when supplied as an array.
        public init(mediaType: PublicationMediaType, content: String) {
            self.init(
                mediaType: mediaType.rawValue,
                content: content
            )
        }

        /// Creates a `Stylesheet` value.
        ///
        /// - Parameters:
        ///   - mediaType: MIME type of the content or resource.
        ///   - content: Content to store, in document order when supplied as an array.
        public init(mediaType: String, content: String) {
            self.mediaType = mediaType
            self.content = content
        }

        /// - Parameters:
        ///   - content: Content to store, in document order when supplied as an array.
        public static func css(_ content: String) -> Self {
            Self(mediaType: MediaType.css, content: content)
        }
    }

    public struct Body: Sendable {
        public var sections: [Section]
        public var title: BlockTitle?
        public var language: String?
        public var epigraphs: [Epigraph]
        public var leadingImage: ImageReference?

        /// Creates a `Body` value.
        ///
        /// - Parameters:
        ///   - sections: Top-level sections in body order.
        ///   - title: Title of the publication or content item.
        ///   - language: Language tag for the publication or content.
        ///   - epigraphs: Epigraphs that precede the content.
        ///   - leadingImage: Image displayed before the body or section content.
        public init(
            sections: [Section],
            title: BlockTitle? = nil,
            language: String? = nil,
            epigraphs: [Epigraph] = [],
            leadingImage: ImageReference? = nil
        ) {
            self.sections = sections
            self.title = title
            self.language = language
            self.epigraphs = epigraphs
            self.leadingImage = leadingImage
        }
    }

    public struct Section: Sendable {
        /// A block of content supported by `FB2.Section`.
        public enum Block: Equatable, Sendable {
            /// A paragraph of content.
            case paragraph(String)
            /// A paragraph with structured inline content and XML attributes.
            case richParagraph([RichText], attributes: [String: String] = [:])
            /// An image in the content.
            case image(Image)
            /// A reference to an image resource.
            case imageReference(ImageReference)
            /// A subtitle within the surrounding content.
            case subtitle(TextBlock)
            /// A poem in the surrounding content.
            case poem(Poem)
            /// A quoted passage in the surrounding content.
            case citation(Citation)
            /// A table in the surrounding content.
            case table(Table)
            /// An explicit blank line.
            case emptyLine
        }

        /// Content that can be stored in `FB2.Section`.
        public enum Content: Sendable {
            /// A section containing content blocks.
            case blocks([Block])
            /// A section containing child sections.
            case sections([Section])
        }

        public let id: String?
        public let title: String?
        public let content: Content
        /// Takes precedence over the plain title when both are supplied.
        public let formattedTitle: BlockTitle?
        public let language: String?
        public let epigraphs: [Epigraph]
        public let leadingImage: ImageReference?
        public let annotation: Annotation?

        /// The section's link within the same FB2 document, if it has an XML ID.
        public var href: String? { id.map(fragmentHref) }

        /// Creates a `Section` value.
        ///
        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - title: Title of the publication or content item.
        ///   - blocks: Content blocks in reading order.
        public init(id: String? = nil, title: String? = nil, blocks: [Block]) {
            self.init(id: id, title: title, content: .blocks(blocks))
        }

        /// Creates a `Section` value.
        ///
        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - title: Title of the publication or content item.
        ///   - content: Content to store, in document order when supplied as an array.
        public init(id: String? = nil, title: String? = nil, content: Content) {
            self.init(id: id, title: title, content: content, formattedTitle: nil)
        }

        /// Creates a `Section` value.
        ///
        /// - Parameters:
        ///   - id: Identifier used to address this item.
        ///   - title: Title of the publication or content item.
        ///   - content: Content to store, in document order when supplied as an array.
        ///   - formattedTitle: Structured title of the section.
        ///   - language: Language tag for the publication or content.
        ///   - epigraphs: Epigraphs that precede the content.
        ///   - leadingImage: Image displayed before the body or section content.
        ///   - annotation: Descriptive text attached to the book or section.
        public init(
            id: String? = nil,
            title: String? = nil,
            content: Content,
            formattedTitle: BlockTitle? = nil,
            language: String? = nil,
            epigraphs: [Epigraph] = [],
            leadingImage: ImageReference? = nil,
            annotation: Annotation? = nil
        ) {
            self.id = id
            self.title = title
            self.content = content
            self.formattedTitle = formattedTitle
            self.language = language
            self.epigraphs = epigraphs
            self.leadingImage = leadingImage
            self.annotation = annotation
        }
    }

    /// Creates a FictionBook with a main body, optional cover, and embedded illustrations.
    /// Genre values come from the FictionBook genre vocabulary.
    ///
    /// - Parameters:
    ///   - title: Title of the publication or content item.
    ///   - language: Language tag for the publication or content.
    ///   - authors: Publication or section authors in display order.
    ///   - sections: Top-level sections in body order.
    ///   - notes: Sections to include in the notes body.
    ///   - cover: Cover image to embed, or nil to omit it.
    ///   - genres: FictionBook genre classifications.
    ///   - identifier: Publication identifier to store in the package or document metadata.
    ///   - createdAt: Date to record when creating the FictionBook document.
    ///   - translators: Translators in display order.
    ///   - illustrators: Names of the illustrators.
    ///   - series: Series memberships and positions.
    public init(
        title: String,
        language: LanguageTag,
        authors: [Author],
        sections: [Section],
        notes: [Section] = [],
        cover: Image? = nil,
        genres: [String] = ["unrecognised"],
        identifier: PublicationIdentifier = .custom(UUID().uuidString),
        createdAt: Date = .now,
        translators: [Author] = [],
        illustrators: [String] = [],
        series: [Series] = []
    ) throws {
        try self.init(
            title: title,
            language: language.rawValue,
            authors: authors,
            sections: sections,
            notes: notes,
            cover: cover,
            genres: genres,
            identifier: identifier.rawValue,
            createdAt: createdAt,
            translators: translators,
            illustrators: illustrators,
            series: series
        )
    }

    /// Creates a `FB2` value.
    ///
    /// - Parameters:
    ///   - title: Title of the publication or content item.
    ///   - language: Language tag for the publication or content.
    ///   - authors: Publication or section authors in display order.
    ///   - sections: Top-level sections in body order.
    ///   - notes: Sections to include in the notes body.
    ///   - cover: Cover image to embed, or nil to omit it.
    ///   - genres: FictionBook genre classifications.
    ///   - identifier: Publication identifier to store in the package or document metadata.
    ///   - createdAt: Date to record when creating the FictionBook document.
    ///   - translators: Translators in display order.
    ///   - illustrators: Names of the illustrators.
    ///   - series: Series memberships and positions.
    public init(
        title: String,
        language: String,
        authors: [Author],
        sections: [Section],
        notes: [Section] = [],
        cover: Image? = nil,
        genres: [String] = ["unrecognised"],
        identifier: String = UUID().uuidString,
        createdAt: Date = .now,
        translators: [Author] = [],
        illustrators: [String] = [],
        series: [Series] = []
    ) throws {
        for (name, value) in [("title", title), ("language", language), ("identifier", identifier)] {
            guard value.contains(where: { !$0.isWhitespace }) else { throw CreationError.missingField(name) }
        }
        guard !authors.isEmpty else { throw CreationError.missingField("authors") }
        guard !genres.isEmpty else { throw CreationError.missingField("genres") }
        guard !sections.isEmpty else { throw CreationError.missingField("sections") }
        guard createdAt.timeIntervalSinceReferenceDate.isFinite else { throw CreationError.invalidCreationDate }
        let description = Self.creationDescription(
            title: title, language: language, authors: authors, genres: genres,
            identifier: identifier, createdAt: createdAt, translators: translators,
            illustrators: illustrators, series: series
        )
        try self.init(description: description, sections: sections, notes: notes, cover: cover)
    }

    static func creationDescription(
        title: String,
        language: String,
        authors: [Author],
        genres: [String] = ["unrecognised"],
        identifier: String,
        createdAt: Date,
        translators: [Author] = [],
        illustrators: [String] = [],
        series: [Series] = []
    ) -> Description {
        let date = createdAt.formatted(Date.ISO8601FormatStyle().year().month().day())
        return Description(
            titleInfo: .init(
                title: .init(title),
                language: language,
                authors: authors,
                genres: genres.map { Genre($0) },
                translators: translators,
                series: series
            ),
            documentInfo: .init(authors: authors, date: .init(date, value: date), identifier: identifier),
            customInfo: illustrators.map { .illustrator($0) }
        )
    }

    /// Creates an FB2 from the format's complete description and authored sections.
    ///
    /// - Parameters:
    ///   - description: FictionBook description containing bibliographic and document metadata.
    ///   - sections: Top-level sections in body order.
    ///   - notes: Sections to include in the notes body.
    ///   - cover: Cover image to embed, or nil to omit it.
    public init(
        description: Description,
        sections: [Section],
        notes: [Section] = [],
        cover: Image? = nil
    ) throws {
        try self.init(
            description: description,
            body: Body(sections: sections),
            notesBody: notes.isEmpty ? nil : Body(sections: notes),
            cover: cover
        )
    }

    /// Creates an FB2 with native body structure, stylesheets and embedded resources.
    ///
    /// - Parameters:
    ///   - description: FictionBook description containing bibliographic and document metadata.
    ///   - body: Main body of the FictionBook document.
    ///   - notesBody: Optional body containing notes.
    ///   - cover: Cover image to embed, or nil to omit it.
    ///   - stylesheets: Stylesheets to attach or link to the generated content.
    ///   - attachments: Binary attachments to embed in the book.
    public init(
        description: Description,
        body: Body,
        notesBody: Body? = nil,
        cover: Image? = nil,
        stylesheets: [Stylesheet] = [],
        attachments: [Attachment] = []
    ) throws {
        guard !body.sections.isEmpty else { throw CreationError.missingField("sections") }
        var writer = FB2ContentWriter(
            bodies: [body, notesBody].compactMap { $0 },
            description: description,
            attachments: attachments
        )
        for attachment in attachments { try writer.attachment(attachment) }
        let styles = try stylesheets.map { sheet in
            try RichTextXML.element(
                .stylesheet,
                attributes: ["type": sheet.mediaType],
                content: PublicationXML.escape(sheet.content)
            )
        }.joined()
        let metadata = try FB2MetadataMarkup.write(description, cover: cover, writer: &writer)
        let main = try writer.bodyContents(body)
        let explicitNotes = try notesBody.map { try writer.bodyContents($0) } ?? ""
        let automaticNotes = try writer.automaticNotes()
        let endnotes = try writer.automaticNotes(kind: .endnote)
        var sections = explicitNotes + automaticNotes
        if !endnotes.isEmpty {
            let first = sections.isEmpty ? "<empty-line/>" : sections
            sections = "<section>\(first)</section><section>\(endnotes)</section>"
        }
        if let notesBody, notesBody.sections.isEmpty && sections.isEmpty {
            throw CreationError.missingField("notesBody/sections")
        }
        let notes =
            notesBody == nil && sections.isEmpty
            ? ""
            : try RichTextXML.element(
                .body,
                attributes: ["name": "notes", MarkupAttribute.xmlLang.rawValue: notesBody?.language].compactMapValues { $0 },
                content: sections
            )
        let mainBody = try RichTextXML.element(
            .body,
            attributes: body.language.map { [MarkupAttribute.xmlLang.rawValue: $0] } ?? [:],
            content: main
        )
        let xml = """
            <?xml version="1.0" encoding="UTF-8"?>
            <FictionBook xmlns="\(XMLNamespace.fictionBook)" xmlns:xlink="\(XMLNamespace.xlink)">
            \(styles)
            \(metadata)
            \(mainBody)
            \(notes)
            \(writer.binaries.joined())
            </FictionBook>
            """
        try self.init(xmlData: Data(xml.utf8), mode: .strict)
    }

}
