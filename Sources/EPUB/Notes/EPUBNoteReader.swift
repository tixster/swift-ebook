import EBOOKCore

final class EPUBNoteReader {
    private let load: (String) throws -> PublicationXML.Element
    private var documents: [String: PublicationXML.Element] = [:]

    init(load: @escaping (String) throws -> PublicationXML.Element) { self.load = load }

    func resolve(_ href: String, from source: String) throws -> ResolvedNote {
        let sourceDocument = try document(at: source)
        guard sourceDocument.matches(.html, in: XHTMLTextMarkup.namespace) else {
            throw NoteResolutionError.unsupportedDocument(source)
        }
        let destination: NoteLocation
        switch resolve(href, relativeTo: source, in: sourceDocument) {
        case let .local(path, fragment):
            guard let fragment, !fragment.isEmpty else { throw NoteResolutionError.invalidReference(href) }
            destination = NoteLocation(documentPath: path, anchor: fragment)
        case .external:
            throw NoteResolutionError.externalReference(href)
        case .invalid:
            throw NoteResolutionError.invalidReference(href)
        }
        guard let path = destination.documentPath, let id = destination.anchor else {
            throw NoteResolutionError.invalidReference(href)
        }
        let root = try document(at: path)
        guard root.matches(.html, in: XHTMLTextMarkup.namespace) else {
            throw NoteResolutionError.unsupportedDocument(path)
        }
        guard let anchorPath = anchor(id, in: root), let target = anchorPath.last else {
            throw NoteResolutionError.missingAnchor(destination)
        }
        let container =
            anchorPath.reversed().first(where: XHTMLTextMarkup.isNoteContainer)
            ?? containerForNote(target, ancestors: anchorPath.dropLast())
        let blocks: [TextBlock]
        if let block = EPUB.XHTMLDocument.textBlock(for: container) {
            blocks = [block]
        } else {
            let children = EPUB.XHTMLDocument.textBlocks(in: container)
            if children.isEmpty && ![.script, .style, .template].contains(container.tag) {
                let content = XHTMLTextMarkup.read(container)
                blocks = content.isEmpty ? [] : [TextBlock(content: content, attributes: container.attributes)]
            } else {
                blocks = children
            }
        }
        let endnote = anchorPath.contains { element in
            let types = element.attribute(.type, in: XMLNamespace.epub)?.split(whereSeparator: \.isWhitespace) ?? []
            let roles = element.attributes[.role]?.split(whereSeparator: \.isWhitespace) ?? []
            return types.contains("endnote") || types.contains("endnotes") || roles.contains("doc-endnote")
                || roles.contains("doc-endnotes") || element.attributes[.class] == "endnote"
        }
        return try NoteReading.resolve(at: destination, blocks: blocks, kind: endnote ? .endnote : .footnote) { link in
            guard link.kind == .link, let href = link.href,
                case let .local(backPath, fragment) = self.resolve(href, relativeTo: path, in: root),
                let backDocument = try? self.document(at: backPath)
            else { return nil }
            if let fragment, !fragment.isEmpty {
                guard let backAnchor = self.anchor(fragment, in: backDocument)?.last else { return nil }
                if link.linkRole != .backlink
                    && !self.linksBackToNote(
                        backAnchor,
                        note: destination,
                        source: backPath,
                        document: backDocument
                    )
                {
                    return nil
                }
            } else if link.linkRole != .backlink {
                return nil
            }
            return NoteBacklink(
                href: href,
                target: NoteLocation(documentPath: backPath, anchor: fragment),
                label: link.children
            )
        }
    }

    private func document(at path: String) throws -> PublicationXML.Element {
        if let document = documents[path] { return document }
        let document = try load(path)
        documents[path] = document
        return document
    }

    private func anchor(_ id: String, in root: PublicationXML.Element) -> [PublicationXML.Element]? {
        root.path {
            $0.matchesID(id)
                || ($0.matches(.a, in: XHTMLTextMarkup.namespace)
                    && $0.attributes[.name]?.utf8.elementsEqual(id.utf8) == true)
        }
    }

    private func containerForNote(
        _ target: PublicationXML.Element,
        ancestors: ArraySlice<PublicationXML.Element>
    ) -> PublicationXML.Element {
        let containers: Set<MarkupTag> = [.aside, .div, .section, .li, .dd, .p, .blockquote]
        if containers.contains(target.tag) || EPUB.XHTMLDocument.textBlock(for: target) != nil {
            return target
        }
        return ancestors.reversed().first { containers.contains($0.tag) } ?? target
    }

    private func linksBackToNote(
        _ element: PublicationXML.Element,
        note: NoteLocation,
        source: String,
        document: PublicationXML.Element
    ) -> Bool {
        element.path { candidate in
            guard candidate.matches(.a, in: XHTMLTextMarkup.namespace), let href = candidate.attributes[.href],
                case let .local(path, fragment) = resolve(href, relativeTo: source, in: document)
            else { return false }
            return NoteLocation(documentPath: path, anchor: fragment) == note
        } != nil
    }

    private func resolve(
        _ href: String,
        relativeTo path: String,
        in document: PublicationXML.Element
    ) -> EPUBArchive.LinkDestination {
        guard let base = XHTMLTextMarkup.baseHref(in: document) else {
            return EPUBArchive.linkDestination(href, relativeTo: path)
        }
        switch EPUBArchive.linkDestination(base, relativeTo: path, allowDirectory: true) {
        case .external: return .external
        case .invalid: return .invalid
        case let .local(path, _): return EPUBArchive.linkDestination(href, relativeTo: path)
        }
    }
}
