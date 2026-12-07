/// A note that can be referenced from one or more places in a book.
public struct Note: Equatable, Sendable {
    public let id: String
    public let blocks: [TextBlock]

    public init(id: String, blocks: [TextBlock]) {
        self.id = id
        self.blocks = blocks
    }

    /// If no label is supplied, the book assigns a number in order of first reference.
    public func reference(label: [RichText]? = nil) -> RichText {
        .noteReference(NoteReference(note: self, label: label))
    }
}

/// An authoring reference to the note itself. Book creation assigns the link and the return target.
public struct NoteReference: Equatable, Sendable {
    public let note: Note
    public let label: [RichText]?

    public init(note: Note, label: [RichText]? = nil) {
        self.note = note
        self.label = label
    }
}

public enum NoteError: Error, Equatable {
    case invalidIdentifier(String)
    case emptyNote(String)
    case conflictingNote(String)
    case duplicateAnchor(String)
    case nestedReference(String)
    case requiresBookContext(String)
}

/// A position inside a publication. FB2 uses a single XML document.
public struct NoteLocation: Equatable, Sendable {
    /// The unescaped archive path for EPUB, or `nil` for FB2.
    public let documentPath: String?
    public let anchor: String?

    package init(documentPath: String? = nil, anchor: String?) {
        self.documentPath = documentPath
        self.anchor = anchor
    }
}

public struct NoteBacklink: Equatable, Sendable {
    public let href: String
    public let target: NoteLocation
    public let label: [RichText]

    package init(href: String, target: NoteLocation, label: [RichText]) {
        self.href = href
        self.target = target
        self.label = label
    }
}

public struct ResolvedNote: Equatable, Sendable {
    public let location: NoteLocation
    public let note: Note
    public let backlinks: [NoteBacklink]

    package init(location: NoteLocation, blocks: [TextBlock], backlinks: [NoteBacklink]) {
        self.location = location
        self.note = Note(id: location.anchor ?? "", blocks: blocks)
        self.backlinks = backlinks
    }
}

public enum NoteResolutionError: Error, Equatable {
    case invalidReference(String?)
    case externalReference(String)
    case unsupportedDocument(String)
    case missingAnchor(NoteLocation)
    case emptyContent(NoteLocation)
}
