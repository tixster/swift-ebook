import EBOOK
import EPUB
import FB2
import Testing

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

private let layout = EBOOK.PathLayout(
    chapters: "Text/Parts",
    images: "Art",
    stylesheets: "Design/CSS",
    fonts: "Fonts",
    audio: "Sound",
    video: "Movies",
    attachments: "Files",
    naming: .slug
)
private let png = Data([137, 80, 78, 71, 13, 10, 26, 10])
private let font = Data("wOF2test".utf8)
private let paragraph = BookBlock.paragraph("A line", attributes: ["class": "lead", "title": "A & B"])
    .style("color: teal").attributes(["id": "intro"])
private let blocks: [BookBlock] = [
    .heading("Opening").attributes(["class": "heading"]),
    paragraph,
    .image(data: png, alternativeText: "Blue Sky").style("width: 90%"),
    .paragraph([.text("See "), .footnote("Source")]),
]

@Test(arguments: [EPUB.Version.epub2, .epub3])
func nativeEPUBUsesCustomLayoutAndBlockAttributes(_ version: EPUB.Version) throws {
    let builder = EPUB.Builder(title: "Atlas", language: .english, version: version, pathLayout: layout)
    let book = try builder.addFont(data: font, family: "Test")
        .addChapter(id: "one", title: "First Day", blocks: blocks)
        .addChapter(id: "two", title: "First Day!", blocks: [.paragraph("Second")])
        .build()
    let updated = try book.addingChapter(id: "three", title: "First Day", blocks: [.paragraph("Third")])
        .addingIllustration(data: png, to: "three")
    let reopened = try EPUB(data: updated.data(), linkValidation: .onOpen)
    #expect(reopened.linkDiagnostics().isEmpty)
    #expect(reopened.resources.first { $0.id == "one" }?.href == "Text/Parts/first-day.xhtml")
    #expect(reopened.resources.first { $0.id == "two" }?.href == "Text/Parts/first-day-2.xhtml")
    #expect(reopened.resources.first { $0.id == "three" }?.href == "Text/Parts/first-day-3.xhtml")
    let source = String(decoding: try reopened.resourceData(id: "one"), as: UTF8.self)
    #expect(source.contains("../../Art/blue-sky.png"))
    #expect(source.contains("../../Design/CSS/style.css"))
    #expect(source.contains("../../footnotes.xhtml#"))
    #expect(try reopened.blocks(in: "one").contains(paragraph))
    #expect(try reopened.blocks(in: "one").first == blocks.first)
    let sheet = String(decoding: try reopened.resourceData(id: "style-1"), as: UTF8.self)
    #expect(sheet.contains("../../Fonts/font.woff2"))
    #expect(try reopened.tableOfContents().count == 3)
}

@Test func ebookUsesCustomLayoutAndKeepsManualPaths() throws {
    let book = try EBOOK.Builder(title: "Atlas", authors: ["Ada"], language: .english, pathLayout: layout)
        .addChapter(title: "Привет, мир!", blocks: blocks)
        .addChapter(title: "Привет мир", content: [.element(.init("p", text: "Again"))])
        .addChapter(title: "Manual", path: "custom/path.xhtml", blocks: [.paragraph("Last")])
        .addFont(data: font, family: "Test")
        .addResource(data: Data("%PDF-1.6".utf8))
        .build()
    #expect(
        book.chapters.map(\.path) == [
            "Text/Parts/привет-мир.xhtml", "Text/Parts/привет-мир-2.xhtml", "custom/path.xhtml",
        ]
    )
    #expect(book.chapters[0].blocks.contains(paragraph))
    let epub = try EPUB(data: book.data(as: .epub), linkValidation: .onOpen)
    #expect(epub.linkDiagnostics().isEmpty)
    #expect(epub.resources.contains { $0.href == "Files/attachment.pdf" })
    #expect(epub.resources.contains { $0.href == "Art/blue-sky.png" })
    let fb2 = try book.fb2()
    let xml = String(decoding: try fb2.data(), as: UTF8.self)
    #expect(xml.contains("style=\"color: teal\""))
    #expect(!xml.contains("class=\"lead\""))
}

@Test func pathStrategiesAndInvalidDirectories() throws {
    func make(_ naming: BookPathLayout.Naming, text: String = "Text") throws -> EBOOK {
        try EBOOK(metadata: .init(title: "Atlas"), pathLayout: .init(chapters: "Parts", images: "", naming: naming))
            .addingChapter(title: "Title", blocks: [.paragraph(text), .image(data: png)])
    }
    #expect(try make(.sequential).chapters[0].path == "Parts/chapter-1.xhtml")
    let uuid = try make(.uuid)
    #expect(UUID(uuidString: String(uuid.chapters[0].path.dropFirst(6).dropLast(6))) != nil)
    let first = try make(.contentHash)
    #expect(try first.chapters[0].path == make(.contentHash).chapters[0].path)
    #expect(try first.chapters[0].path != make(.contentHash, text: "Other").chapters[0].path)
    #expect(try first.epub().linkDiagnostics().isEmpty)
    #expect(throws: BookAssetError.invalidResource("../bad")) {
        try EBOOK(metadata: .init(title: "Atlas"), pathLayout: .init(chapters: "../bad"))
            .addingChapter(title: "Bad", content: [])
    }
}

@Test func nativeFB2WritesSupportedParagraphAttributes() throws {
    let fb2 = try FB2(
        title: "Test",
        language: .english,
        authors: [.init(nickname: "Ada")],
        chapters: [.init(title: "One", blocks: [paragraph])]
    )
    let xml = String(decoding: try fb2.data(), as: UTF8.self)
    #expect(xml.contains("style=\"color: teal\""))
    #expect(xml.contains("id=\"intro\""))
    #expect(!xml.contains("class=\"lead\""))
}

@Test(arguments: [BookPathLayout.Naming.sequential, .uuid, .contentHash])
func nativeEPUBAppendsWithGeneratedPaths(_ naming: BookPathLayout.Naming) throws {
    let config = EPUB.PathLayout(chapters: "Book/Text", images: "Book/Art", naming: naming)
    let book = try EPUB(
        title: "Paths",
        language: .english,
        chapters: [.init(title: "One", blocks: blocks)],
        pathLayout: config
    )
    let extended = try book.addingChapter(title: "Two", blocks: [.image(data: png), .paragraph("Next")])
    let reopened = try EPUB(data: extended.data(), linkValidation: .onOpen)
    let paths = reopened.resources.filter { $0.id.hasPrefix("chapter-") && $0.publicationMediaType == .xhtml }.map(
        \.href
    )
    #expect(paths.count == 2)
    #expect(paths.allSatisfy { $0.hasPrefix("Book/Text/") })
    #expect(reopened.resources.filter { $0.href.hasPrefix("Book/Art/") }.count == 1)
    #expect(reopened.linkDiagnostics().isEmpty)
}
