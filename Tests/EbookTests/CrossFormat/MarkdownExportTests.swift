import EBOOK
import EBOOKMarkdown
import Testing

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

@Test func markdownExportNestedHeadingAndWhitespace() throws {
    let root = try EBOOK.Element.parse(
        Data(
            """
            <html><body>
                <section>
                    <div>
                        <h1>First</h1>
                        <p>One <em>two</em> <strong>three</strong>.</p>
                        <p>
                            Four <code>a  b</code>
                        </p>
                        <pre>    code
              more</pre>
                        <h1>Details</h1>
                    </div>
                </section>
            </body></html>
            """.utf8
        )
    )
    let book = EBOOK(metadata: .init(), documents: [.init(id: "one", title: "First", root: root)])
    let text = book.markdown()
    #expect(text == "# First\n\nOne *two* **three**.\n\nFour `a  b`\n\n```\n    code\n  more\n```\n\n## Details\n")
    #expect(EBOOKMarkdown(parsing: text).chapters.count == 1)
}

private func dividedBook() -> EBOOK {
    EBOOK(
        metadata: .init(title: "Book", language: .english),
        documents: [
            .init(
                id: "one",
                title: "One",
                path: "text/one.xhtml",
                content: [
                    .element(
                        .init(
                            "p",
                            attributes: ["id": "back"],
                            children: [
                                .element(.init("a", text: "Second", attributes: ["href": "../two.xhtml"])),
                                .text(" "),
                                .element(.init("a", text: "Note", attributes: ["href": "more.xhtml#note"])),
                            ]
                        )
                    )
                ]
            ),
            .init(
                id: "more",
                title: "Book",
                path: "text/more.xhtml",
                content: [
                    .element(.init("p", text: "Continuation")),
                    .element(
                        .init(
                            "aside",
                            attributes: ["id": "note", "epub:type": "footnote"],
                            children: [
                                .element(.init("a", text: "Return", attributes: ["href": "one.xhtml#back"]))
                            ]
                        )
                    ),
                ]
            ),
            .init(
                id: "two",
                title: "Two",
                content: [
                    .element(.init("p", text: "Finish", attributes: ["id": "note"])),
                    .element(.init("a", text: "Local", attributes: ["href": "#note"])),
                    .element(.init("a", text: "More", attributes: ["href": "text/more.xhtml"])),
                ]
            ),
        ],
        navigation: [
            .init(title: "One", target: "text/one.xhtml", children: [.init(title: "Two", target: "two.xhtml")])
        ]
    )
}

@Test(arguments: [true, false])
func markdownExportLinksAndContinuation(directory: Bool) throws {
    let epub = try dividedBook().epub()
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: temp) }
    let restored: EBOOK
    let first: String
    if directory {
        try epub.writeMarkdownDirectory(to: temp)
        first = try String(contentsOf: temp.appendingPathComponent("chapter-001.md"), encoding: .utf8)
        #expect(first.contains("chapter-002.md"))
        restored = try EBOOK(markdownDirectory: temp)
    } else {
        let model = try epub.markdown()
        first = model.markdown()
        #expect(first.contains("(<#chapter-002>)"))
        #expect(try model.ebook().validate().isValid)
        restored = try EBOOK(markdown: first)
    }
    #expect(first.contains("Continuation"))
    #expect(!first.contains(".xhtml"))
    #expect(first.contains("<a id=\"note\"></a>"))
    #expect(restored.chapters.map(\.title) == ["One", "Two"])
    #expect(restored.validate().isValid)
    #expect(try EBOOK(data: restored.data(as: .epub)).validate().isValid)
}

@Test func markdownExportStrategyAndFallback() throws {
    var book = dividedBook()
    #expect(book.chapterGroups().map { $0.map(\.id) } == [["one", "more"], ["two"]])
    #expect(book.ebookMarkdown(splitting: .readingOrder).chapters.count == 3)
    book.documents[1].content.insert(.element(.init("h1", text: "Interlude")), at: 0)
    #expect(book.chapterGroups().count == 3)
    #expect(book.chapterGroups(splitting: .tableOfContents).count == 2)
    book.documents[1].content.removeFirst()
    book.navigation = []
    #expect(book.chapterGroups().count == 3)
    #expect(book.chapterGroups(splitting: .tableOfContents).count == 3)
}

@Test func markdownExportSupplementaryNotesAndReturnLinks() throws {
    let book = try EBOOK(metadata: .init(title: "Trip", language: "en"))
        .addingChapter(
            id: "a",
            title: "A",
            path: "text/a.xhtml",
            blocks: [
                .paragraph([.text("Read"), .footnote("Details")])
            ]
        )
    let text = book.markdown()
    #expect(text.contains("Details"))
    #expect(text.contains("↩"))
    #expect(!text.contains(".xhtml"))
    let restored = try EBOOK(markdown: text)
    #expect(restored.validate().isValid)
    #expect(try EBOOK(data: restored.data(as: .epub)).validate().isValid)
}

@Test func markdownExportMissingFragmentFallsBackToDocument() throws {
    var book = dividedBook()
    book.documents[2].content = [.element(.init("a", text: "Back", attributes: ["href": "text/one.xhtml#stale"]))]
    let text = book.markdown()
    #expect(text.contains("[Back](<#chapter-001>)"))
    #expect(try EBOOK(markdown: text).validate().isValid)
}

@Test func markdownExportKeepsIllustrationsInReadingOrder() throws {
    let pixel = try #require(
        Data(
            base64Encoded:
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII="
        )
    )
    var book = dividedBook()
    book.documents.insert(
        .init(
            id: "picture",
            title: "Book",
            path: "images/page.xhtml",
            content: [
                .element(.init("img", attributes: ["src": "map.png", "alt": "Map"]))
            ]
        ),
        at: 1
    )
    book.resources = [.init(id: "map", mediaType: .png, source: .file(path: "images/map.png", data: pixel))]
    book = try book.settingCover(data: pixel)
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let epub = try book.epub()
    try epub.writeMarkdownDirectory(to: dir)
    let text = try String(contentsOf: dir.appendingPathComponent("chapter-001.md"), encoding: .utf8)
    let parts = text.components(separatedBy: "![Map](<images/cover.png>)")
    try #require(parts.count == 2)
    #expect(parts[0].contains("[Second]"))
    #expect(parts[1].contains("Continuation"))
    let restored = try EBOOK(markdownDirectory: dir)
    #expect(restored.metadata.title == "Book")
    #expect(try restored.coverData() == pixel)
    #expect(restored.chapters.count == 2)
    #expect(restored.validate().isValid)
}

@Test func markdownExportEPUBStrategiesAndNavigationPage() throws {
    var book = dividedBook()
    let epub = try book.epub()
    #expect(try epub.markdown(splitting: .readingOrder).chapters.count == 3)
    #expect(try epub.markdown(splitting: .tableOfContents).chapters.count == 2)
    book.documents.insert(
        .init(
            id: "nav",
            title: "Contents",
            content: [
                .element(
                    .init(
                        "nav",
                        children: [
                            .element(.init("h1", text: "Contents")),
                            .element(.init("h1", text: "Landmarks")),
                        ]
                    )
                )
            ]
        ),
        at: 1
    )
    book.documents[1].properties = [.navigation]
    let text = book.markdown()
    #expect(text.contains("# Contents\n\n## Landmarks"))
    #expect(EBOOKMarkdown(parsing: text).chapters.map(\.title) == ["One", "Contents", "Book", "Two"])
}

@Test func markdownExportParsesOnlyEmptyIDAnchors() throws {
    let text = """
        <a id="section"></a>

        # Chapter

        <a id="inline"></a>[Read](#section)

        <a id="unsafe" href="https://example.org"></a>
        """
    let parsed = EBOOKMarkdown(parsing: text)
    #expect(parsed.chapters.map(\.title) == ["Chapter"])
    #expect(parsed.markdown().contains(#"<a id="inline"></a>[Read](<#section>)"#))
    #expect(parsed.markdown().contains(#"\<a id="unsafe" href="https://example.org"\>\</a\>"#))
    #expect(try parsed.ebook().validate().isValid)
}
