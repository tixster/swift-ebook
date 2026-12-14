/// An invalid note definition or a reference without a definition.
public enum NoteParseError: Error, Equatable, Sendable {
    case missingDefinition(String)
    case duplicateDefinition(String)
    case emptyDefinition(String)
}

extension RichText {
    /// Parses plain text with inline notes (`^[text]`, `[label]{text}`) and references
    /// (`[^key]`, `[label][^key]`). Supply `[^key]: text` on its own line in the same input.
    /// Backslash escapes the delimiters. Other Markdown syntax is left as text.
    public static func parse(
        _ text: String,
        glossary: NoteGlossary = .init(),
        kind: Note.Kind = .footnote
    ) throws -> [RichText] {
        let parser = try NoteSource(text, glossary: glossary, kind: kind)
        return try parser.inline(parser.lines.joined(separator: "\n"))
    }
}

extension BookBlock {
    /// Parses the same note syntax as `RichText.parse(_:)`, splitting paragraphs at blank lines.
    /// References can share a definition across paragraphs in this input.
    public static func parse(
        _ text: String,
        glossary: NoteGlossary = .init(),
        kind: Note.Kind = .footnote
    ) throws -> [BookBlock] {
        let parser = try NoteSource(text, glossary: glossary, kind: kind)
        return try parser.lines.split(whereSeparator: { $0.allSatisfy(\.isWhitespace) }).map { lines in
            .paragraph(try parser.inline(lines.joined(separator: "\n")))
        }
    }
}

private struct NoteSource {
    private(set) var lines: [Substring] = []
    private let glossary: NoteGlossary
    private let kind: Note.Kind
    private var definitions: [String: Note] = [:]

    init(_ text: String, glossary: NoteGlossary, kind: Note.Kind) throws {
        self.glossary = glossary
        self.kind = kind
        var source = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)[...]
        while let line = source.popFirst() {
            var rest = line.drop(while: \.isWhitespace)
            guard let key = Self.key(in: &rest), rest.first == ":" else {
                lines.append(line)
                continue
            }
            guard definitions[key] == nil, glossary[key] == nil else { throw NoteParseError.duplicateDefinition(key) }
            var body = [rest.dropFirst().drop(while: \.isWhitespace)]
            // Only consume blank lines when an indented continuation follows them.
            while !source.isEmpty {
                let continuation = source.drop(while: { $0.allSatisfy(\.isWhitespace) })
                guard let next = continuation.first, next.hasPrefix("    ") || next.first == "\t" else { break }
                if continuation.startIndex != source.startIndex { body.append("") }
                body.append(next.dropFirst(next.first == "\t" ? 1 : 4))
                source = continuation.dropFirst()
            }
            let note = Note(text: body.joined(separator: "\n"), kind: kind, formatted: true)
            guard !note.blocks.isEmpty else { throw NoteParseError.emptyDefinition(key) }
            definitions[key] = note
        }
        if !definitions.isEmpty {
            while lines.last?.allSatisfy(\.isWhitespace) == true { lines.removeLast() }
        }
    }

    func inline(_ text: String) throws -> [RichText] {
        var rest = text[...]
        var result: [RichText] = []
        var plain = ""
        while let start = rest.firstIndex(where: { $0 == "[" || $0 == "^" || $0 == "\\" }) {
            plain += rest[..<start]
            rest = rest[start...]
            if let reference = try reference(in: &rest) {
                if !plain.isEmpty {
                    result.append(.text(plain))
                    plain = ""
                }
                result.append(reference)
            } else {
                plain.append(Self.character(in: &rest))
            }
        }
        plain += rest
        if !plain.isEmpty { result.append(.text(plain)) }
        return result
    }

    private func reference(in input: inout Substring) throws -> RichText? {
        // Commit the cursor only after recognizing a complete reference.
        var rest = input
        if rest.hasPrefix("^[") {
            rest.removeFirst(2)
            guard let body = Self.field(in: &rest, until: "]", raw: true) else { return nil }
            input = rest
            return Note(text: body, kind: kind, formatted: true).reference()
        }
        guard rest.first == "[" else { return nil }
        var label: [RichText]?
        if !rest.hasPrefix("[^") {
            rest.removeFirst()
            guard let word = Self.field(in: &rest, until: "]") else { return nil }
            label = [.text(word)]
            if rest.first == "{" {
                rest.removeFirst()
                guard let body = Self.field(in: &rest, until: "}", raw: true) else { return nil }
                input = rest
                return Note(text: body, kind: kind, formatted: true).reference(label: label)
            }
        }
        guard let key = Self.key(in: &rest) else { return nil }
        guard let note = definitions[key] ?? glossary[key] else { throw NoteParseError.missingDefinition(key) }
        guard !note.blocks.isEmpty else { throw NoteParseError.emptyDefinition(key) }
        input = rest
        return note.reference(label: label)
    }

    private static func key(in input: inout Substring) -> String? {
        guard input.hasPrefix("[^") else { return nil }
        input.removeFirst(2)
        guard let key = field(in: &input, until: "]"), !key.contains(where: \.isWhitespace) else { return nil }
        return key
    }

    private static func field(in input: inout Substring, until end: Character, raw: Bool = false) -> String? {
        var value = ""
        while let next = input.first {
            if next == end {
                input.removeFirst()
                return value.allSatisfy(\.isWhitespace) ? nil : value
            }
            guard !next.isNewline, next != "[" else { return nil }
            if raw, next == "\\" {
                value.append(input.removeFirst())
                if let escaped = input.first, !escaped.isNewline { value.append(input.removeFirst()) }
            } else {
                value.append(character(in: &input))
            }
        }
        return nil
    }

    private static func character(in input: inout Substring) -> Character {
        let first = input.removeFirst()
        if first == "\\", let next = input.first, #"\[]{}^"#.contains(next) {
            return input.removeFirst()
        }
        return first
    }
}
