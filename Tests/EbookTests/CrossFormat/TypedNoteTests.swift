import EBOOK
import EBOOKCore
import EPUB
import FB2
import Foundation
import Testing

@Test(arguments: [EPUB.Version.epub2, .epub3])
func createsTypedEPUBNotesAndBacklinksFromMultipleChapters(version: EPUB.Version) throws {
    let book = try typedEPUB(version: version)
    let reopened = try EPUB(data: book.data(), linkValidation: .onOpen)
    #expect(reopened.readingOrder.map(\.resourceID) == ["first", "second", "footnotes"])
    #expect(reopened.readingOrder.last?.isLinear == false)
    #expect(reopened.linkDiagnostics().isEmpty)

    let first = try reopened.xhtml(resourceID: "first")
    let second = try reopened.xhtml(resourceID: "second")
    let firstReference = try #require(links(in: first.blocks).first)
    let secondReference = try #require(links(in: second.blocks).first)
    #expect(firstReference.href == "footnotes.xhtml#note-source")
    #expect(secondReference.href == firstReference.href)
    #expect(firstReference.attributes["id"] == "note-ref-2")
    #expect(secondReference.attributes["id"] == "note-ref-3")
    #expect(firstReference.children.map(\.plainText).joined() == "[1]")
    #expect(secondReference.children == [.element(.init(.superscript, children: [.text("*")]))])

    let notes = try reopened.xhtml(resourceID: "footnotes")
    let xml = String(decoding: notes.data, as: UTF8.self)
    #expect(notes.blocks.filter { $0.plainText == "A formatted footnote." }.count == 1)
    #expect(
        links(in: notes.blocks).map(\.href) == [
            "text-first.xhtml#note-ref-2", "text-second.xhtml#note-ref-3",
        ]
    )
    let resolved = try reopened.resolveNote(secondReference, from: "second")
    #expect(resolved.location.documentPath == "footnotes.xhtml")
    #expect(resolved.note.id == "note-source")
    #expect(resolved.note.blocks.map(\.plainText) == ["A formatted footnote."])
    #expect(resolved.note.blocks.first?.content.contains(.italic([.text("formatted")])) == true)
    #expect(resolved.backlinks.map(\.target.documentPath) == ["text-first.xhtml", "text-second.xhtml"])
    #expect(resolved.backlinks.map(\.target.anchor) == ["note-ref-2", "note-ref-3"])
    if version == .epub3 {
        #expect(firstReference.linkRole == .noteReference)
        #expect(firstReference.attributes["epub:type"] == "noteref")
        #expect(links(in: notes.blocks).map(\.linkRole) == [.backlink, .backlink])
        #expect(xml.contains(#"<aside epub:type="footnote" id="note-source" role="doc-footnote">"#))
    } else {
        #expect(firstReference.linkRole == nil)
        #expect(firstReference.attributes["epub:type"] == nil)
        #expect(xml.contains(#"<div id="note-source">"#))
    }
}

@Test func createsTypedFB2NotesWithBacklinksToParagraphs() throws {
    let book = try typedFB2()
    let reopened = try FB2(data: book.data(container: .zip))
    let chapter = try #require(reopened.textSection(id: "chapter"))
    #expect(chapter.paragraphs.map { $0.attributes["id"] } == ["explicit-paragraph", "note-ref"])
    let references = links(in: chapter.paragraphs)
    #expect(references.map(\.href) == ["#note-source", "#note-source", "#note-source"])
    #expect(references.map(\.linkRole) == [.noteReference, .noteReference, .noteReference])
    #expect(references.map { $0.children.map(\.plainText).joined() } == ["[1]", "*", "[1]"])
    #expect(references.allSatisfy { $0.attributes["type"] == "note" })

    let body = try #require(reopened.textBodies.last)
    #expect(body.name == "notes")
    #expect(body.sections.map(\.id) == ["manual", "note-source"])
    let note = try #require(reopened.textSection(id: "note-source"))
    #expect(note.paragraphs.first?.plainText == "A formatted footnote.")
    #expect(links(in: note.paragraphs).map(\.href) == ["#explicit-paragraph", "#note-ref"])
    let resolved = try reopened.resolveNote(#require(references.first))
    #expect(resolved.location.documentPath == nil)
    #expect(resolved.note.id == "note-source")
    #expect(resolved.note.blocks.map(\.plainText) == ["A formatted footnote."])
    #expect(resolved.note.blocks.first?.content.contains(.italic([.text("formatted")])) == true)
    #expect(resolved.backlinks.map(\.target.anchor) == ["explicit-paragraph", "note-ref"])
    #expect(reopened.linkDiagnostics.isEmpty)
}

@Test func rejectsConflictingNoteDefinitionsInBothFormats() {
    let original = fixtureNote()
    let conflict = Note(id: original.id, blocks: [TextBlock(content: [.text("A different note.")])])
    let references = [original.reference(), conflict.reference()]
    #expect(throws: NoteError.conflictingNote("source")) {
        try EPUB(
            version: .epub3,
            title: "Book",
            language: "en",
            contentDocuments: [
                .init(id: "chapter", title: "Chapter", blocks: [TextBlock(content: references)])
            ]
        )
    }
    #expect(throws: NoteError.conflictingNote("source")) {
        try FB2(
            title: "Book",
            language: "en",
            authors: [.init(nickname: "Author")],
            sections: [
                .init(id: "chapter", title: "Chapter", blocks: [.richParagraph(references)])
            ]
        )
    }
}

@Test func reportsTypedNotesWithoutABookContext() {
    let note = fixtureNote()
    #expect(throws: NoteError.requiresBookContext("source")) {
        try EPUB.XHTMLDocument(
            title: "Chapter",
            language: "en",
            blocks: [
                TextBlock(content: [note.reference()])
            ]
        )
    }
}

#if os(macOS) || os(Linux)
    @Test(
        .enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"] != nil),
        arguments: [EPUB.Version.epub2, .epub3]
    )
    func typedEPUBNotesPassEPUBCheck(version: EPUB.Version) throws {
        let executable = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"])
        let directory = try epubTestDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("typed-notes.epub")
        try typedEPUB(version: version).write(to: file)
        try checkNotes(with: executable, arguments: [file.path])
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_FB2_SCHEMA"] != nil))
    func typedFB2NotesPassXSDValidation() throws {
        let schema = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_FB2_SCHEMA"])
        let directory = try epubTestDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("typed-notes.fb2")
        try typedFB2().write(to: file)
        try checkNotes(
            with: "/usr/bin/env",
            arguments: ["xmllint", "--nonet", "--noout", "--schema", schema, file.path]
        )
    }

    private func checkNotes(with executable: String, arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }
#endif

private func fixtureNote() -> Note {
    Note(
        id: "source",
        blocks: [
            TextBlock(content: [.text("A "), .italic([.text("formatted")]), .text(" footnote.")])
        ]
    )
}

private func typedEPUB(version: EPUB.Version) throws -> EPUB {
    let note = fixtureNote()
    let label: [RichText] = [.element(.init(.superscript, children: [.text("*")]))]
    return try EPUB(
        version: version,
        title: "A book with notes",
        language: "en",
        contentDocuments: [
            .init(
                id: "first",
                title: "First",
                blocks: [
                    TextBlock(.heading(level: 1), content: [.text("First")], attributes: ["id": "note-ref"]),
                    TextBlock(content: [.text("First reference "), note.reference(), .text(".")]),
                ]
            ),
            .init(
                id: "second",
                title: "Second",
                blocks: [
                    TextBlock(content: [.text("Second reference "), note.reference(label: label), .text(".")])
                ]
            ),
        ]
    )
}

private func typedFB2() throws -> FB2 {
    let note = fixtureNote()
    return try FB2(
        title: "A book with notes",
        language: "en",
        authors: [.init(nickname: "Author")],
        sections: [
            .init(
                id: "chapter",
                title: "Chapter",
                blocks: [
                    .richParagraph(
                        [
                            .text("Two references "), note.reference(), .text(" and "),
                            note.reference(label: [.text("*")]),
                        ],
                        attributes: ["id": "explicit-paragraph"]
                    ),
                    .richParagraph([.text("Another paragraph "), note.reference(), .text(".")]),
                ]
            )
        ],
        notes: [.init(id: "manual", title: "A manual note", blocks: [.paragraph("Existing note.")])]
    )
}

private func links(in blocks: [TextBlock]) -> [RichText.Inline] {
    func visit(_ nodes: [RichText]) -> [RichText.Inline] {
        nodes.flatMap { node -> [RichText.Inline] in
            guard case let .element(element) = node else { return [] }
            if element.kind == .link { return [element] }
            return visit(element.children)
        }
    }
    return blocks.flatMap { visit($0.content) }
}

@Test(arguments: [EPUB.Version.epub2, .epub3])
func readerResolvesNativeEPUBNotes(_ version: EPUB.Version) throws {
    let reader = try EBOOK.Reader(data: typedEPUB(version: version).data())
    let href = "footnotes.xhtml#note-source"
    let result = try reader.resolveNote(href, from: "first")
    #expect(result.note.blocks.first?.plainText == "A formatted footnote.")
    #expect(result.backlinks.count == 2)
    #expect(try reader.resolveLink(href, from: "first") == nil)
}

@Test(arguments: [FB2.Container.xml, .zip])
func readerResolvesNativeFB2Notes(_ container: FB2.Container) throws {
    let reader = try EBOOK.Reader(data: typedFB2().data(container: container))
    let result = try reader.resolveNote("#note-source", from: "chapter")
    #expect(result.note.blocks.first?.plainText == "A formatted footnote.")
    #expect(result.backlinks.count == 2)
    #expect(try reader.resolveLink("#note-source", from: "chapter") == nil)
    #expect(try reader.resolveLink("#explicit-paragraph", from: "chapter")?.fragment == "explicit-paragraph")
}
