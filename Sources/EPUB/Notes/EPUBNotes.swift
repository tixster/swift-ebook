import EBOOKCore
import Foundation

struct EPUBNotes {
    let path: String
    private var registry: NoteRegistry

    var isEmpty: Bool { registry.entries.isEmpty }

    init(documentContent: [[RichText]], assets: [EPUB.Asset], cover: EPUB.Cover?) {
        let paths =
            assets.compactMap { asset -> String? in
                if case let .file(path, _) = asset.source { return path }
                return nil
            } + (cover.map { [$0.path] } ?? [])
        self.init(documentContent: documentContent, paths: paths)
    }

    init(documentContent: [[RichText]], paths: [String]) {
        let occupied = Set(
            paths.map { $0.folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX")) }
        )
        var path = "footnotes.xhtml"
        var suffix = 2
        while occupied.contains(path) {
            path = "footnotes-\(suffix).xhtml"
            suffix += 1
        }
        self.path = path
        let identifiers = NoteRegistry.identifiers(in: documentContent.map { TextBlock(content: $0) })
        self.registry = NoteRegistry(reserving: identifiers)
    }

    mutating func replacingReferences(in content: [RichText], from sourceHref: String) throws -> [RichText] {
        let source = sourceHref.removingPercentEncoding ?? sourceHref
        return try NoteRegistry.replaceReferences(in: content) { reference in
            let referenceID = registry.allocateID("note-ref")
            let entry = try registry.register(reference.note, backlink: "\(sourceHref)#\(referenceID)")
            let attributes = [
                MarkupAttribute.id.rawValue: referenceID,
                MarkupAttribute.href.rawValue: EPUBArchive.href(for: path, relativeTo: source)
                    + fragmentHref(entry.anchor),
            ]
            return .element(
                .init(
                    .link,
                    children: registry.label(for: reference),
                    attributes: attributes,
                    linkRole: .noteReference
                )
            )
        }
    }

    func asset(
        id: String,
        title: String,
        language: String,
        stylesheets: [String],
        version: EPUB.Version
    ) throws -> EPUB.Asset {
        let header = TextBlock(.heading(level: 1), content: [.text(title)])
        let notes = try registry.entries.map { entry in
            var attributes = [MarkupAttribute.id.rawValue: entry.anchor]
            let tag: MarkupTag
            switch version {
            case .epub2:
                tag = .div
                if entry.note.kind == .endnote { attributes[.class] = "endnote" }
            case .epub3:
                tag = entry.note.kind == .footnote ? .aside : .section
                attributes[.epubType] = entry.note.kind.rawValue
                if entry.note.kind == .footnote { attributes[.role] = "doc-footnote" }
            }

            let backlinks: [RichText] = entry.backlinks.enumerated().flatMap { index, href -> [RichText] in
                let label = entry.backlinks.count == 1 ? "↩" : "↩ \(index + 1)"
                let link = RichText.element(
                    .init(
                        .link,
                        children: [.text(label)],
                        attributes: [MarkupAttribute.href.rawValue: href],
                        linkRole: .backlink
                    )
                )
                return index == 0 ? [link] : [.text(" "), link]
            }
            let blocks = entry.note.blocks + [TextBlock(content: backlinks)]
            return try RichTextXML.element(
                tag,
                attributes: attributes,
                content: EPUB.XHTMLDocument.markup(for: blocks, version: version)
            )
        }.joined()
        let document = try EPUB.XHTMLDocument(
            title: title,
            language: language,
            body: EPUB.XHTMLDocument.markup(for: [header], version: version) + notes,
            stylesheets: stylesheets,
            version: version
        )
        return EPUB.Asset(id: id, path: path, xhtml: document)
    }
}
