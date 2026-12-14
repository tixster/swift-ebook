package enum RichTextXML {
    package static func read(
        _ parent: PublicationXML.Element,
        describe: (PublicationXML.Element) -> (
            kind: RichText.Inline.Kind, attributes: [String: String], linkRole: RichText.Inline.LinkRole?
        )
    ) -> [RichText] {
        read(parent.children, describe: describe)
    }

    package static func read(
        _ nodes: [PublicationXML.Node],
        describe: (PublicationXML.Element) -> (
            kind: RichText.Inline.Kind, attributes: [String: String], linkRole: RichText.Inline.LinkRole?
        )
    ) -> [RichText] {
        var text = ""
        var result: [RichText] = []
        for node in nodes {
            switch node {
            case let .text(value):
                text.append(value)
            case let .element(element):
                if !text.isEmpty {
                    result.append(.text(text))
                    text = ""
                }
                let (kind, attributes, linkRole) = describe(element)
                result.append(
                    .element(
                        .init(
                            kind,
                            children: read(element, describe: describe),
                            attributes: attributes,
                            linkRole: linkRole
                        )
                    )
                )
            case .comment, .processingInstruction:
                continue
            }
        }
        if !text.isEmpty { result.append(.text(text)) }
        return result
    }

    package static func write(
        _ content: [RichText],
        insideLink: Bool = false,
        describe: (RichText.Inline, _ insideLink: Bool) throws -> (tag: String, attributes: [String: String])
    ) throws -> String {
        try content.map { node in
            switch node {
            case let .text(value):
                return PublicationXML.escape(value)
            case let .noteReference(reference):
                throw NoteError.requiresBookContext(reference.note.id)
            case let .element(element):
                let (tag, attributes) = try describe(element, insideLink)
                if element.kind == .link && insideLink { throw RichTextError.nestedLink }
                if element.kind == .image || element.kind == .lineBreak {
                    guard element.children.isEmpty else { throw RichTextError.unexpectedChildren(tag) }
                    return try Self.element(tag, attributes: attributes, content: nil)
                }
                let contents = try write(
                    element.children,
                    insideLink: insideLink || element.kind == .link,
                    describe: describe
                )
                return try Self.element(tag, attributes: attributes, content: contents)
            }
        }.joined()
    }

    package static func requireAttribute(_ name: String, in attributes: [String: String], tag: String) throws {
        guard let value = attributes[name], value.contains(where: { !$0.isWhitespace }) else {
            throw RichTextError.missingAttribute(element: tag, name: name)
        }
    }

    package static func element(_ name: String, attributes: [String: String], content: String?) throws -> String {
        guard PublicationXML.isQualifiedName(name) else { throw RichTextError.invalidElementName(name) }
        var markup = "<\(name)"
        for (key, value) in attributes.sorted(by: { $0.key < $1.key }) {
            guard PublicationXML.isQualifiedName(key) else { throw RichTextError.invalidAttributeName(key) }
            markup += " \(key)=\"\(PublicationXML.escape(value, attribute: true))\""
        }
        if let content { return markup + ">\(content)</\(name)>" }
        return markup + "/>"
    }
}
