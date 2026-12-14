import EBOOK
import EPUB
import FB2
import Foundation
import Testing
import ZIPFoundation

private func sample(_ body: String) throws -> EBOOK {
    let root = try EBOOK.Element.parse(
        Data(
            """
            <html xmlns="http://www.w3.org/1999/xhtml"><head><title>Hidden</title></head><body>\(body)</body></html>
            """.utf8
        )
    )
    return EBOOK(
        metadata: .init(title: "Книга", authors: ["Анна"], language: "ru", identifier: "id"),
        documents: [.init(id: "one", title: "Начало", path: "text/one.xhtml", root: root)]
    )
}

@Test(arguments: [EBOOK.Format.epub, .fb2(.xml), .fb2(.zip)])
func detectsAndReadsBooksWithoutExtensions(_ format: EBOOK.Format) throws {
    let image = Data([1, 2, 3])
    let book = try sample("<p>Текст</p>")
        .addingIllustration(
            id: "map",
            data: image,
            mediaType: .png,
            path: "images/map.png",
            to: "one",
            alternativeText: "Карта"
        )
        .settingCover(resourceID: "map")
    let result = try book.convert(to: format)
    #expect(result.warnings.isEmpty)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try result.write(to: url)
    #expect(try EBOOK.detectFormat(of: url) == format)
    #expect(try EBOOK.detectFormat(of: result.data) == format)
    #expect(try EBOOK.readMetadata(from: url).title == "Книга")
    #expect(try EBOOK.readCover(from: url) == image)
    #expect(try EBOOK(data: result.data).coverData() == image)
    #expect(try EBOOK(contentsOf: url).plainText().contains("Текст"))
}

@Test
func rejectsUnrecognizedXMLAndArchives() throws {
    #expect(throws: EBOOK.Failure.unknownFormat) { try EBOOK.detectFormat(of: Data("<FictionBook/>".utf8)) }
    let archive = try Archive(accessMode: .create)
    let bytes = try #require(archive.data)
    #expect(throws: EBOOK.Failure.unknownFormat) { try EBOOK.detectFormat(of: bytes) }
}

@Test
func metadataReadingStopsBeforeInvalidBody() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    let xml = """
        <FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0">
        <description><title-info><book-title>Тест</book-title></title-info></description><body>
        """
    try Data(xml.utf8).write(to: url)
    #expect(try EBOOK.readMetadata(from: url).title == "Тест")
    #expect(throws: (any Error).self) { try EBOOK(contentsOf: url) }
}

@Test
func extractsLinearBodyTextWithInlineSpacing() throws {
    var book = try sample(
        """
        <p>Раз <em>два</em>!<br/>Три</p><script>hidden</script><p hidden="">hidden</p>
        <p><img alt="Карта"/></p><table><tr><td>A</td><td>B</td></tr></table>
        """
    )
    book.documents.append(.init(id: "notes", title: "Notes", readingOrder: .nonLinear, content: [.text("Note")]))
    #expect(book.chapters.map(\.id) == ["one"])
    #expect(book.plainText() == "Раз два!\nТри\nКарта\nA B")
    #expect(book.plainText(includingSupplementary: true).hasSuffix("\n\nNote"))
    #expect(try book.coverData() == nil)
}

@Test
func movesChapterAndRebasesBothLinkDirections() throws {
    var book = try sample(
        """
        <p id="a"><a href="../two.xhtml">Next</a><img src="../images/map.png"/>
        <a href="#a">Here</a><a href="https://example.org">Web</a></p>
        """
    )
    book.documents.append(
        .init(
            id: "two",
            title: "Two",
            path: "two.xhtml",
            content: [
                .element(.init("a", text: "Back", attributes: ["href": "text/one.xhtml?q=1#a"]))
            ]
        )
    )
    book.navigation = [.init(title: "One", target: "text/one.xhtml?q=1#a")]
    let moved = try book.movingChapter(id: "one", to: "part/one/new name.xhtml")
    #expect(moved.navigation.first?.target == "part/one/new%20name.xhtml?q=1#a")
    #expect(moved.documents[1].content.first?.element?.attributes["href"] == "part/one/new%20name.xhtml?q=1#a")
    let links = try #require(moved.documents[0].content.first?.element?.elements)
    #expect(links.compactMap { $0.attributes["href"] } == ["../../two.xhtml", "#a", "https://example.org"])
    #expect(links[1].attributes["src"] == "../../images/map.png")
    #expect(book.documents[0].path == "text/one.xhtml")
    #expect(throws: EBOOK.Failure.duplicatePath("two.xhtml")) { try book.movingChapter(id: "one", to: "two.xhtml") }
}

@Test
func reportsFB2FallbacksWithSourceDocument() throws {
    let book = try sample(
        """
        <p><a href="#missing">Link</a><img src="absent.png" alt="Map"/></p>
        <ul><li>List</li></ul><div><section id="inside"><p>Text</p></section></div>
        """
    )
    let result = try book.convert(to: .fb2(.zip))
    #expect(
        result.warnings == [
            .unresolvedLink(document: "text/one.xhtml", href: "#missing"),
            .imageReplaced(document: "text/one.xhtml", source: "absent.png"),
            .listConvertedToText(document: "text/one.xhtml"),
            .flattenedSection(document: "text/one.xhtml", id: "inside"),
        ]
    )
    #expect(try EBOOK(data: result.data).plainText().contains("Map"))
}

@Test
func preservesSectionHierarchyAndMixedProseAcrossFB2Exports() throws {
    let book = try sample(
        """
        <p>Before</p><section id="part"><h2>Part</h2>
        <section id="nested"><h3>Nested</h3><p>Text</p></section></section><p>After</p>
        """
    )
    let fb2 = try book.fb2()
    let chapters = try #require(fb2.textBodies.first?.sections.first?.sections)
    #expect(chapters.count == 3)
    let part = try #require(chapters.first { $0.id == "part" })
    #expect(part.sections.first?.id == "nested")
    let imported = try EBOOK(fb2: fb2)
    #expect(imported.navigation.first?.children.first?.children.first?.title == "Nested")
    let roundTrip = try EBOOK(fb2: imported.fb2())
    #expect(roundTrip.plainText() == imported.plainText())
}

@Test
func keepsBlockImageAnchorOnTheIllustration() throws {
    var book = try sample(
        """
        <p><a href="#fig">Map</a></p><img id="fig" src="map.png"/><p>After</p>
        """
    )
    book.resources.append(.init(id: "map", mediaType: .png, source: .file(path: "text/map.png", data: Data([1]))))
    let root = try EBOOK.Element.parse(book.data(as: .fb2()))
    let section = try #require(root[child: "body"]?[child: "section"])
    #expect(section[child: "image"]?.id == "fig")
    #expect(section.elements.last?.text == "After")
}

@Test
func resolvesNestedReaderContents() throws {
    let book = try sample(
        """
        <section id="part"><h2>Part</h2><section id="nested"><h3>Nested</h3><p>Text</p></section></section>
        """
    )
    let reader = try EBOOK.Reader(data: book.data(as: .fb2(.zip)))
    let toc = try reader.tableOfContents()
    let target = try #require(toc.first?.children.first?.children.first?.locator)
    #expect(target.fragment == "nested")
    let result = try reader.resolve(target)
    let text = result.chapter.plainText() as NSString
    #expect(text.substring(from: result.textOffset).hasPrefix("Nested"))
}

@Test
func validatesReaderFragmentAndUnicodeOffset() throws {
    let book = try sample(#"<p>Start</p><p id="anchor">📚Текст</p>"#)
    let reader = try EBOOK.Reader(data: book.data(as: .epub))
    let id = try #require(reader.chapters.ids.first)
    let result = try reader.resolve(.init(chapterID: id, fragment: "anchor", textOffset: 2))
    #expect((result.chapter.plainText() as NSString).substring(from: result.textOffset) == "Текст")
    for offset in [-1, 1, Int.max] {
        #expect(throws: EBOOK.Reader.LocationError.invalidOffset(offset)) {
            try reader.resolve(.init(chapterID: id, fragment: "anchor", textOffset: offset))
        }
    }
    #expect(throws: EBOOK.Reader.LocationError.unknownFragment("absent")) {
        try reader.resolve(.init(chapterID: id, fragment: "absent"))
    }
}

@Test
func cancelsReaderSearchBeforeLoadingChapter() async throws {
    let reader = try EBOOK.Reader(data: sample("<p>Word</p>").data(as: .epub), options: .init(cacheBytes: 65536))
    let task = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        var search = reader.search("Word").makeAsyncIterator()
        return try await search.next()
    }
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(reader.cachedBytes == 0)
}
