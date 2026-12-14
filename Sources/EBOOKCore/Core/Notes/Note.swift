/// A note that can be referenced from one or more places in a book.
public struct Note: Equatable, Sendable {
    public enum Kind: String, Sendable { case footnote, endnote }

    public let kind: Kind
    public let id: String
    public let blocks: [TextBlock]

    /// Creates a `Note` value.
    ///
    /// - Parameters:
    ///   - id: Identifier used to address this item.
    ///   - blocks: Content blocks in reading order.
    ///   - kind: The semantic role of the note in the publication.
    public init(id: String, blocks: [TextBlock], kind: Kind = .footnote) {
        self.kind = kind
        self.id = id
        self.blocks = blocks
    }

    /// If no label is supplied, the book assigns a number in order of first unlabeled reference.
    ///
    /// - Parameters:
    ///   - label: Human-readable label displayed for the entry.
    public func reference(label: [RichText]? = nil) -> RichText {
        .noteReference(NoteReference(note: self, label: label))
    }
}

/// An authoring reference to the note itself. Book creation assigns the link and the return target.
public struct NoteReference: Equatable, Sendable {
    public let note: Note
    public let label: [RichText]?

    /// Creates a `NoteReference` value.
    ///
    /// - Parameters:
    ///   - note: Note to use as the reference target.
    ///   - label: Human-readable label displayed for the entry.
    public init(note: Note, label: [RichText]? = nil) {
        self.note = note
        self.label = label
    }
}

/// Errors found when generating or validating notes.
public enum NoteError: Error, Equatable {
    /// The supplied identifier is incompatible with the required identifier syntax.
    case invalidIdentifier(String)
    /// The note has no content.
    case emptyNote(String)
    /// The same note identifier is used for different note content.
    case conflictingNote(String)
    /// Multiple elements declare the same anchor.
    case duplicateAnchor(String)
    /// The note contains another note reference.
    case nestedReference(String)
    /// The note reference needs the surrounding publication to resolve.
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

    package init(location: NoteLocation, blocks: [TextBlock], kind: Note.Kind, backlinks: [NoteBacklink]) {
        self.location = location
        self.note = Note(id: location.anchor ?? "", blocks: blocks, kind: kind)
        self.backlinks = backlinks
    }
}

/// Errors found while resolving a reference to a note.
public enum NoteResolutionError: Error, Equatable {
    /// The reference is empty or cannot be interpreted as a valid link.
    case invalidReference(String?)
    /// The link points outside the current publication.
    case externalReference(String)
    /// The target document format is unsupported for resolving notes.
    case unsupportedDocument(String)
    /// The target document does not contain the referenced anchor.
    case missingAnchor(NoteLocation)
    /// The resolved target has no usable note content.
    case emptyContent(NoteLocation)
}
