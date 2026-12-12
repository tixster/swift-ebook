import EBOOKCore
import EPUB
import FB2
import Foundation
import Testing

private let png = Data([137, 80, 78, 71, 13, 10, 26, 10])
private let jpg = Data([255, 216, 255, 1])
private let font = Data("wOF2test".utf8)
private let pdf = Data("%PDF-1.6".utf8)
private let blocks: [BookBlock] = [
    .paragraph([.text("Read"), .footnote("Details")]),
    .image(data: png, attributes: ["class": "wide", "alt": "Lake", "src": "wrong"]),
    .image(data: png, alternativeText: "Again"),
    .audio(data: Data("ID3example".utf8), fallback: "Listen"),
    .video(data: Data("0000ftypmp42".utf8), fallback: "Watch"),
    .attachment(data: pdf, label: "PDF"),
]
private let intro = BookChapter(id: "intro", title: "Intro", blocks: [.paragraph("Start")])

@Test(arguments: [EPUB.Version.epub2, .epub3])
func nativeEPUBAddsPortableChapters(version: EPUB.Version) throws {
    let source = try EPUB(version: version, title: "Test", language: "en", chapters: [intro])
    let edited = try source.addingStylesheet(".wide { width: 100% }")
        .addingFont(data: font, family: "Test")
        .settingCover(data: png, attributes: ["class": "front"])
        .addingChapter(id: "middle", title: "Middle", blocks: blocks)
        .addingIllustration(data: png, to: "intro", alternativeText: "Map")
        .addingResource(data: pdf)
        .addingChapter(id: "last", title: "Last", blocks: [.image(data: png), .paragraph([.footnote("More")])])
    let book = try EPUB(data: edited.data(), linkValidation: .onOpen)
    #expect(source.readingOrder.map(\.resourceID) == ["intro"])
    #expect(source.coverImage == nil)
    #expect(book.version == version)
    #expect(String(decoding: try book.resourceData(id: "intro"), as: UTF8.self).contains("alt=\"Map\""))
    #expect(book.coverImage?.id == "cover-1")
    #expect(book.resources.filter { $0.publicationMediaType.isImage }.count == 1)
    #expect(book.resources.filter { $0.publicationMediaType == .pdf }.count == 1)
    #expect(try book.tableOfContents().map(\.title) == ["Intro", "Middle", "Last"])
    #expect(try book.xhtml(resourceID: "last").stylesheets.count == 2)
    let xml = String(decoding: try book.resourceData(id: "middle"), as: UTF8.self)
    #expect(xml.contains("class=\"wide\""))
    #expect(xml.contains("src=\"images/cover-1.png\""))
    #expect(!xml.contains("wrong"))
    #expect(try book.resourceData(id: "font-1") == font)
    let replaced = try book.settingCover(data: jpg, attributes: ["alt": "New"])
    #expect(replaced.coverImage?.id == "cover-2")
    #expect(replaced.resources.filter { $0.id.hasPrefix("cover-page") }.count == 1)
    #expect(String(decoding: try replaced.resourceData(id: "cover-page"), as: UTF8.self).contains("alt=\"New\""))
}

@Test func nativeFB2AddsPortableChapters() throws {
    let source = try FB2(title: "Test", language: "en", authors: [.init(nickname: "Writer")], chapters: [intro])
    let edited = try source.addingStylesheet("p { color: red }")
        .addingFont(data: font, family: "Test")
        .settingCover(data: png, attributes: ["alt": "Front"])
        .addingChapter(id: "middle", title: "Middle", blocks: blocks)
        .addingIllustration(data: png, to: "intro", alternativeText: "Map")
        .addingResource(data: pdf)
        .addingChapter(id: "last", title: "Last", blocks: [.image(data: png), .paragraph([.footnote("More")])])
    let book = try FB2(data: edited.data())
    #expect(source.resources.isEmpty)
    #expect(book.coverImageReferences == ["#cover-1"])
    #expect(book.resources.filter { $0.publicationMediaType.isImage }.count == 1)
    #expect(book.resources.filter { $0.publicationMediaType == .pdf }.count == 1)
    #expect(book.mainSections.count == 3)
    #expect(String(decoding: try book.data(), as: UTF8.self).contains("alt=\"Map\""))
    #expect(book.textBodies.last?.name == "notes")
    #expect(book.stylesheets.count == 2)
    #expect(try book.resourceData(id: "font-1") == font)
    #expect(book.description?.titleInfo?.coverImages.first?.alternativeText == "Front")
    let replaced = try book.settingCover(data: jpg)
    #expect(replaced.coverImageReferences == ["#cover-2"])
}

@Test func nativeBuildersRegisterResourcesAndDeduplicateCovers() throws {
    let epub = try EPUB.Builder(title: "Trip", language: "en")
        .addChapter(id: "a", title: "A", blocks: blocks)
        .addIllustration(data: png, to: "a", alternativeText: "Extra")
        .setCover(data: png, attributes: ["class": "front"])
        .addFont(data: font, family: "Guide")
        .addStylesheet(css: "p {font-family: Guide}")
        .build()
    #expect(epub.coverImage?.id == "a-image-1")
    #expect(epub.resources.filter { $0.publicationMediaType.isImage }.count == 1)
    #expect(String(decoding: try epub.resourceData(id: "cover-page"), as: UTF8.self).contains("class=\"front\""))
    let fb2 = try FB2.Builder(title: "Trip", language: "en", authors: [.init(nickname: "Writer")])
        .addChapter(id: "a", title: "A", blocks: blocks)
        .addIllustration(data: png, to: "a", alternativeText: "Extra")
        .setCover(data: png, attributes: ["alt": "Front"])
        .addFont(data: font, family: "Guide")
        .addStylesheet("p {font-family: Guide}")
        .build()
    #expect(fb2.coverImageReferences == ["#a-image-1"])
    #expect(fb2.resources.filter { $0.publicationMediaType.isImage }.count == 1)
    #expect(fb2.stylesheets.count == 2)
}

@Test func nativeChapterRegistrationIsAtomicAndSkipsConflicts() throws {
    let bad: [BookBlock] = [.image(data: png), .audio(data: jpg)]
    let epub = EPUB.Builder(title: "Trip", language: "en")
    let fb2 = FB2.Builder(title: "Trip", language: "en", authors: [.init(nickname: "Writer")])
    #expect(throws: BookAssetError.self) { try epub.addChapter(id: "x", title: "X", blocks: bad) }
    #expect(throws: BookAssetError.self) { try fb2.addChapter(id: "x", title: "X", blocks: bad) }
    #expect(epub.assets.isEmpty && epub.contentDocuments.isEmpty)
    #expect(fb2.attachments.isEmpty && fb2.body.sections.isEmpty)
    let chapter = BookChapter(id: "x-image-1", title: "First", blocks: [.paragraph("Start")])
    let first = try epub.addChapter(chapter).addChapter(id: "x", title: "X") { BookBlock.image(data: png) }.build()
    let second = try fb2.addChapter(chapter).addChapter(id: "x", title: "X") { BookBlock.image(data: png) }.build()
    #expect(try first.resourceData(id: "x-image-2") == png)
    #expect(try second.resourceData(id: "x-image-2") == png)
}

@Test func nativeChaptersPreserveStructuredContent() throws {
    let chapter = BookChapter(
        id: "nested",
        title: "Nested",
        blocks: [
            .heading("Opening"),
            .section(
                id: "inner",
                blocks: [
                    .quote([.quote([.paragraph("Quote")]), .image(data: png)]),
                    .list(ordered: true, items: [[.paragraph("Walk")], [.paragraph("Rest")]], start: 3),
                    .table(
                        rows: [[.init([.text("Name")], isHeader: true)], [.init([.text("Map")])]],
                        caption: [.text("Places")]
                    ),
                    .poem(stanzas: [[.init(content: [.text("Verse")])]], title: [.text("Song")]),
                    .code("x < y"), .separator,
                ]
            ),
        ]
    )
    let epub = try EPUB(title: "Trip", language: "en", chapters: [chapter])
    let fb2 = try FB2(title: "Trip", language: "en", authors: [.init(nickname: "Writer")], chapters: [chapter])
    let xhtml = String(decoding: try epub.resourceData(id: "nested"), as: UTF8.self)
    let xml = String(decoding: try fb2.data(), as: UTF8.self)
    for text in ["Quote", "Walk", "Rest", "Places", "Name", "Map", "Song", "Verse", "x &lt; y"] {
        #expect(xhtml.contains(text))
        #expect(xml.contains(text))
    }
}
