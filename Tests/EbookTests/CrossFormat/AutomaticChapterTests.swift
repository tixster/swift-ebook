import EBOOK
import EBOOKCore
import EPUB
import FB2
import Foundation
import Testing

private func chapterXHTML(_ title: String, body: String) throws -> EPUB.XHTMLDocument {
    try EPUB.XHTMLDocument(
        data: Data(
            """
            <html xmlns="http://www.w3.org/1999/xhtml">
              <head><title>\(title)</title><meta name="custom" content="keep"/></head>
              <body class="chapter"><section data-part="one">\(body)</section></body>
            </html>
            """.utf8
        )
    )
}

@Test func automaticChapterIDsAcrossFormats() throws {
    let chapters = [
        BookChapter(title: "Repeat", blocks: [.paragraph("A")]),
        BookChapter(id: "chapter-1", title: "Named", blocks: [.paragraph("B")]),
        BookChapter(title: "Repeat", blocks: [.paragraph("C")]),
    ]
    let expected = ["chapter-2", "chapter-1", "chapter-3"]
    let book = try EBOOK(metadata: .init(title: "Book"), chapters: chapters)
    #expect(book.chapters.map(\.id) == expected)
    #expect(book.navigation.map(\.target) == expected.map { $0 + ".xhtml" })
    let epub = try EPUB(title: "Book", language: .english, chapters: chapters)
    #expect(epub.readingOrder.map(\.resourceID) == expected)
    #expect(try epub.tableOfContents().map(\.title) == chapters.map(\.title))
    let fb2 = try FB2(title: "Book", language: .english, authors: [.init(nickname: "Author")], chapters: chapters)
    #expect(fb2.mainSections.compactMap(\.id) == expected)
    let extended = try fb2.addingChapter(title: "Next", blocks: [.paragraph("D")])
    #expect(extended.mainSections.last?.id == "chapter-4")
}

@Test func automaticChapterPathsSkipAssetsAndPreserveCustomNavigation() throws {
    let image = Data([255, 216, 255])
    let original = EBOOK(
        metadata: .init(title: "Book"),
        resources: [
            .init(id: "chapter-1", mediaType: .jpeg, source: .file(path: "art.jpg", data: image)),
            .init(id: "other", mediaType: .xhtml, source: .file(path: "CHAPTER-2.XHTML", data: Data())),
        ],
        navigation: [.init(title: "Part", children: [.init(title: "Existing", target: "CHAPTER-2.XHTML")])]
    )
    let book = try EBOOK.Builder(editing: original)
        .addChapter(title: "Chapter", blocks: [.image(data: image)])
        .addChapter(title: "Notes", readingOrder: .nonLinear, content: [.text("Note")])
        .addChapter(title: "Next") { BookBlock.paragraph("End") }
        .build()
    #expect(book.documents.map(\.id) == ["chapter-3", "chapter-4", "chapter-5"])
    #expect(book.navigation.map(\.title) == ["Part", "Chapter", "Next"])
    #expect(book.navigation.first?.children.first?.title == "Existing")
    #expect(book.navigation.last?.target == "chapter-5.xhtml")
    #expect(throws: EBOOK.Failure.duplicateID("chapter-3")) {
        try book.addingChapter(id: "chapter-3", title: "Duplicate")
    }
}

@Test(arguments: [EPUB.Version.epub2, .epub3])
func automaticXHTMLNavigationAndEditing(version: EPUB.Version) throws {
    let original = try chapterXHTML("  A &amp; B  ", body: "<h1>Heading</h1><p>First</p>")
    let nested = try chapterXHTML(" ", body: "<h2>Reading <em>notes</em></h2>")
    let untitled = try chapterXHTML("", body: "<p>Third</p>")
    let builder = EPUB.Builder(title: "Book", language: .english, version: version)
    builder.addAsset(
        .init(
            id: "reserved",
            mediaType: .plainText,
            source: .file(path: "TEXT-CHAPTER-1.XHTML", data: Data("Reserved".utf8))
        )
    )
    let book = try builder.addXHTML(original).addChapter(nested).build()
    #expect(book.readingOrder.map(\.resourceID) == ["chapter-2", "chapter-3"])
    #expect(try book.resourceData(id: "chapter-2") == original.data)
    #expect(try book.tableOfContents().map(\.title) == ["A & B", "Reading notes"])
    let updated = try book.addingChapter(untitled).edit { editor in
        try editor.insertXHTML(navigationLabel: "Inserted", document: original, at: 1)
        try editor.insertXHTML(document: nested)
    }
    let reopened = try EPUB(data: updated.data(), linkValidation: .onOpen)
    #expect(
        reopened.readingOrder.map(\.resourceID) == ["chapter-2", "chapter-5", "chapter-3", "chapter-4", "chapter-6"]
    )
    #expect(
        try reopened.tableOfContents().map(\.title) == [
            "A & B", "Inserted", "Reading notes", "Chapter 3", "Reading notes",
        ]
    )
    #expect(try reopened.resourceData(id: "chapter-5") == original.data)
}

@Test func addingRawXHTMLKeepsCustomMarkupWithStylesAndImages() throws {
    let raw = try chapterXHTML("Title", body: "<p>Body</p>")
    let epub = try EPUB.Builder(title: "Book", language: .english)
        .addStylesheet(css: "p { color: red }")
        .addChapter(raw)
        .addIllustration(data: Data([255, 216, 255]), to: "chapter-1")
        .build()
    let xhtml = try epub.xhtml(resourceID: "chapter-1")
    let markup = String(decoding: xhtml.data, as: UTF8.self)
    #expect(markup.contains("data-part=\"one\""))
    #expect(markup.contains("name=\"custom\""))
    #expect(markup.contains("src=\"images/chapter-1-image-1.jpg\""))
    #expect(xhtml.stylesheets == ["styles/style-1.css"])
    let book = try EBOOK.Builder(title: "Book").addChapter(raw).build()
    #expect(book.navigation.first?.title == "Title")
    #expect(book.documents.first?.root[child: "body"]?.attributes["class"] == "chapter")
}

@Test func xhtmlArrayAndBuilderAssignPathsWithoutIDs() throws {
    let source = try chapterXHTML("Title", body: "<p>Body</p>")
    let book = try EPUB(title: "Book", language: .english, xhtmlDocuments: [source, source])
    #expect(book.readingOrder.map(\.resourceID) == ["chapter-1", "chapter-2"])
    #expect(try book.tableOfContents().map(\.title) == ["Title", "Title"])
    let updated = try book.addingXHTML(source, id: "last", navigationLabel: "End")
    #expect(try updated.tableOfContents().last?.title == "End")
    #expect(try updated.resourceData(id: "last") == source.data)
    let built = try EPUB.Builder(title: "Book", language: .english)
        .addContentDocument(source)
        .addContentDocument(title: "Next", blocks: [.init(content: [.text("Text")])])
        .build()
    #expect(built.readingOrder.map(\.resourceID) == ["chapter-1", "chapter-2"])
}

@Test func chapterTitlesInReadingContentAndNavigation() throws {
    let chapters = [
        BookChapter(title: "A & B", blocks: [.paragraph("First")]),
        BookChapter(title: "Short", blocks: [.heading("Full title", level: 2), .paragraph("Second")]),
        BookChapter(title: "TOC only", includeTitleHeading: false, blocks: [.paragraph("Third")]),
    ]
    let book = try EBOOK.Builder(title: "Book", authors: ["Author"], language: .english)
        .addChapter(chapters[0])
        .addChapter(chapters[1])
        .addChapter(title: "TOC only", includeTitleHeading: false) { BookBlock.paragraph("Third") }
        .build()
    let nativeEPUB = try EPUB(title: "Book", language: .english, chapters: chapters)
    for epub in [nativeEPUB, try book.epub()] {
        #expect(try epub.tableOfContents().map(\.title) == chapters.map(\.title))
        let documents = try epub.readingOrder.map { try epub.xhtml(resourceID: $0.resourceID) }
        #expect(
            documents.map { $0.blocks.map(\.plainText) } == [["A & B", "First"], ["Full title", "Second"], ["Third"]]
        )
        #expect(documents[0].blocks.first?.kind == .heading(level: 1))
        #expect(documents[1].blocks.first?.kind == .heading(level: 2))
    }
    let nativeFB2 = try FB2(title: "Book", language: .english, authors: [.init(nickname: "Author")], chapters: chapters)
    for fb2 in [nativeFB2, try book.fb2()] {
        #expect(fb2.mainSections.map { $0.title.map(\.plainText) } == [["A & B"], ["Full title"], []])
        #expect(fb2.mainSections.map { $0.paragraphs.map(\.plainText) } == [["First"], ["Second"], ["Third"]])
    }
}

@Test func disablingGeneratedHeadingsKeepsExplicitHeadings() throws {
    let epub = try EPUB.Builder(title: "Book", language: "en")
        .addChapter(title: "One", includeTitleHeading: false) { BookBlock.paragraph("Body") }
        .addContentDocument(title: "Two", includeTitleHeading: false, blocks: [.init(content: [.text("Body")])])
        .build()
        .addingChapter(title: "Three", includeTitleHeading: false, blocks: [.heading("Explicit")])
    #expect(try epub.tableOfContents().map(\.title) == ["One", "Two", "Three"])
    let pages = try epub.readingOrder.map { try epub.xhtml(resourceID: $0.resourceID).blocks.map(\.plainText) }
    #expect(pages == [["Body"], ["Body"], ["Explicit"]])
    let fb2 = try FB2.Builder(title: "Book", language: "en", authors: [.init(nickname: "Writer")])
        .addChapter(title: "One", includeTitleHeading: false) { BookBlock.paragraph("Body") }
        .build()
        .addingChapter(title: "Two", includeTitleHeading: false, blocks: [.heading("Explicit"), .paragraph("Body")])
    #expect(fb2.mainSections.map { $0.title.map(\.plainText) } == [[], ["Explicit"]])
}
