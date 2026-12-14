public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EBOOK.Node {
    public static func audio(data: Data, mediaType: EBOOK.MediaType? = nil, fallback: String = "") -> Self {
        .element(.init(asset: .audio, data: data, mediaType: mediaType, label: fallback))
    }

    public static func video(data: Data, mediaType: EBOOK.MediaType? = nil, fallback: String = "") -> Self {
        .element(.init(asset: .video, data: data, mediaType: mediaType, label: fallback))
    }

    public static func attachment(data: Data, mediaType: EBOOK.MediaType? = nil, label: String) -> Self {
        .element(.init(asset: .attachment, data: data, mediaType: mediaType, label: label))
    }

    public static func note(_ reference: NoteReference) -> Self {
        var element = EBOOK.Element(.a)
        element.pending = .note(reference)
        return .element(element)
    }
}

extension EBOOK {
    /// Resolves pending assets and notes after direct edits to the documents array.
    public func resolvingResources() throws -> Self {
        var copy = self
        for index in documents.indices {
            try copy.linkStylesheets(in: index)
            try copy.resolveContent(in: index)
        }
        return copy
    }

    mutating func resolveContent(in index: Int) throws {
        let chapter = documents[index]
        var root = chapter.root
        lazy var assets = assetRegistry()
        var notes: ChapterNotes?
        let changed = try root.resolvePending { pending, element in
            guard chapter.mediaType == .xhtml, PublicationXML.isNCName(chapter.id) else {
                throw Failure.invalidDocument(chapter.id)
            }
            switch pending {
            case let .asset(kind, data, type):
                let location = try registeredFile(
                    assets,
                    data,
                    type: type,
                    kind: kind,
                    prefix: "\(chapter.id)-\(kind.rawValue)",
                    label: element.attributes["alt"] ?? element.text
                )
                let attribute: MarkupAttribute = kind == .attachment ? .href : .src
                element.attributes[attribute] = PublicationURL.href(for: location.path, relativeTo: chapter.path)
            case let .note(reference):
                if notes == nil {
                    let location = try availableLocation(
                        prefix: "\(chapter.id)-notes",
                        directory: pathLayout.chapters.isEmpty ? "text" : pathLayout.chapters,
                        ext: "xhtml"
                    )
                    notes = ChapterNotes(id: location.id, path: location.path, chapter: chapter)
                }
                try notes?.link(reference, element: &element)
            }
        }
        if changed { appendAssets(assets) }
        if changed { documents[index].root = root }
        if let notes {
            documents.append(try notes.document(language: metadata.language))
            try linkStylesheets(in: documents.count - 1)
        }
    }
}

extension EBOOK.Element {
    fileprivate mutating func resolvePending(_ resolve: (Pending, inout Self) throws -> Void) rethrows -> Bool {
        var changed = false
        if let pending {
            self.pending = nil
            try resolve(pending, &self)
            changed = true
        }
        for index in children.indices {
            guard case var .element(child) = children[index], try child.resolvePending(resolve) else { continue }
            children[index] = .element(child)
            changed = true
        }
        return changed
    }
}

private struct ChapterNotes {
    let id: String
    let path: String
    let source: String
    var registry: NoteRegistry

    init(id: String, path: String, chapter: EBOOK.Document) {
        self.id = id
        self.path = path
        source = chapter.path
        registry = NoteRegistry(reserving: Set(chapter.root.descendants().compactMap(\.id)))
    }

    mutating func link(_ reference: NoteReference, element: inout EBOOK.Element) throws {
        if let label = reference.label, NoteRegistry.containsReference(in: label) {
            throw NoteError.nestedReference(reference.note.id)
        }
        let anchor = registry.allocateID("note-ref")
        let backlink = PublicationURL.href(for: source, relativeTo: path) + fragmentHref(anchor)
        let entry = try registry.register(reference.note, backlink: backlink)
        element.attributes[.id] = anchor
        element.attributes[.epubType] = "noteref"
        element.attributes[.href] = PublicationURL.href(for: path, relativeTo: source) + fragmentHref(entry.anchor)
        element.children = try BlockWriter.inline(
            registry.label(for: reference),
            insideLink: true
        )
    }

    func document(language: String?) throws -> EBOOK.Document {
        let content = try registry.entries.map { entry -> EBOOK.Node in
            var children = try entry.note.blocks.map { block -> EBOOK.Node in
                let tag: String
                switch block.kind {
                case .paragraph: tag = "p"
                case let .heading(level):
                    guard (1...6).contains(level) else { throw RichTextError.invalidHeadingLevel(level) }
                    tag = "h\(level)"
                }
                return .element(
                    .init(tag, attributes: block.attributes, children: try BlockWriter.inline(block.content))
                )
            }
            let links = entry.backlinks.map { href in
                EBOOK.Node.element(.init(.a, text: "↩", attributes: [.href: href, .epubType: "backlink"]))
            }
            children.append(.element(.init(.p, children: links)))
            return .element(
                .init(entry.note.kind == .footnote ? .aside : .section,
                    attributes: [.id: entry.anchor, .epubType: entry.note.kind.rawValue], children: children)
            )
        }
        return .init(id: id, title: "Notes", path: path, language: language, readingOrder: .nonLinear, content: content)
    }
}
