import EBOOKCore

struct FB2NoteReader {
    let root: PublicationXML.Element
    private let xlink = XMLNamespace.xlink

    func resolve(id: String) throws -> ResolvedNote {
        let location = NoteLocation(anchor: id)
        guard let path = anchor(id), let target = path.last else { throw NoteResolutionError.missingAnchor(location) }
        let container =
            target.matches("section", in: FB2TextMarkup.namespace) || paragraph(for: target) != nil
            ? target : path.dropLast().reversed().first { paragraph(for: $0) != nil } ?? target
        let content = blocks(in: container)
        return try NoteReading.resolve(at: location, blocks: content) { link in
            guard link.kind == .link, link.linkRole != .noteReference, let href = link.href,
                let fragment = FB2LinkValidator.fragment(from: href),
                let target = anchor(fragment)?.last
            else { return nil }
            let referencesNote =
                target.path { candidate in
                    guard candidate.matches("a", in: FB2TextMarkup.namespace),
                        let href = candidate.attribute("href", in: xlink),
                        let destination = FB2LinkValidator.fragment(from: href)
                    else { return false }
                    return destination.utf8.elementsEqual(id.utf8)
                } != nil
            guard referencesNote else { return nil }
            return NoteBacklink(href: href, target: NoteLocation(anchor: fragment), label: link.children)
        }
    }

    private func anchor(_ id: String) -> [PublicationXML.Element]? {
        root.all("body", in: FB2TextMarkup.namespace).lazy.compactMap { body in
            body.path { $0.matchesID(id) }
        }.first
    }

    private func paragraph(for element: PublicationXML.Element) -> TextBlock? {
        guard element.namespace == FB2TextMarkup.namespace,
            ["p", "subtitle", "v", "text-author", "th", "td"].contains(element.localName)
        else { return nil }
        return TextBlock(content: FB2TextMarkup.read(element), attributes: element.attributes)
    }

    private func blocks(in element: PublicationXML.Element) -> [TextBlock] {
        if let block = paragraph(for: element) { return [block] }
        return element.elements.flatMap { blocks(in: $0) }
    }
}
