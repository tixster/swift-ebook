package struct NoteRegistry {
    package struct Entry {
        package let note: Note
        package let anchor: String
        package fileprivate(set) var backlinks: [String]
    }

    package private(set) var entries: [Entry] = []
    private var counter = NoteCounter()
    private var indices: [String: Int] = [:]
    private var reservedIDs: Set<String>
    private var noteAnchors: Set<String> = []
    private var nextSuffix: [String: Int] = [:]

    package init(reserving ids: Set<String> = []) {
        self.reservedIDs = ids
    }

    package mutating func allocateID(_ base: String) -> String {
        if reservedIDs.insert(base).inserted { return base }
        var suffix = nextSuffix[base, default: 2]
        var id = "\(base)-\(suffix)"
        while !reservedIDs.insert(id).inserted {
            suffix += 1
            id = "\(base)-\(suffix)"
        }
        nextSuffix[base] = suffix + 1
        return id
    }

    package mutating func register(_ note: Note, backlink: String) throws -> Entry {
        if let index = indices[note.id] {
            guard entries[index].note == note else { throw NoteError.conflictingNote(note.id) }
            if entries[index].backlinks.last != backlink { entries[index].backlinks.append(backlink) }
            return entries[index]
        }

        guard PublicationXML.isNCName(note.id) else { throw NoteError.invalidIdentifier(note.id) }
        guard !note.blocks.isEmpty else { throw NoteError.emptyNote(note.id) }
        guard !note.blocks.contains(where: { Self.containsReference(in: $0.content) }) else {
            throw NoteError.nestedReference(note.id)
        }
        let identifiers = Self.identifiers(in: note.blocks)
        if let collision = identifiers.intersection(noteAnchors).sorted().first {
            throw NoteError.duplicateAnchor(collision)
        }
        reservedIDs.formUnion(identifiers)
        let entry = Entry(
            note: note,
            anchor: allocateID("note-\(note.id)"),
            backlinks: [backlink]
        )
        noteAnchors.formUnion(identifiers)
        noteAnchors.insert(entry.anchor)
        indices[note.id] = entries.count
        entries.append(entry)
        return entry
    }

    package mutating func label(for reference: NoteReference) -> [RichText] {
        if let label = reference.label { return label }
        let number = counter.number(for: reference.note.id)
        return [.text("[\(number)]")]
    }

    package static func containsReference(in content: [RichText]) -> Bool {
        content.contains { node in
            switch node {
            case .text: false
            case let .element(element): containsReference(in: element.children)
            case .noteReference: true
            }
        }
    }

    package static func replaceReferences(
        in content: [RichText],
        with replace: (NoteReference) throws -> RichText
    ) throws -> [RichText] {
        try content.map { node in
            switch node {
            case .text:
                return node
            case let .element(element):
                return .element(
                    .init(
                        element.kind,
                        children: try replaceReferences(in: element.children, with: replace),
                        attributes: element.attributes,
                        linkRole: element.linkRole
                    )
                )
            case let .noteReference(reference):
                if let label = reference.label, containsReference(in: label) {
                    throw NoteError.nestedReference(reference.note.id)
                }
                return try replace(reference)
            }
        }
    }

    package static func identifiers(in blocks: [TextBlock]) -> Set<String> {
        var ids: Set<String> = []
        var visitedNotes: Set<String> = []
        func add(_ attributes: [String: String]) {
            for name in MarkupAttribute.identifiers {
                if let id = attributes[name] { ids.insert(id) }
            }
        }
        func visit(_ content: [RichText]) {
            for node in content {
                switch node {
                case let .element(element):
                    add(element.attributes)
                    visit(element.children)
                case let .noteReference(reference):
                    if let label = reference.label { visit(label) }
                    if visitedNotes.insert(reference.note.id).inserted { visitBlocks(reference.note.blocks) }
                case .text:
                    break
                }
            }
        }
        func visitBlocks(_ blocks: [TextBlock]) {
            for block in blocks {
                add(block.attributes)
                visit(block.content)
            }
        }
        visitBlocks(blocks)
        return ids
    }
}
