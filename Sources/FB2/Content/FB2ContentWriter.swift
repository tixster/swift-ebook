import EBOOKCore

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

struct FB2ContentWriter {
    var binaries: [String] = []
    private(set) var identifiers: Set<String> = []
    private var notes: NoteRegistry
    private let createsNotes: Bool

    init(
        bodies: [FB2.Body],
        description: FB2.Description,
        attachments: [FB2.Attachment],
        reservedIDs: Set<String> = []
    ) {
        var reserved = FB2ContentIdentifiers()
        for body in bodies { reserved.visit(body) }
        for annotation in [
            description.titleInfo?.annotation, description.sourceTitleInfo?.annotation,
            description.documentInfo?.history,
        ] {
            reserved.visit(annotation)
        }
        self.notes = NoteRegistry(reserving: reserved.ids.union(attachments.map(\.id)).union(reservedIDs))
        self.createsNotes = true
    }

    init() {
        self.notes = NoteRegistry()
        self.createsNotes = false
    }

    mutating func bodyContents(_ body: FB2.Body) throws -> String {
        var content = try body.leadingImage.map { try imageReference($0) } ?? ""
        content += try body.title.map { try title($0) } ?? ""
        content += try body.epigraphs.map { try epigraph($0) }.joined()
        return try content + body.sections.map { try section($0) }.joined()
    }

    mutating func section(_ section: FB2.Section) throws -> String {
        let attributes = [MarkupAttribute.id.rawValue: section.id, MarkupAttribute.xmlLang.rawValue: section.language].compactMapValues { $0 }
        try registerIdentifier(section.id)
        var heading =
            try section.formattedTitle.map { try title($0) }
            ?? section.title.map { "<title><p>\(PublicationXML.escape($0))</p></title>" } ?? ""
        heading += try section.epigraphs.map { try epigraph($0) }.joined()
        var leadingImage = section.leadingImage
        let content: String
        switch section.content {
        case let .blocks(blocks):
            guard !blocks.isEmpty else { throw FB2.CreationError.emptySection }
            var textBlocks = blocks[...]
            if case let .imageReference(image) = blocks[0] {
                guard leadingImage == nil, blocks.count > 1 else {
                    throw FB2.CreationError.missingSectionContentAfterImage
                }
                leadingImage = image
                textBlocks = textBlocks.dropFirst()
                if case .some(.imageReference) = textBlocks.first {
                    throw FB2.CreationError.missingSectionContentAfterImage
                }
            }
            heading += try sectionDecoration(image: leadingImage, annotation: section.annotation)
            content = try textBlocks.map { try block($0) }.joined()
        case let .sections(sections):
            guard !sections.isEmpty else { throw FB2.CreationError.emptySection }
            heading += try sectionDecoration(image: leadingImage, annotation: section.annotation)
            content = try sections.map { try self.section($0) }.joined()
        }
        return try RichTextXML.element(.section, attributes: attributes, content: heading + content)
    }

    private mutating func sectionDecoration(
        image: FB2.ImageReference?,
        annotation: FB2.Annotation?
    ) throws -> String {
        let imageMarkup = try image.map { try imageReference($0) } ?? ""
        return try imageMarkup + FB2MetadataMarkup.writeAnnotation(annotation, as: "annotation", writer: &self)
    }

    mutating func block(_ block: FB2.Section.Block) throws -> String {
        switch block {
        case let .paragraph(text): "<p>\(PublicationXML.escape(text))</p>"
        case let .richParagraph(text, attributes): try paragraph(text, attributes: attributes)
        case let .image(image): "<p>\(try self.image(image))</p>"
        case let .imageReference(image): try imageReference(image)
        case let .subtitle(text): try formatted(text, as: .subtitle)
        case let .poem(poem): try self.poem(poem)
        case let .citation(citation): try self.citation(citation)
        case let .table(table): try self.table(table)
        case .emptyLine: "<empty-line/>"
        }
    }

    mutating func paragraph(_ text: [RichText], attributes: [String: String], tag: MarkupTag = .p) throws -> String {
        var attributes = attributes
        let content: [RichText]
        if createsNotes && NoteRegistry.containsReference(in: text) {
            let id = attributes[.id] ?? notes.allocateID("note-ref")
            attributes[.id] = id
            content = try NoteRegistry.replaceReferences(in: text) { reference in
                let entry = try notes.register(reference.note, backlink: fragmentHref(id))
                return .element(
                    .init(
                        .link,
                        children: notes.label(for: reference),
                        attributes: [MarkupAttribute.href.rawValue: fragmentHref(entry.anchor)],
                        linkRole: .noteReference
                    )
                )
            }
        } else {
            content = text
        }
        try registerIdentifier(attributes[.id])
        return try RichTextXML.element(tag, attributes: attributes, content: FB2TextMarkup.write(content))
    }

    mutating func automaticNotes(kind: Note.Kind = .footnote) throws -> String {
        let entries = notes.entries.filter { $0.note.kind == kind }
        return try entries.map { entry in
            try registerIdentifier(entry.anchor)
            let paragraphs = try entry.note.blocks.map { block in
                let tag: MarkupTag = block.kind == .paragraph ? .p : .subtitle
                return try paragraph(block.content, attributes: block.attributes, tag: tag)
            }.joined()
            let backlinks = entry.backlinks.enumerated().flatMap { index, href -> [RichText] in
                let label = entry.backlinks.count == 1 ? "↩" : "↩ \(index + 1)"
                let link = RichText.link(to: href, [.text(label)])
                return index == 0 ? [link] : [.text(" "), link]
            }
            return try RichTextXML.element(
                .section,
                attributes: [MarkupAttribute.id.rawValue: entry.anchor],
                content: paragraphs + paragraph(backlinks, attributes: [:])
            )
        }.joined()
    }

    mutating func image(_ image: FB2.Image) throws -> String {
        guard image.mediaType.hasPrefix(MediaType.imagePrefix), image.mediaType.count > MediaType.imagePrefix.count,
            !image.mediaType.contains(where: \.isWhitespace)
        else {
            throw FB2.CreationError.invalidImageType(image.mediaType)
        }
        guard !image.data.isEmpty else { throw FB2.CreationError.emptyImage }

        let id = notes.allocateID("image-\(binaries.count + 1)")
        try attachment(.init(id: id, mediaType: image.mediaType, data: image.data))
        let alt = image.alternativeText.map { " alt=\"\(PublicationXML.escape($0, attribute: true))\"" } ?? ""
        return "<image xlink:href=\"#\(id)\"\(alt)/>"
    }

    mutating func attachment(_ attachment: FB2.Attachment) throws {
        try registerIdentifier(attachment.id)
        binaries.append(
            try RichTextXML.element(
                .binary,
                attributes: [MarkupAttribute.id.rawValue: attachment.id, "content-type": attachment.mediaType],
                content: attachment.data.base64EncodedString()
            )
        )
    }

    mutating func registerIdentifier(_ id: String?) throws {
        guard let id else { return }
        guard PublicationXML.isNCName(id) else { throw FB2.CreationError.invalidContentIdentifier(id) }
        guard identifiers.insert(id).inserted else { throw FB2.CreationError.duplicateContentIdentifier(id) }
    }
}
