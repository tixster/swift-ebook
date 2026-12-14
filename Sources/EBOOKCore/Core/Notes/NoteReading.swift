package enum NoteReading {
    package static func resolve(
        at location: NoteLocation,
        blocks: [TextBlock],
        kind: Note.Kind,
        backlink: (RichText.Inline) -> NoteBacklink?
    ) throws -> ResolvedNote {
        var backlinks: [NoteBacklink] = []

        func removeBacklinks(from nodes: [RichText]) -> [RichText] {
            nodes.compactMap { node in
                guard case let .element(element) = node else { return node }
                if let link = backlink(element) {
                    backlinks.append(link)
                    return nil
                }
                let children = removeBacklinks(from: element.children)
                if children.isEmpty && !element.children.isEmpty { return nil }
                return .element(
                    .init(
                        element.kind,
                        children: children,
                        attributes: element.attributes,
                        linkRole: element.linkRole
                    )
                )
            }
        }

        let content = blocks.compactMap { block -> TextBlock? in
            let count = backlinks.count
            let children = removeBacklinks(from: block.content)
            if backlinks.count > count
                && children.allSatisfy({ node in
                    if case let .text(text) = node { return text.allSatisfy(\.isWhitespace) }
                    return false
                })
            {
                return nil
            }
            return TextBlock(block.kind, content: children, attributes: block.attributes)
        }
        guard !content.isEmpty else { throw NoteResolutionError.emptyContent(location) }
        return ResolvedNote(location: location, blocks: content, kind: kind, backlinks: backlinks)
    }
}
