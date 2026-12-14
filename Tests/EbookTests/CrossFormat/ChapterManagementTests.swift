import EBOOK
import EPUB
import FB2
import Testing

private func story() throws -> EBOOK {
    try EBOOK.Builder(title: "Story", authors: ["Ada"], language: .english)
        .addChapter(
            id: "one",
            title: "One",
            path: "text/one.xhtml",
            content: [
                .element(.init("p", text: "A", attributes: ["id": "start"]))
            ]
        )
        .addChapter(
            id: "two",
            title: "Two",
            path: "part/two.xhtml",
            content: [
                .element(.init("p", text: "Long chapter", attributes: ["id": "middle"])),
                .element(.init("a", text: "Back", attributes: ["href": "../text/one.xhtml#start"])),
            ]
        )
        .addChapter(
            id: "three",
            title: "Three",
            path: "three.xhtml",
            content: [
                .element(.init("a", text: "Open", attributes: ["href": "part/two.xhtml"])),
                .element(.init("a", text: "Jump", attributes: ["href": "part/two.xhtml#middle"])),
            ]
        )
        .build()
}

@Test
func changesPrimaryOrderAndNavigation() throws {
    var original = try story()
    original.documents.insert(.init(id: "extra", title: "Notes", readingOrder: .nonLinear, content: []), at: 1)
    let result = try original.reorderingChapter(id: "three", to: 0).renamingChapter(id: "one", title: "Beginning")
    #expect(result.documents.map(\.id) == ["three", "extra", "one", "two"])
    #expect(result.navigation.map(\.title) == ["Three", "Beginning", "Two"])
    #expect(result.chapters[1].root[child: "head"]?[child: "title"]?.text == "Beginning")
    #expect(original.chapters.first?.title == "One")
    #expect(throws: EBOOK.ChapterEditError.invalidIndex(3)) { try original.reorderingChapter(id: "one", to: 3) }
    #expect(throws: EBOOK.Failure.unknownDocument("missing")) { try original.removingChapter(id: "missing") }
}

@Test
func removesOnlyUnreferencedChapters() throws {
    let book = try story()
    #expect(throws: EBOOK.ChapterEditError.chapterInUse("two")) { try book.removingChapter(id: "two") }
    let result = try book.removingChapter(id: "three").removingChapter(id: "two")
    #expect(result.navigation.map(\.title) == ["One"])
    #expect(throws: EBOOK.ChapterEditError.lastChapter) { try result.removingChapter(id: "one") }
}

@Test
func mergesAndRebasesLinksAcrossDirectories() throws {
    let book = try story()
    let merged = try book.mergingChapters(ids: ["one", "two"])
    #expect(merged.chapters.map(\.id) == ["one", "three"])
    #expect(merged.navigation.map(\.title) == ["One", "Three"])
    #expect(merged.chapters[0].plainText().contains("Long chapter"))
    let data = try merged.data(as: .epub)
    let native = try EPUB(data: data, linkValidation: .onOpen)
    #expect(native.linkDiagnostics().isEmpty)
    let reader = try EBOOK.Reader(data: data)
    let locator = try #require(try reader.resolveLink("text/one.xhtml#two", from: "three"))
    #expect(locator.chapterID == "one")
    #expect(try reader.resolve(locator).textOffset > 0)
    #expect(try reader.resolveLink("text/one.xhtml#missing", from: "three") == nil)
    #expect(try reader.resolveLink("https://example.org", from: "three") == nil)
    let fb2 = try EBOOK.Reader(data: merged.data(as: .fb2(.zip)))
    #expect(try fb2.chapter(id: fb2.chapters.ids[0]).plainText().contains("Long chapter"))
    let conflict = try book.editingElement(id: "middle", in: "two") { $0.attributes["id"] = "start" }
    #expect(throws: EBOOK.Failure.duplicateID("start")) { try conflict.mergingChapters(ids: ["one", "two"]) }
}

@Test(arguments: [EBOOK.Format.epub, .fb2(.xml), .fb2(.zip)])
func previewsAndMeasuresReadingText(_ format: EBOOK.Format) throws {
    let reader = try EBOOK.Reader(data: story().data(as: format))
    let ids = reader.chapters.ids
    let texts = try ids.map { try reader.chapter(id: $0).plainText() }
    #expect(try reader.preview(maxCharacters: 0).isEmpty)
    #expect(try reader.preview(maxCharacters: 1) == String(texts[0].prefix(1)))
    #expect(try reader.preview() == texts.joined(separator: "\n"))
    let expected = Double(texts[0].utf16.count) / Double(texts.joined().utf16.count)
    #expect(try reader.textProgress(at: .init(chapterID: ids[1])) == expected)
}

@Test
func renamingUpdatesMatchingBodyHeadingAcrossFormats() throws {
    let chapter = try EBOOK.Document(id: "intro", title: "Before", blocks: [.paragraph("Body")])
    let book = EBOOK(metadata: .init(title: "Book", authors: ["Ada"], language: .english), documents: [chapter])
    let renamed = try book.renamingChapter(id: "intro", title: "After")
    for format in [EBOOK.Format.epub, .fb2(.xml)] {
        let reader = try EBOOK.Reader(data: renamed.data(as: format))
        #expect(try reader.preview().contains("After"))
        #expect(try !reader.preview().contains("Before"))
    }
}
