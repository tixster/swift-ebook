public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension FB2 {
    public enum CreationError: Error, Equatable {
        case missingField(String)
        case unknownGenre(String)
        case invalidAuthor
        case emptySection
        case missingSectionContentAfterImage
        case invalidImageType(String)
        case emptyImage
        case invalidCreationDate
        case invalidMetadata(String)
        case unsupportedInlineMarkup(RichText.Inline.Kind)
        case invalidContentIdentifier(String)
        case duplicateContentIdentifier(String)
    }

    public struct Image: Equatable, Sendable {
        public let data: Data
        public let mediaType: String
        public var publicationMediaType: PublicationMediaType { .init(rawValue: mediaType) }
        public let alternativeText: String?

        public init(data: Data, mediaType: PublicationMediaType, alternativeText: String? = nil) {
            self.init(
                data: data,
                mediaType: mediaType.rawValue,
                alternativeText: alternativeText
            )
        }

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

        public init(id: String, mediaType: PublicationMediaType, data: Data) {
            self.init(
                id: id,
                mediaType: mediaType.rawValue,
                data: data
            )
        }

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

        public init(mediaType: PublicationMediaType, content: String) {
            self.init(
                mediaType: mediaType.rawValue,
                content: content
            )
        }

        public init(mediaType: String, content: String) {
            self.mediaType = mediaType
            self.content = content
        }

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
        public enum Block: Equatable, Sendable {
            case paragraph(String)
            case richParagraph([RichText], attributes: [String: String] = [:])
            case image(Image)
            case imageReference(ImageReference)
            case subtitle(TextBlock)
            case poem(Poem)
            case citation(Citation)
            case table(Table)
            case emptyLine
        }

        public enum Content: Sendable {
            case blocks([Block])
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

        public init(id: String? = nil, title: String? = nil, blocks: [Block]) {
            self.init(id: id, title: title, content: .blocks(blocks))
        }

        public init(id: String? = nil, title: String? = nil, content: Content) {
            self.init(id: id, title: title, content: content, formattedTitle: nil)
        }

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
                "stylesheet",
                attributes: ["type": sheet.mediaType],
                content: PublicationXML.escape(sheet.content)
            )
        }.joined()
        let metadata = try FB2MetadataMarkup.write(description, cover: cover, writer: &writer)
        let main = try writer.bodyContents(body)
        let explicitNotes = try notesBody.map { try writer.bodyContents($0) } ?? ""
        let automaticNotes = try writer.automaticNotes()
        if let notesBody, notesBody.sections.isEmpty && automaticNotes.isEmpty {
            throw CreationError.missingField("notesBody/sections")
        }
        let notes =
            notesBody == nil && automaticNotes.isEmpty
            ? ""
            : try RichTextXML.element(
                "body",
                attributes: ["name": "notes", "xml:lang": notesBody?.language].compactMapValues { $0 },
                content: explicitNotes + automaticNotes
            )
        let mainBody = try RichTextXML.element(
            "body",
            attributes: body.language.map { ["xml:lang": $0] } ?? [:],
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
