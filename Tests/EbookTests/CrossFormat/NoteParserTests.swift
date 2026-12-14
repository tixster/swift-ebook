import EBOOK
import EBOOKCore
import EPUB
import FB2
import Testing

struct NoteParserTests {
    @Test func parsesFourFormsAndSharesDefinitions() throws {
        let content = try RichText.parse(
            """
            [реки]{Водотоки}^[Источник] и [озёра][^1]. См.[^1]

            [^1]: Пресные водоёмы
            """
        )
        let notes = references(content)
        try #require(notes.count == 4)
        #expect(content.map(\.plainText).joined() == "реки и озёра. См.")
        #expect(notes.map(\.label) == [[.text("реки")], nil, [.text("озёра")], nil])
        #expect(
            notes.map { $0.note.blocks.map(\.plainText) } == [
                ["Водотоки"], ["Источник"], ["Пресные водоёмы"], ["Пресные водоёмы"],
            ]
        )
        #expect(notes[2].note == notes[3].note)
    }

    @Test func splitsParagraphsAndHandlesWindowsNewlines() throws {
        let blocks = try BookBlock.parse(
            "[^дом]: Жилище\r\n\r\n🏠 [дом][^дом]\r\nв лесу\r\n \t\r\n[дома][^дом]\r\n"
        )
        #expect(blocks.map(\.plainText) == ["🏠 дом\nв лесу", "дома"])
        guard case let .paragraph(first) = blocks.first, case let .paragraph(last) = blocks.last else {
            Issue.record("Expected paragraphs")
            return
        }
        let note = try #require(references(first).first?.note)
        #expect(references(last).first?.note == note)
        #expect(try BookBlock.parse("[^unused]: note").isEmpty)
        #expect(try RichText.parse("").isEmpty)
    }

    @Test func preservesLiteralTextAndEscapesDelimiters() throws {
        let literal = #"A [word](url) [abc] C:\data ^[unfinished"#
        #expect(try RichText.parse(literal) == [.text(literal)])
        #expect(try RichText.parse(#"\[^a]: \^[b] \[c]{d} \\"#) == [.text(#"[^a]: ^[b] [c]{d} \"#)])
        let notes = references(try RichText.parse(#"[a\]b]{c\}d}^[e\]f]"#))
        #expect(notes.first?.label == [.text("a]b")])
        #expect(notes.flatMap(\.note.blocks).map(\.plainText) == ["c}d", "e]f"])
    }

    @Test func diagnosesDefinitions() {
        #expect(throws: NoteParseError.missingDefinition("x")) { try RichText.parse("[word][^x]") }
        #expect(throws: NoteParseError.duplicateDefinition("1")) { try BookBlock.parse("[^1]: A\n[^1]: B") }
        #expect(throws: NoteParseError.emptyDefinition("x")) { try RichText.parse("[^x]:  ") }
    }

    @Test func roundTripsParsedNotes() throws {
        let blocks = try BookBlock.parse(
            """
            [Lake]{Water}^[Map] [trail][^route]

            Again[^route]

            [^route]: Path
            """
        )
        let book = try EBOOK(metadata: .init(title: "Trip", language: "en"))
            .addingChapter(id: "a", title: "A", blocks: blocks)
        let epub = try EPUB(data: book.data(as: .epub), linkValidation: .onOpen)
        let fb2 = try FB2(data: book.fb2().data())
        let epubLinks = links(try epub.xhtml(resourceID: "a").blocks)
        let fb2Links = links(fb2.textBodies.first?.sections.first?.paragraphs ?? [])
        for links in [epubLinks, fb2Links] {
            #expect(links.map { $0.children.map(\.plainText).joined() } == ["Lake", "[2]", "trail", "[3]"])
            #expect(links.last?.href == links.dropLast().last?.href)
        }
        let epubNotes = try epubLinks.map { try epub.resolveNote($0, from: "a") }
        let fb2Notes = try fb2Links.map { try fb2.resolveNote($0) }
        for notes in [epubNotes, fb2Notes] {
            #expect(notes.flatMap(\.note.blocks).map(\.plainText) == ["Water", "Map", "Path", "Path"])
            #expect(notes.last?.backlinks.count == 2)
        }
    }

    private func references(_ content: [RichText]) -> [NoteReference] {
        content.compactMap {
            if case let .noteReference(reference) = $0 { reference } else { nil }
        }
    }

    private func links(_ blocks: [TextBlock]) -> [RichText.Inline] {
        blocks.flatMap(\.content).compactMap {
            if case let .element(link) = $0, link.linkRole == .noteReference { link } else { nil }
        }
    }
}
