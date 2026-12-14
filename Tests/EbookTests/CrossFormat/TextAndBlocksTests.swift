import EBOOK
import EPUB
import FB2
import Foundation
import Testing

private func sampleText() throws -> EBOOK {
    let root = try EBOOK.Element.parse(
        Data(
            """
            <html xmlns="http://www.w3.org/1999/xhtml"><head><title>Москва</title></head>
            <body><p>📚 Москва и Москва2. Мо<strong>сква</strong>!</p>
            <p>café   <em>au</em> lait. café</p><p hidden="">Москва</p>
            <p><img src="m.png" alt="Карта"/></p><script>Москва</script></body></html>
            """.utf8
        )
    )
    return EBOOK(
        metadata: .init(title: "Москва", authors: ["Ada"], language: "ru"),
        documents: [
            .init(id: "main", title: "Main", root: root),
            .init(
                id: "notes",
                title: "Notes",
                readingOrder: .nonLinear,
                content: [.element(.init(.p, text: "Москва"))]
            ),
        ]
    )
}

@Test
func searchReturnsUTF16OffsetsContextAndVisibleContent() throws {
    let book = try sampleText()
    let results = try book.search("москва", options: [.wholeWords, .caseInsensitive], contextLength: 2)
    #expect(results.count == 2)
    #expect(results.first?.range == NSRange(location: 3, length: 6))
    #expect(results.first?.context == "📚 Москва и")
    #expect(results.last?.text == "Москва")
    #expect(results.last?.chapterTitle == "Main")
    #expect(try book.search("Москва", in: "notes").map(\.chapterID) == ["notes"])
    #expect(try book.search("Москва", options: [.includingSupplementary]).count == 4)
    #expect(try book.search("CAFE", options: [.caseInsensitive, .diacriticInsensitive]).count == 2)
    #expect(try book.search(#"Москва\d"#, options: [.regularExpression]).first?.text == "Москва2")
    #expect(try book.search("[", options: []).isEmpty)
    #expect(throws: (any Error).self) { try book.search("[", options: [.regularExpression]) }
    #expect(throws: EBOOK.SearchError.emptyQuery) { try book.search("") }
    #expect(throws: EBOOK.Failure.unknownDocument("no")) { try book.search("x", in: "no") }
}

@Test
func replacesAcrossMarkupAndPreservesAttributesAndUnrelatedText() throws {
    let book = try sampleText()
    let changed = try book.replacingText("Москва", with: "Казань", options: [.wholeWords])
        .replacingText("cafe au", with: "чай", options: [.diacriticInsensitive])
        .replacingText("Карта", with: "План & вид")
    #expect(changed.plainText() == "📚 Казань и Москва2. Казань!\nчай lait. café\nПлан & вид")
    #expect(try changed.xpath("//xhtml:strong", in: "main").count == 1)
    #expect(try changed.xpath("//xhtml:img/@src", in: "main").first?.value == "m.png")
    #expect(try changed.xpath("//xhtml:title", in: "main").first?.value == "Москва")
    #expect(try changed.xpath("//xhtml:script", in: "main").first?.value == "Москва")
    #expect(changed.documents.last?.plainText() == "Москва")
    #expect(
        try book.documents[0].replacingText("cafe", with: "X", options: [.diacriticInsensitive]).plainText().contains(
            "X au lait. X"
        )
    )
    #expect(throws: EBOOK.SearchError.structuralBoundary(chapterID: "main")) {
        try book.replacingText("!\ncafé", with: "?")
    }
    #expect(book.plainText().contains("Москва!"))
}

@Test
func statisticsCountVisibleTextOnly() throws {
    let book = try sampleText()
    let stats = book.statistics
    #expect(stats.wordCount == 9)
    #expect(stats.chapterCount == 1)
    #expect(stats.illustrationCount == 1)
    #expect(stats.paragraphCount == 3)
    #expect(stats.characterCount == book.plainText().count)
    #expect(stats.readingTime(wordsPerMinute: 60) == 9)
    #expect(stats == book.documents.first?.statistics)
}

@Test
func typedTagsAndAttributesRoundTripCustomNames() throws {
    var link = EBOOK.Element(.a, text: "Map", attributes: [.href: "a.xhtml", .class: "map", .xmlLang: "ru"])
    link.attributes[.href] = "#new"
    link.attributes[MarkupAttribute(rawValue: "data-index")] = "1"
    let raw = EBOOK.Element("custom", children: [.element(link)])
    let parsed = try EBOOK.Element.parse(raw.data())
    #expect(parsed.tag.rawValue == "custom")
    #expect(parsed[child: .a]?.attributes[.href] == "#new")
    #expect(parsed[child: .a]?.attributes["data-index"] == "1")
    #expect(parsed[child: .a]?.attributes[.class] == "map")
    #expect(parsed[child: .a]?.attributes["xml:lang"] == "ru")
    #expect(MarkupTag.textAuthor.rawValue == "text-author")
    #expect(MarkupTag.h4.headingLevel == 4)
}

@Test
func authorsAndReadsSharedBlocksAcrossFormats() throws {
    let poem = BookBlock.poem(
        stanzas: [[.init(content: [.text("First verse")]), .init(content: [.text("Second verse")])]],
        title: [.text("Song")],
        authors: [.init(content: [.text("Ada")])]
    )
    let table = BookBlock.table(rows: [[.init([.text("Name")], isHeader: true)], [.init([.text("Map")])]])
    let list = BookBlock.list(
        ordered: true,
        items: [[.paragraph("Item"), .list(ordered: false, items: [[.paragraph("Nested")]])]],
        start: 3
    )
    let book = try EBOOK.Builder(title: "Atlas", authors: ["Ada"], language: .english)
        .addChapter(id: "one", title: "First") {
            BookBlock.heading("Opening", level: 2)
            BookBlock.paragraph([.text("Read "), .bold([.text("this")])])
            BookBlock.quote([.paragraph("Quoted")])
            list
            poem
            table
            for number in 1...2 { BookBlock.paragraph("Line \(number)") }
            if true { BookBlock.separator }
            BookBlock.code("a < b")
        }.build()
    let doc = try #require(book.documents.first)
    #expect(doc.blocks.count == 10)
    #expect(doc.blocks.contains(poem))
    #expect(doc.blocks.contains(table))
    #expect(doc.blocks.contains(list))
    #expect(try doc.replacingBlocks(doc.blocks).blocks == doc.blocks)
    #expect(try book.epub().blocks(in: "one") == doc.blocks)
    let fb2 = try book.fb2()
    let blocks = try fb2.blocks(in: .init(bodyIndex: 0, sectionIndices: [0]))
    #expect(blocks.contains(poem))
    #expect(blocks.contains(table))
    #expect(blocks.map(\.plainText).contains("3. Item"))
    #expect(try EBOOK(fb2: fb2).documents.first?.blocks.contains(poem) == true)
    #expect(throws: RichTextError.invalidHeadingLevel(7)) { try doc.replacingBlocks([.heading("Bad", level: 7)]) }
}

@Test
func structuredSectionImagesRetainLinks() throws {
    let blocks: [BookBlock] = [
        .section(id: "part", blocks: [.heading("Part"), .image(source: "map.png", alternativeText: "Map")])
    ]
    let book = try EBOOK.Builder(title: "Book", authors: ["A"]).addChapter(id: "a", title: "A", blocks: blocks).build()
    #expect(book.chapters.first?.blocks == [.heading("A")] + blocks)
    #expect(book.chapters.first?.blocks.last?.plainText == "Part\nMap")
}

@Test
func replacementsRetainNestedFormattingAndRejectCellBoundaries() throws {
    let root = try EBOOK.Element.parse(
        Data(
            """
            <html xmlns="http://www.w3.org/1999/xhtml"><body>
            <p><strong id="s">One <em>two  </em></strong> three, one two three.</p>
            <table><tr><td>red </td>  <td>blue</td></tr></table>
            </body></html>
            """.utf8
        )
    )
    let source = EBOOK.Document(id: "test", title: "Test", root: root)
    let edited = try source.replacingText("one two three", with: "📘", options: [.caseInsensitive])
    #expect(edited.plainText() == "📘, 📘.\nred blue")
    #expect(try edited.root.xpath("//xhtml:strong[@id='s']").first?.value == "📘")
    #expect(try edited.root.xpath("//xhtml:strong/xhtml:em").count == 1)
    #expect(throws: EBOOK.SearchError.structuralBoundary(chapterID: "test")) {
        try source.replacingText("red blue", with: "green")
    }
}
