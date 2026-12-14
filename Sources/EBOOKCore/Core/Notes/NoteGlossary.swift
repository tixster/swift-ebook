/// Reusable definitions. Keep one glossary for all chapters that share terms.
public struct NoteGlossary: Sendable {
    private let notes: [String: Note]

    public init(_ definitions: [String: String] = [:], kind: Note.Kind = .footnote) {
        notes = definitions.mapValues { Note(text: $0, kind: kind, formatted: true) }
    }

    /// Use typed notes to mix footnotes and endnotes or supply custom markup.
    public init(notes: [String: Note]) {
        self.notes = notes
    }

    public subscript(key: String) -> Note? { notes[key] }
}

/// Number references in chapter order before passing them to any book writer.
public struct NoteParser: Sendable {
    public enum Scope: Sendable { case book, chapter }
    public enum Style: Sendable { case bracketed, superscript, asterisk }

    public let glossary: NoteGlossary
    public let scope: Scope
    public let style: Style
    public let countLabeled: Bool
    public let kind: Note.Kind
    private var counter = NoteCounter()

    public init(
        glossary: NoteGlossary = .init(),
        scope: Scope = .book,
        style: Style = .bracketed,
        countLabeled: Bool = false,
        kind: Note.Kind = .footnote
    ) {
        self.glossary = glossary
        self.scope = scope
        self.style = style
        self.countLabeled = countLabeled
        self.kind = kind
    }

    /// Call once per chapter, in reading order. Failed parses do not advance the counter.
    public mutating func parseChapter(_ text: String) throws -> [BookBlock] {
        let blocks = try BookBlock.parse(text, glossary: glossary, kind: kind)
        if scope == .chapter { counter = NoteCounter() }
        return blocks.map { block in
            guard case let .paragraph(content) = block else { return block }
            return .paragraph(content.map { numbered($0) })
        }
    }

    private mutating func numbered(_ node: RichText) -> RichText {
        guard case let .noteReference(reference) = node else { return node }
        if reference.label != nil && !countLabeled { return node }
        let number = counter.number(for: reference.note.id)
        guard reference.label == nil else { return node }
        let label: String
        switch style {
        case .bracketed: label = "[\(number)]"
        case .superscript:
            let digits = Array("⁰¹²³⁴⁵⁶⁷⁸⁹")
            label = String(String(number).utf8.map { digits[Int($0 - 48)] })
        case .asterisk: label = "*"
        }
        return reference.note.reference(label: [.text(label)])
    }
}

struct NoteCounter: Sendable {
    private var numbers: [String: Int] = [:]

    mutating func number(for id: String) -> Int {
        if let existing = numbers[id] { return existing }
        let number = numbers.count + 1
        numbers[id] = number
        return number
    }
}
