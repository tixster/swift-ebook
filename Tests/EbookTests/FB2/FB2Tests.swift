import FB2
import Foundation
import Testing
import ZIPFoundation

private let png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII="

private let sample = """
    <?xml version="1.0" encoding="UTF-8"?>
    <?xml-stylesheet type="text/css" href="https://example.com/book.css"?>
    <fb:FictionBook xmlns:fb="http://www.gribuser.ru/xml/fictionbook/2.0" xmlns:link="http://www.w3.org/1999/xlink">
      <fb:stylesheet type="text/css"><![CDATA[p { color: red; }]]></fb:stylesheet>
      <fb:description>
        <fb:title-info>
          <fb:genre>sf</fb:genre>
          <fb:author><fb:first-name>Анна</fb:first-name><fb:last-name>Иванова</fb:last-name></fb:author>
          <fb:book-title xml:lang="ru"><![CDATA[Исходное название]]></fb:book-title>
          <fb:keywords>книга, тест</fb:keywords>
          <fb:coverpage><fb:image link:href="#cover.png"/></fb:coverpage>
          <fb:lang>ru</fb:lang>
        </fb:title-info>
        <fb:document-info>
          <fb:author><fb:nickname>editor</fb:nickname></fb:author>
          <fb:date value="2026-12-06">6 декабря</fb:date>
          <fb:id>fixture-1</fb:id>
          <fb:version>1.0</fb:version>
        </fb:document-info>
      </fb:description>
      <fb:body>
        <fb:section id="section-1">
          <fb:p>До <fb:emphasis>важного</fb:emphasis><!-- comment --> после <![CDATA[<примера>]]>.</fb:p>
          <fb:image xmlns:x="http://www.w3.org/1999/xlink" x:href="#cover.png" alt="A&#x9;B"/>
          <fb:image link:href="https://example.com/remote.png"/>
        </fb:section>
      </fb:body>
      <fb:binary id="cover.png" content-type="image/png">
        \(png.prefix(40))
        \(png.dropFirst(40))
      </fb:binary>
    </fb:FictionBook>
    """

@Test func editsTitleAndPreservesMetadataContentAndResources() throws {
    var book = try FB2(data: Data(sample.utf8))
    let expectedPNG = try #require(Data(base64Encoded: png))
    #expect(book.title == "Исходное название")
    #expect(book.language == "ru")
    #expect(book.authors.first?.firstName == "Анна")
    #expect(book.authors.first?.lastName == "Иванова")
    #expect(book.metadata.authors == ["Анна Иванова"])
    #expect(book.metadata.languages == ["ru"])
    #expect(book.coverImageReferences == ["#cover.png"])
    #expect(book.imageReferences == ["#cover.png", "https://example.com/remote.png"])
    #expect(book.resources.first?.mediaType == "image/png")
    #expect(try book.resourceData(id: "cover.png") == expectedPNG)

    let updatedTitle = "Новое <название> & текст\r\n"
    try book.replaceTitle(with: updatedTitle)
    let data = try book.data()
    let output = String(decoding: data, as: UTF8.self)
    let reopened = try FB2(data: data)

    #expect(reopened.title == updatedTitle)
    #expect(reopened.authors == book.authors)
    #expect(reopened.coverImageReferences == book.coverImageReferences)
    #expect(reopened.imageReferences == book.imageReferences)
    #expect(try reopened.resourceData(id: "cover.png") == expectedPNG)
    #expect(output.contains(#"<fb:book-title xml:lang="ru">"#))
    #expect(try reopened.xpath("//@alt").contains { $0.value == "A\tB" })
    #expect(output.contains("<fb:keywords>книга, тест</fb:keywords>"))
    #expect(output.contains("До <fb:emphasis>важного</fb:emphasis><!-- comment --> после &lt;примера&gt;."))
    #expect(output.contains("<?xml-stylesheet"))
    #expect(output.contains("p { color: red; }"))
}

@Test func opensUTF16AndDefaultNamespace() throws {
    let input = sample.replacingOccurrences(of: "UTF-8", with: "UTF-16")
        .replacingOccurrences(of: "xmlns:fb=", with: "xmlns=")
        .replacingOccurrences(of: "fb:", with: "")
    let encoded = try #require(input.data(using: .utf16))
    let book = try FB2(data: encoded)
    #expect(book.title == "Исходное название")
    #expect(try FB2(data: book.data()).coverImageReferences == ["#cover.png"])
}

@Test func writesXMLAndZIPAndOpensEachFromURL() throws {
    var book = try FB2(data: Data(sample.utf8))
    try book.replaceTitle(with: "Название из файла")
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    let plain = directory.appendingPathComponent("book.fb2")
    let zipped = directory.appendingPathComponent("book.fb2.zip")
    try book.write(to: plain)
    try book.write(to: zipped, container: .zip)
    #expect(try FB2(contentsOf: plain).title == book.title)
    #expect(try FB2(contentsOf: zipped).title == book.title)
    #expect(try FB2(data: book.data(container: .zip)).title == book.title)
}

@Test func requiresExplicitSelectionForAnArchiveWithMultipleBooks() throws {
    let archive = try Archive(accessMode: .create)
    for (path, title) in [("folder/a.FB2", "Первая"), ("b.fb2", "Вторая"), ("notes.txt", "Пропустить")] {
        var book = try FB2(data: Data(sample.utf8))
        try book.replaceTitle(with: title)
        let data = try book.data()
        try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count)) { position, size in
            let offset = Int(position)
            return data.subdata(in: offset..<offset + size)
        }
    }
    let data = try #require(archive.data)
    #expect(throws: FB2.Failure.archiveSelectionRequired(["b.fb2", "folder/a.FB2"])) {
        try FB2(data: data)
    }
    let selected = try FB2(data: data, archiveEntry: "b.fb2")
    #expect(selected.title == "Вторая")
}

@Test func reportsUnresolvedImagesInRecoveryAndRejectsTheSameIssueOnWrite() throws {
    let data = Data(sample.replacingOccurrences(of: "x:href=\"#cover.png\"", with: "x:href=\"#absent\"").utf8)
    let recovered = try FB2(data: data, mode: .recovery)
    let diagnostic = try #require(recovered.diagnostics.first)
    #expect(diagnostic.code == .unresolvedImage)
    #expect(diagnostic.reference == "#absent")
    #expect(recovered.imageReferences.first == "#absent")
    #expect(throws: FB2.Failure.invalidBook(recovered.diagnostics)) { try FB2(data: data) }
    #expect(throws: FB2.Failure.invalidBook(recovered.diagnostics)) { try recovered.data() }
}

@Test func rejectsMalformedXMLInBothModes() {
    let data = Data("<FictionBook>".utf8)
    #expect(throws: FB2.Failure.self) { try FB2(data: data) }
    #expect(throws: FB2.Failure.self) { try FB2(data: data, mode: .recovery) }
}

@Test(arguments: [String.Encoding.utf8, .utf16, .utf16BigEndian, .utf32])
func rejectsDeclaredEntitiesBeforeTextCanBeLost(encoding: String.Encoding) throws {
    let prolog = """
        <!DOCTYPE fb:FictionBook [
          <!-- <!ENTITY ignored "comment"> -->
          <!ENTITY detail "Declared text">
        ]>
        """
    let input =
        sample
        .replacingOccurrences(of: #"<?xml version="1.0" encoding="UTF-8"?>"#, with: prolog)
        .replacingOccurrences(of: "Исходное название", with: "&detail;")
        .replacingOccurrences(of: "<![CDATA[&detail;]]>", with: "&detail;")
    let data = try #require(input.data(using: encoding))
    for mode in [FB2.ReadingMode.strict, .recovery] {
        #expect(throws: FB2.Failure.unsupportedXMLEntityDeclaration(line: 3, column: 3)) {
            try FB2(data: data, mode: mode)
        }
    }
}

@Test func allowsExternalDoctypeCommentsAndBuiltInXMLReferences() throws {
    let input = sample.replacingOccurrences(
        of: "<?xml-stylesheet",
        with: """
            <!-- <!ENTITY ignored "comment"> -->
            <!DOCTYPE fb:FictionBook SYSTEM "https://example.invalid/book.dtd">
            <?xml-stylesheet
            """
    ).replacingOccurrences(of: "<![CDATA[Исходное название]]>", with: "A &amp; B &#x1F4D6;")
    let book = try FB2(data: Data(input.utf8))
    #expect(book.title == "A & B 📖")
    #expect(try FB2(data: book.data()).title == book.title)
}

@Test func diagnosesMissingDocumentIDAndDuplicateContentIDs() throws {
    let malformed =
        sample
        .replacingOccurrences(of: "<fb:id>fixture-1</fb:id>", with: "")
        .replacingOccurrences(of: "<fb:p>До", with: #"<fb:p id="section-1">До"#)
        .replacingOccurrences(of: #"alt="A&#x9;B""#, with: #"alt="A&#x9;B" id="cover.png""#)
    let input = Data(malformed.utf8)
    let book = try FB2(data: input, mode: .recovery)
    #expect(book.diagnostics.map(\.code) == [.missingElement, .duplicateContentID, .duplicateContentID])
    #expect(book.diagnostics.first?.path == "/FictionBook/description/document-info/id")
    #expect(book.diagnostics.dropFirst().map(\.reference) == ["section-1", "cover.png"])
    #expect(book.title == "Исходное название")
    #expect(throws: FB2.Failure.invalidBook(book.diagnostics)) { try FB2(data: input) }
    #expect(throws: FB2.Failure.invalidBook(book.diagnostics)) { try book.data() }
}

@Test func authorsAndPreservesFB2BodyAndSectionDetails() throws {
    var book = try fb2WithBodyDetails()
    try book.replaceTitle(with: "Renamed book")
    let reopened = try FB2(data: book.data(container: .zip))
    #expect(reopened.title == "Renamed book")
    #expect(reopened.textBodies == book.textBodies)
    #expect(reopened.stylesheets == [.css(#"p[style="opening"] { color: red; } /* A & B */"#)])
    let attachment = try reopened.attachment(id: "data")
    #expect(attachment.data == Data([0, 127, 255]))
    #expect(attachment.mediaType == "application/octet-stream")
    #expect(try reopened.resourceData(id: "empty").isEmpty)

    let body = try #require(reopened.textBodies.first)
    let noteBody = try #require(reopened.textBodies.last)
    #expect(body.language == "ru")
    #expect(body.leadingImage?.href == "#cover.png")
    #expect(body.title.map(\.plainText) == ["Book heading", "Second line"])
    #expect(body.formattedTitle?.language == "en")
    #expect(
        body.formattedTitle?.lines == [
            .paragraph(.init(content: [.bold([.text("Book heading")])])),
            .emptyLine,
            .paragraph(.init(content: [.text("Second line")])),
        ]
    )
    #expect(body.epigraphs.first?.authors.first?.plainText == "Epigraph author")
    #expect(noteBody.name == "notes")
    #expect(noteBody.language == "en")
    #expect(noteBody.title.first?.plainText == "Notes")
    #expect(noteBody.sections.map(\.id) == ["manual-note", "note-detail"])

    let section = try #require(body.sections.first)
    #expect(section.language == "en")
    #expect(section.formattedTitle?.lines == [.paragraph(.init(content: [.italic([.text("Chapter")])])), .emptyLine])
    #expect(section.leadingImage?.alternativeText == "Chapter image")
    #expect(section.annotation?.language == "fr")
    guard case let .richParagraph(content, _)? = section.annotation?.blocks.first,
        case let .element(reference)? = content.last
    else {
        Issue.record("Expected a generated footnote link in the section annotation")
        return
    }
    let note = try reopened.resolveNote(reference)
    #expect(note.note.blocks.first?.plainText == "Note from the annotation.")
    #expect(note.backlinks.first?.target.anchor == "note-ref-2")
    #expect(section.epigraphs.first?.id == "section-epigraph")
    #expect(section.blocks.first == section.leadingImage.map(FB2.Section.Block.imageReference))
    #expect(section.contentBlocks.count == 1)
}

private func fb2WithBodyDetails() throws -> FB2 {
    let original = try FB2(data: Data(sample.utf8))
    let description = try #require(original.description)
    let epigraph = FB2.Epigraph(
        blocks: [.paragraph(.init(content: [.italic([.text("Epigraph text")])])), .emptyLine],
        authors: [.init(content: [.text("Epigraph author")])]
    )
    let note = Note(id: "detail", blocks: [.init(content: [.text("Note from the annotation.")])])
    let section = FB2.Section(
        id: "chapter",
        title: "Plain fallback",
        content: .blocks([.paragraph("Chapter text")]),
        formattedTitle: .init([.paragraph(.init(content: [.italic([.text("Chapter")])])), .emptyLine]),
        language: "en",
        epigraphs: [.init(blocks: epigraph.blocks, id: "section-epigraph", authors: epigraph.authors)],
        leadingImage: .init(href: "#cover.png", alternativeText: "Chapter image"),
        annotation: .init(
            blocks: [.richParagraph([.text("À propos "), note.reference()])],
            id: "intro",
            language: "fr"
        )
    )
    return try FB2(
        description: description,
        body: .init(
            sections: [section],
            title: .init(
                [
                    .paragraph(.init(content: [.bold([.text("Book heading")])])),
                    .emptyLine,
                    .paragraph(.init(content: [.text("Second line")])),
                ],
                language: "en"
            ),
            language: "ru",
            epigraphs: [epigraph],
            leadingImage: .init(href: "#cover.png", id: "opening-image")
        ),
        notesBody: .init(
            sections: [.init(id: "manual-note", content: .blocks([.paragraph("Manual note")]))],
            title: .init([.paragraph(.init(content: [.text("Notes")]))]),
            language: "en"
        ),
        stylesheets: [.css(#"p[style="opening"] { color: red; } /* A & B */"#)],
        attachments: [
            .init(id: "cover.png", mediaType: MediaType.png, data: try original.resourceData(id: "cover.png")),
            .init(id: "data", mediaType: "application/octet-stream", data: Data([0, 127, 255])),
            .init(id: "empty", mediaType: "application/octet-stream", data: Data()),
            .init(id: "note-ref", mediaType: "application/octet-stream", data: Data([1])),
        ]
    )
}

@Test func createsFB2WithNestedSectionsCoverAndIllustration() throws {
    let book = try makeNewFB2()
    let output = try book.data()
    let xml = String(decoding: output, as: UTF8.self)
    #expect(xml.contains("<date value=\"1970-01-01\">1970-01-01</date>"))
    #expect(xml.contains("<section><title><p>Часть I</p></title><section>"))
    #expect(xml.contains("<p>Текст &lt;с углами&gt; &amp; знаком.</p>"))
    #expect(xml.contains("alt=\"Обложка &amp; рисунок\""))
    let reopened = try FB2(data: book.data(container: .zip))
    #expect(reopened.title == "Новая <книга> & текст")
    #expect(reopened.metadata.authors == ["Анна Иванова", "Второй автор"])
    #expect(reopened.coverImageReferences == ["#image-1"])
    #expect(reopened.imageReferences == ["#image-2"])
    #expect(try reopened.resourceData(id: "image-2") == Data(base64Encoded: png))
}

@Test func rejectsAnUnknownFB2Genre() {
    #expect(throws: FB2.CreationError.unknownGenre("invented")) {
        try FB2(
            title: "Книга",
            language: "ru",
            authors: [.init(nickname: "Автор")],
            sections: [.init(content: .blocks([.paragraph("Текст")]))],
            genres: ["invented"]
        )
    }
}

@Test(arguments: [
    "adv_indian", "det_maniac", "love", "prose", "prose_contemporary", "sci_business", "sci_psychology", "sf_epic",
])
func preservesOlderFB2GenreCodesWithoutUsingThemForNewBooks(genre: String) throws {
    let input = Data(
        sample.replacingOccurrences(of: "<fb:genre>sf</fb:genre>", with: "<fb:genre>\(genre)</fb:genre>").utf8
    )
    var book = try FB2(data: input)
    try book.replaceTitle(with: "Renamed book")
    let reopened = try FB2(data: book.data())
    #expect(reopened.description?.titleInfo?.genres == [.init(genre)])
    #expect(throws: FB2.CreationError.unknownGenre(genre)) {
        try FB2(
            description: #require(reopened.description),
            sections: [.init(content: .blocks([.paragraph("Text")]))]
        )
    }
}

#if os(macOS) || os(Linux)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_FB2_SCHEMA"] != nil))
    func authoredFB2BodyAndResourcesPassPinnedXSD() throws {
        var book = try fb2WithBodyDetails()
        try book.replaceTitle(with: "Renamed book")
        try validateFB2AgainstPinnedSchema(book)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_FB2_SCHEMA"] != nil), arguments: [false, true])
    func fb2OutputValidatesAgainstPinnedSchema(created: Bool) throws {
        var book = try created ? makeNewFB2() : FB2(data: Data(sample.utf8))
        if !created { try book.replaceTitle(with: "Проверка <XSD>") }
        try validateFB2AgainstPinnedSchema(book)
    }

    private func validateFB2AgainstPinnedSchema(_ book: FB2) throws {
        let schema = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_FB2_SCHEMA"])
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("book.fb2")
        try book.write(to: output)

        let validator = Process()
        validator.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        validator.arguments = ["xmllint", "--nonet", "--noout", "--schema", schema, output.path]
        try validator.run()
        validator.waitUntilExit()
        #expect(validator.terminationStatus == 0)
    }
#endif

private func makeNewFB2() throws -> FB2 {
    let image = FB2.Image(
        data: try #require(Data(base64Encoded: png)),
        mediaType: MediaType.png,
        alternativeText: "Обложка & рисунок"
    )
    return try FB2(
        title: "Новая <книга> & текст",
        language: "ru",
        authors: [.init(firstName: "Анна", lastName: "Иванова"), .init(nickname: "Второй автор")],
        sections: [
            .init(
                title: "Часть I",
                content: .sections([
                    .init(
                        title: "Глава",
                        content: .blocks([.paragraph("Текст <с углами> & знаком."), .image(image), .emptyLine])
                    )
                ])
            )
        ],
        cover: image,
        genres: ["sf", "prose_classic"],
        identifier: "new-fb2",
        createdAt: Date(timeIntervalSince1970: 0)
    )
}

private func temporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    return directory
}

private func complexStructuredFB2() throws -> (FB2, FB2.Poem, FB2.Table, FB2.Citation) {
    let poem = FB2.Poem(
        parts: [
            .subtitle(.init(content: [.text("I")])),
            .stanza(
                .init(
                    verses: [.init(content: [.bold([.italic([.text("A verse")])])], attributes: ["id": "verse"])],
                    title: .init([.emptyLine, .paragraph(.init(content: [.text("Stanza")]))]),
                    language: "en"
                )
            ),
        ],
        id: "poem",
        language: "en",
        title: .init([.paragraph(.init(content: [.text("A poem")]))]),
        epigraphs: [
            .init(blocks: [.citation(.init(blocks: [.paragraph(.init(content: [.italic([.text("Epigraph")])]))]))])
        ],
        authors: [.init(content: [.text("Poet")])],
        date: .init("Leap day", value: "2024-02-29+03:00")
    )
    let note = Note(id: "table-note", blocks: [.init(content: [.text("Source")])])
    let table = FB2.Table(
        rows: [
            .init(cells: [.init(.header, text: .init(content: [note.reference()]), columnSpan: 2)], alignment: .center),
            .init(cells: [
                .init(
                    text: .init(content: [.link(to: "#verse", [.text("Verse")])], attributes: ["id": "note-ref"]),
                    rowSpan: 2
                ),
                .init(text: .init(content: [.italic([.text("Value")])]), alignment: .right, verticalAlignment: .bottom),
            ]),
            .init(cells: [.init(text: .init(content: [.text("Next row")]))]),
        ],
        id: "table",
        style: "ledger"
    )
    let cite = FB2.Citation(
        blocks: [.poem(poem), .emptyLine, .table(table)],
        authors: [.init(content: [.text("Editor")])]
    )
    let book = try makeStructuredFB2([.citation(cite), .paragraph("After")])
    return (book, poem, table, cite)
}

@Test func createsStructuredFB2BlocksAndResolvesNotesFromCells() throws {
    let (created, poem, table, cite) = try complexStructuredFB2()
    let reopened = try FB2(data: created.data(container: .zip))
    let blocks = try #require(reopened.textSection(id: "chapter")).blocks
    guard case let .citation(parsed) = blocks.first,
        case let .table(parsedTable) = parsed.blocks.last,
        case let .element(reference) = parsedTable.rows.first?.cells.first?.text.content.first
    else {
        Issue.record("Expected a citation with a table and a typed note reference")
        return
    }
    #expect(parsed.blocks.first == .poem(poem))
    #expect(parsed.blocks[1] == .emptyLine)
    #expect(parsed.authors == cite.authors)
    #expect(parsedTable.rows.first?.alignment == .center)
    #expect(parsedTable.rows.first?.cells.first?.kind == .header)
    #expect(parsedTable.rows.first?.cells.first?.columnSpan == 2)
    #expect(parsedTable.rows[1] == table.rows[1])
    #expect(parsedTable.style == table.style)
    #expect(reference.linkRole == .noteReference)
    #expect(try reopened.resolveNote(reference).backlinks.map(\.target.anchor) == ["note-ref-2"])
}

@Test func editsStructuredBlocksInPrefixedFB2AndRollsBackBrokenLinks() throws {
    let source = try FB2(data: Data(structuredFB2Fixture.utf8))
    var book = source
    let section = try #require(book.textSection(id: "section-1"))
    let original = section.blocks
    guard case var .poem(poem) = original[3], case var .citation(cite) = original[4],
        case var .table(table) = original[5]
    else {
        Issue.record("Expected the poem, citation, and table in their original order")
        return
    }
    let pngBytes = try book.resourceData(id: "cover.png")
    let initialBytes = try book.data()
    let anchor = poem.id
    poem.id = "renamed"
    #expect(throws: FB2.Failure.self) { try book.replacePoem(in: section.location, at: 3, with: poem) }
    #expect(try book.data() == initialBytes)
    poem.id = anchor
    poem.authors.append(.init(content: [.text("Second poet")]))
    cite.authors.append(.init(content: [.bold([.text("Second author")])]))
    table.rows[0].cells[0].verticalAlignment = .bottom
    #expect(table.rows[0].cells[0].columnSpan?.rawValue == "+123456789012345678901")

    try book.replacePoem(in: section.location, at: 3, with: poem)
    try book.replaceCitation(in: section.location, at: 4, with: cite)
    try book.replaceTable(in: section.location, at: 5, with: table)
    #expect(try source.data() == initialBytes)
    let output = try book.data()
    let reopened = try FB2(data: output)
    let updated = try #require(reopened.textSection(id: "section-1")).blocks
    #expect(updated == Array(original.prefix(3)) + [.poem(poem), .citation(cite), .table(table)])
    #expect(reopened.metadata == book.metadata)
    #expect(try reopened.resourceData(id: "cover.png") == pngBytes)
    #expect(reopened.imageReferences == book.imageReferences)
    #expect(reopened.linkDiagnostics.isEmpty)
    #expect(String(decoding: output, as: UTF8.self).contains("<!-- comment -->"))
}

@Test func replacesTableInNestedSectionWithoutID() throws {
    var book = try FB2(
        title: "Book",
        language: "en",
        authors: [.init(nickname: "Author")],
        sections: [
            .init(
                content: .sections([
                    .init(content: .blocks([.paragraph("First")])),
                    .init(
                        content: .blocks([
                            .table(.init(rows: [.init(cells: [.init(text: .init(content: [.text("Old")]))])]))
                        ])
                    ),
                ])
            )
        ]
    )
    let section = try #require(book.textBodies.first?.sections.first?.sections.last)
    #expect(section.id == nil)
    #expect(section.location.bodyIndex == 0)
    #expect(section.location.sectionIndices == [0, 1])
    let replacement = FB2.Table(rows: [.init(cells: [.init(text: .init(content: [.text("New")]))])])
    try book.replaceTable(in: section.location, at: 0, with: replacement)
    let reopened = try FB2(data: book.data())
    let children = try #require(reopened.textBodies.first?.sections.first?.sections)
    #expect(children[0].paragraphs.first?.plainText == "First")
    #expect(children[1].blocks == [.table(replacement)])
}

@Test func diagnosesMalformedFB2BlocksInStrictAndRecoveryModes() throws {
    let malformed = structuredFB2Fixture.replacingOccurrences(of: "<fb:v>Verse</fb:v>", with: "")
        .replacingOccurrences(of: "colspan=\"+123456789012345678901\"", with: "colspan=\"1.5\"")
    let data = Data(malformed.utf8)
    let recovered = try FB2(data: data, mode: .recovery)
    #expect(recovered.diagnostics.map(\.code) == [.invalidBlockStructure, .invalidBlockAttribute])
    #expect(recovered.diagnostics.last?.path.hasSuffix("/th[1]/@colspan") == true)
    #expect(recovered.textSection(id: "section-1")?.blocks.count == 6)
    #expect(throws: FB2.Failure.invalidBook(recovered.diagnostics)) { try FB2(data: data) }
    #expect(throws: FB2.Failure.invalidBook(recovered.diagnostics)) { try recovered.data() }
    #expect(throws: FB2.Failure.self) { try makeStructuredFB2([.table(.init(rows: [.init(cells: [])]))]) }
    #expect(throws: FB2.Failure.self) {
        try makeStructuredFB2([
            .poem(
                .init(
                    parts: [.stanza(.init(verses: [.init(content: [.text("Verse")])]))],
                    date: .init("Invalid leap day", value: "2025-02-29")
                )
            )
        ])
    }
}

#if os(macOS) || os(Linux)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_FB2_SCHEMA"] != nil))
    func structuredFB2BlocksPassPinnedXSD() throws {
        let (created, _, _, _) = try complexStructuredFB2()
        var existing = try FB2(data: Data(structuredFB2Fixture.utf8))
        let section = try #require(existing.textSection(id: "section-1"))
        let blocks = section.blocks
        guard case var .poem(poem) = blocks[3], case var .citation(cite) = blocks[4], case var .table(table) = blocks[5]
        else {
            Issue.record("Expected a poem, citation, and table at the end of the section")
            return
        }
        poem.date = .init("First of January", value: "2026-01-01")
        cite.authors.append(.init(content: [.text("Editor")]))
        table.rows[0].cells[0].text = .init(content: [.italic([.text("New heading")])])
        try existing.replacePoem(in: section.location, at: 3, with: poem)
        try existing.replaceCitation(in: section.location, at: 4, with: cite)
        try existing.replaceTable(in: section.location, at: 5, with: table)
        try validateFB2AgainstPinnedSchema(created)
        try validateFB2AgainstPinnedSchema(existing)
    }
#endif

private func makeStructuredFB2(_ blocks: [FB2.Section.Block]) throws -> FB2 {
    try FB2(
        title: "Book",
        language: "en",
        authors: [.init(nickname: "Author")],
        sections: [
            .init(id: "chapter", title: "Chapter", blocks: blocks)
        ]
    )
}

private let structuredFB2Fixture = sample.replacingOccurrences(
    of: "</fb:section>",
    with: """
        <fb:poem id="poem" xml:lang="en"><fb:stanza><fb:v>Verse</fb:v></fb:stanza></fb:poem>
        <fb:cite id="quote"><fb:p><fb:a link:href="#poem" link:type="simple"><fb:style><fb:strong>Poem</fb:strong></fb:style></fb:a></fb:p></fb:cite>
        <fb:table id="table"><fb:tr align=" center "><fb:th colspan="+123456789012345678901">Heading</fb:th></fb:tr></fb:table>
        </fb:section>
        """
)
