import EBOOK
import EBOOKCore
import EPUB
import FB2
import Foundation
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
            #expect(links.map { $0.children.map(\.plainText).joined() } == ["Lake", "[1]", "trail", "[2]"])
            #expect(links.last?.href == links.dropLast().last?.href)
        }
        let epubNotes = try epubLinks.map { try epub.resolveNote($0, from: "a") }
        let fb2Notes = try fb2Links.map { try fb2.resolveNote($0) }
        for notes in [epubNotes, fb2Notes] {
            #expect(notes.flatMap(\.note.blocks).map(\.plainText) == ["Water", "Map", "Path", "Path"])
            #expect(notes.last?.backlinks.count == 2)
        }
    }

    @Test func formattedDefinitionsAndContinuations() throws {
        let nodes = try RichText.parse(
            #"""
            [term][^a]^[A *word*] [b]{**bold** \*literal\*}

            [^a]: **First.** A *word*.
                Continuation.

                Second paragraph.

            Body
            """#
        )
        let notes = references(nodes).map(\.note)
        try #require(notes.count == 3)
        #expect(notes[0].blocks.map(\.plainText) == ["First. A word.\nContinuation.", "Second paragraph."])
        #expect(notes[0].blocks.first?.content.first == .bold([.text("First.")]))
        #expect(notes[1].blocks.first?.content.last == .italic([.text("word")]))
        #expect(notes[2].blocks.first?.plainText == "bold *literal*")
        #expect(nodes.map(\.plainText).joined().hasSuffix("\n\n\nBody"))
    }

    @Test func sharedGlossaryAndNumbering() throws {
        let glossary = NoteGlossary(["term": "**Shared**"])
        var parser = NoteParser(glossary: glossary)
        let first = try parser.parseChapter("[term][^term]^[One] [^term]")
        #expect(first.map(\.plainText) == ["term[1] [2]"])
        #expect(throws: NoteParseError.missingDefinition("x")) { try parser.parseChapter("^[Bad][^x]") }
        let second = try parser.parseChapter("[^term]^[Three]")
        #expect(second.map(\.plainText) == ["[2][3]"])
        #expect(try references(RichText.parse("[^term]", glossary: glossary)).first?.note == glossary["term"])
        #expect(throws: NoteParseError.duplicateDefinition("term")) {
            try RichText.parse("[^term]: Other", glossary: glossary)
        }
        var chapter = NoteParser(scope: .chapter, style: .superscript, countLabeled: true)
        #expect(try chapter.parseChapter("[a]{A}^[B]").first?.plainText == "a²")
        #expect(try chapter.parseChapter(String(repeating: "^[N]", count: 10)).first?.plainText == "¹²³⁴⁵⁶⁷⁸⁹¹⁰")
        var stars = NoteParser(style: .asterisk)
        #expect(try stars.parseChapter("^[A]^[B]").first?.plainText == "**")
    }

    @Test func nativeEndnotesAndEdits() throws {
        let foot = try RichText.parse("^[Foot]")
        let end = try RichText.parse("^[End]", kind: .endnote)
        let content = foot + end
        for version in [EPUB.Version.epub2, .epub3] {
            let book = try EPUB(
                version: version,
                title: "Notes",
                language: "en",
                contentDocuments: [.init(id: "a", title: "A", blocks: [TextBlock(content: content)])]
            )
            let references = try book.xhtml(resourceID: "a").blocks.flatMap(\.content).compactMap {
                node -> RichText.Inline? in
                if case let .element(link) = node, link.kind == .link { return link }
                return nil
            }
            #expect(try references.map { try book.resolveNote($0, from: "a").note.kind } == [.footnote, .endnote])
        }
        let book = try FB2(
            title: "Notes",
            language: "en",
            authors: [.init(nickname: "Author")],
            sections: [.init(id: "a", title: "A", blocks: [.richParagraph(content, attributes: [:])])]
        )
        let edited = try book.edit { editor in
            try editor.insertSection(.init(id: "b", title: "B", blocks: [.richParagraph(content, attributes: [:])]))
        }
        for section in edited.mainSections {
            #expect(
                try links(section.paragraphs).map { try edited.resolveNote($0).note.kind } == [.footnote, .endnote]
            )
        }
    }

    @Test func editingAddsFirstEndnoteToExistingFootnotes() throws {
        let original = try FB2(
            title: "Notes",
            language: "en",
            authors: [.init(nickname: "Author")],
            sections: [.init(id: "a", title: "A", blocks: [.richParagraph([.footnote("First")], attributes: [:])])]
        )
        let edited = try original.edit { editor in
            try editor.insertSection(
                .init(id: "b", title: "B", blocks: [.richParagraph([.endnote("Last")], attributes: [:])])
            )
        }
        let notes = try edited.mainSections.flatMap { section in
            try links(section.paragraphs).map { try edited.resolveNote($0).note }
        }
        #expect(notes.map(\.kind) == [.footnote, .endnote])
        #expect(notes.flatMap(\.blocks).map(\.plainText) == ["First", "Last"])
    }

    @Test func mixedNotesInTwoChapters() throws {
        let glossary = NoteGlossary(["путь": "**Справка.** Старинная дорога.\n\nВторой абзац."], kind: .endnote)
        var parser = NoteParser(glossary: glossary)
        let first = try parser.parseChapter(
            """
            Мы перешли [брод]{**Брод** — мелкое место в реке.} и вышли на дорогу.^[Первая сноска.]

            Дальше шёл [тракт][^путь]. Здесь стоял мост.[^мост]

            [^мост]: *Мост* построили в XIX веке.

                Его восстановили весной.
            """
        )
        let second = try parser.parseChapter("Мы снова увидели тракт.[^путь] Вечерело.^[Последняя сноска.]")
        let book = try EBOOK(metadata: .init(title: "Проверка примечаний", authors: ["Swift Ebook"], language: "ru"))
            .addingChapter(id: "a", title: "Переправа", blocks: first)
            .addingChapter(id: "b", title: "Возвращение", blocks: second)
        let epub = try EPUB(data: book.data(as: .epub), linkValidation: .onOpen)
        let fb2 = try FB2(data: book.fb2().data())
        let convertedEPUB = try EBOOK(fb2: fb2).epub()
        let convertedFB2 = try EBOOK(epub: epub).fb2()
        for (index, id) in ["a", "b"].enumerated() {
            let epubNotes = try links(epub.xhtml(resourceID: id).blocks).map { try epub.resolveNote($0, from: id) }
            let fb2Notes = try links(fb2.mainSections[index].paragraphs).map { try fb2.resolveNote($0) }
            let fromFB2 = try links(convertedEPUB.xhtml(resourceID: id).blocks).map {
                try convertedEPUB.resolveNote($0, from: id)
            }
            let fromEPUB = try links(convertedFB2.mainSections[index].paragraphs).map {
                try convertedFB2.resolveNote($0)
            }
            for notes in [epubNotes, fb2Notes, fromFB2, fromEPUB] {
                #expect(
                    notes.map(\.note.kind)
                        == (index == 0 ? [.footnote, .footnote, .endnote, .footnote] : [.endnote, .footnote])
                )
                #expect(notes.allSatisfy { $0.backlinks.count == 1 })
                #expect(
                    notes.first { $0.note.kind == .endnote }?.note.blocks.map(\.plainText) == [
                        "Справка. Старинная дорога.", "Второй абзац.",
                    ]
                )
            }
        }
        if let path = ProcessInfo.processInfo.environment["SWIFT_EBOOK_NOTE_SAMPLES"] {
            let directory = URL(fileURLWithPath: path)
            try epub.write(to: directory.appendingPathComponent("Notes.epub"))
            try fb2.write(to: directory.appendingPathComponent("Notes.fb2"))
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
