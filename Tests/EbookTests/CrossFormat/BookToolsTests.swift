import CBZ
import EBOOK
import EBOOKMarkdown
import EPUB
import FB2
import Foundation
import Testing
import ZIPFoundation

private let pixel = Data(
    base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII="
)!

@Test func markdownBookRoundTrip() throws {
    let source = """
        # A

        **Strong** and *soft* [link](https://example.org).

        - first
        - second

        > quote

        # B

        ![page](one.png)

        ```swift
        let x = 1
        ```
        """
    let parsed = EBOOKMarkdown(parsing: source)
    #expect(parsed.chapters.map(\.title) == ["A", "B"])
    #expect(parsed.markdown().contains("**Strong**"))
    let book = try EBOOK(markdown: source, images: ["one.png": pixel])
    let data = try book.data(as: .markdown)
    let restored = try EBOOK(data: data, as: .markdown)
    #expect(restored.plainText() == book.plainText())
    #expect(try restored.resources(matching: .images).first?.data() == pixel)
    #expect(try EBOOK(data: restored.data(as: .epub)).chapters.count == 2)
    #expect(throws: EBOOK.Failure.self) { try EBOOK(data: Data([255]), as: .markdown) }
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".md")
    defer { try? FileManager.default.removeItem(at: file) }
    try data.write(to: file)
    let reader = try EBOOK.Reader(contentsOf: file)
    #expect(reader.format == .markdown)
    #expect(reader.chapters.ids.count == 2)
}

@Test func cbzOrdersPagesAndPreservesRepeatedImages() throws {
    let archive = try Archive(accessMode: .create)
    let second = pixel + Data([42])
    for (name, data) in [("10.png", second), ("2.png", pixel), ("11.png", second), ("ComicInfo.xml", Data())] {
        try archive.addEntry(with: name, type: .file, uncompressedSize: Int64(data.count)) { offset, size in
            data.subdata(in: Int(offset)..<(Int(offset) + size))
        }
    }
    let data = try #require(archive.data)
    #expect(try EBOOK.detectFormat(of: data) == .cbz)
    #expect(throws: ReadingLimits.Failure.entryCount) { try CBZ(data: data, limits: .init(maximumEntries: 2)) }
    let book = try EBOOK(data: data)
    #expect(try book.coverData() == pixel)
    #expect(book.chapters.count == 3)
    let epub = try EBOOK(data: book.data(as: .epub))
    let exported = try CBZ(data: epub.data(as: .cbz))
    #expect(exported.pages.map(\.data) == [pixel, second, second])
    #expect(try EBOOK.Reader(data: data).chapters.ids.count == 3)
    #expect(throws: CBZ.Failure.self) { try CBZ.Page(data: Data([1])) }
}

@Test func annotationsRestoreByContext() throws {
    let book = try EBOOK(markdown: "😊 before word after, other word.")
    let match = try #require(book.search("word").first)
    let selection = try book.chapters[0].textRange(match.range)
    let annotations = BookAnnotations(
        publicationID: "a",
        bookmarks: [.init(locator: match.locator, title: "Read")],
        highlights: [.init(range: selection, comment: "Check")]
    )
    #expect(try JSONDecoder().decode(BookAnnotations.self, from: JSONEncoder().encode(annotations)) == annotations)
    let edited = try EBOOK(markdown: "More 😊 before word after, other word.")
    #expect(edited.chapters[0].restoring(selection)?.start.textOffset == match.range.location + 5)
    #expect(edited.chapters[0].restoring(match.textRange) == nil)
    #expect(throws: EBOOK.Reader.LocationError.self) { try book.chapters[0].textRange(.init(location: 1, length: 1)) }
}

@Test func cfiTextRoundTrip() throws {
    let book = try EBOOK(markdown: "# Intro\n\n😊 **alpha** beta")
    let reader = try EBOOK.Reader(data: book.data(as: .epub))
    let locator = try #require(book.search("alpha").first).locator
    let point = try reader.epubCFI(for: locator)
    #expect(point.hasPrefix("epubcfi(/6/2!"))
    #expect(try reader.locator(epubCFI: point) == locator)
    let inside = BookLocator(chapterID: locator.chapterID, textOffset: locator.textOffset + 2)
    let nested = try reader.epubCFI(for: inside)
    #expect(nested.hasSuffix("/4/4/2/1:2)"))
    #expect(try reader.locator(epubCFI: nested) == inside)
    #expect(throws: EBOOK.Reader.CFIError.self) { try reader.locator(epubCFI: "epubcfi(/6/2!/4/2/1:999)") }
}

@Test func typographyPreservesCodeAndMarkup() throws {
    let source = try EBOOK(markdown: "# Тест\n\n\"Да\"  - в доме... 1990-2000\n\n`a  - b...`")
    let book = source.typography(language: .russian)
    #expect(book.markdown().contains("«Да» — в\u{a0}доме… 1990–2000"))
    #expect(book.markdown().contains("`a  - b...`"))
    #expect(source.markdown().contains("\"Да\""))
    #expect(book.typography(language: .russian).documents == book.documents)
}

@Test func editionsAndExtraction() throws {
    let original = try EBOOK(markdown: "# One\n\nFirst\n\n# Two\n\nSecond")
    var edited = try original.replacingText("First", with: "Revised")
    edited.metadata.title = "Updated"
    let delta = try original.diff(from: edited)
    #expect(delta.modifiedChapters == ["chapter-1"])
    #expect(delta.modifiedParagraphs.first?.changes.count == 2)
    #expect(delta.metadataChanges == [.title])
    #expect(try original.applying(delta).documents == edited.documents)
    #expect(throws: EBOOK.DiffError.self) { try edited.applying(delta) }
    let extract = try original.extract(chapters: 1..<2)
    #expect(extract.chapters.map(\.title) == ["Two"])
    #expect(try original.diff(from: extract).removedChapters == ["chapter-1"])
    #expect(throws: EBOOK.ChapterEditError.self) { try original.extract(chapters: 1..<3) }
    #expect(throws: EBOOK.ChapterEditError.self) { try original.extract(chapters: 1..<1) }
}

@Test func structuralValidationAndSafeRepair() throws {
    var book = try EBOOK(markdown: "# Title\n\n### Jump\n\nRepeat\n\nRepeat\n\n[Lost](#missing)")
    book.metadata.title = nil
    book.metadata.language = nil
    book.documents[0].title = ""
    book.documents[0].content += [
        .element(.init("img", attributes: ["src": "gone.png"])),
        .element(.init("aside", attributes: ["epub:type": "footnote", "id": "note"])),
        .element(.init("p", attributes: ["id": "note"])),
    ]
    let report = book.validate()
    #expect(!report.isValid)
    for code in [
        EBOOK.ValidationIssue.Code.headingLevel, .duplicateParagraph, .brokenLink, .metadata, .missingTitle,
        .missingImage, .missingAlt, .duplicateID, .orphanNote,
    ] {
        #expect(report.issues.contains { $0.code == code })
    }
    let fixed = book.repair()
    #expect(fixed.metadata.title == "Title")
    #expect(fixed.metadata.language == "und")
    #expect(fixed.documents[0].content == book.documents[0].content)
    #expect(!fixed.validate().isValid)
}

@Test func markdownDirectoryOrdersFilesAndReaderHonorsLimits() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    for file in ["10.md", "2.markdown", "3.txt", ".hidden.md"] {
        try Data("Hello".utf8).write(to: dir.appendingPathComponent(file))
    }
    let book = try EBOOK(markdownDirectory: dir)
    #expect(book.chapters.map(\.title) == ["2", "10"])
    let bytes = try book.data(as: .markdown)
    #expect(try EBOOK.Reader(data: bytes, as: .markdown).chapters.count == 2)
    #expect(throws: ReadingLimits.Failure.resourceSize) {
        try EBOOK.Reader(data: bytes, as: .markdown, options: .init(limits: .init(maximumResourceBytes: 1)))
    }
}

@Test func epubMarkdownDirectoryPreservesOrderAndSharedImages() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let other = pixel + Data([42])
    let source = EBOOK(
        metadata: .init(title: "Book", language: .english),
        documents: [
            .init(
                id: "first",
                title: "Same",
                path: "text/z.xhtml",
                content: [
                    .element(.init("p", text: "First chapter")),
                    .element(.init("img", attributes: ["src": "../art%20one/map.png", "alt": "Map"])),
                    .element(.init("a", text: "Next", attributes: ["href": "nested/a.xhtml"])),
                ]
            ),
            .init(
                id: "second",
                title: "Same",
                path: "text/nested/a.xhtml",
                content: [
                    .element(.init("p", text: "Second chapter")),
                    .element(.init("img", attributes: ["src": "../../art%20one/map.png", "alt": "Shared"])),
                    .element(.init("img", attributes: ["src": "../../art2/map.png", "alt": "Other"])),
                ]
            ),
            .init(id: "notes", title: "Notes", readingOrder: .nonLinear, content: [.text("Supplement")]),
        ],
        resources: [
            .init(id: "pic", mediaType: .png, source: .file(path: "art one/map.png", data: pixel)),
            .init(id: "pic2", mediaType: .png, source: .file(path: "art2/map.png", data: other)),
        ]
    )
    let book = try EBOOK(data: source.data(as: .epub))
    try book.writeMarkdownDirectory(to: dir)
    let files = FileManager.default
    #expect(
        try files.contentsOfDirectory(atPath: dir.path).sorted() == [
            "chapter-001.md", "chapter-002.md", "images", "metadata.json",
        ]
    )
    #expect(
        try files.contentsOfDirectory(atPath: dir.appendingPathComponent("images").path).sorted() == [
            "image-001.png", "image-002.png",
        ]
    )
    let first = try String(contentsOf: dir.appendingPathComponent("chapter-001.md"), encoding: .utf8)
    let second = try String(contentsOf: dir.appendingPathComponent("chapter-002.md"), encoding: .utf8)
    #expect(first.contains("First chapter") && !first.contains("Second chapter"))
    #expect(first.contains("chapter-002.md"))
    #expect(first.contains("images/image-001.png") && second.contains("images/image-001.png"))
    #expect(second.contains("images/image-002.png"))
    #expect(!second.contains("base64"))
    #expect(try Data(contentsOf: dir.appendingPathComponent("images/image-001.png")) == pixel)
    #expect(try Data(contentsOf: dir.appendingPathComponent("images/image-002.png")) == other)
    #expect(throws: CocoaError.self) { try book.writeMarkdownDirectory(to: dir) }
    #expect(try String(contentsOf: dir.appendingPathComponent("chapter-001.md"), encoding: .utf8) == first)
}

@Test func markdownDirectoryHandlesInlineRemoteAndMissingImages() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let src = "data:image/png;base64," + pixel.base64EncodedString()
    let remote = "https://example.org/photo.jpg"
    var book = EBOOK(
        metadata: .init(title: "Inline", language: .english),
        documents: [
            .init(
                id: "one",
                title: "One",
                content: [
                    .element(.init("img", attributes: ["src": src])),
                    .element(.init("img", attributes: ["src": remote])),
                    .element(.init("img", attributes: ["src": "missing.png"])),
                ]
            )
        ]
    )
    #expect(throws: EBOOK.Failure.self) { try book.writeMarkdownDirectory(to: dir) }
    #expect(!FileManager.default.fileExists(atPath: dir.path))
    book.documents[0].content.removeLast()
    try book.writeMarkdownDirectory(to: dir)
    let text = try String(contentsOf: dir.appendingPathComponent("chapter-001.md"), encoding: .utf8)
    #expect(text.contains(remote))
    #expect(!text.contains("base64"))
    #expect(try Data(contentsOf: dir.appendingPathComponent("images/image-001.png")) == pixel)
}

@Test func markdownAndComicBuildersSupportSharedChapterAPI() throws {
    let chapter = BookChapter(id: "map", title: "Map", blocks: [.image(data: pixel, alternativeText: "Island")])
    let markdown = try EBOOKMarkdown.Builder(title: "Journey", authors: ["Ada"], language: .english)
        .addChapter(id: "intro", title: "Introduction", markdown: "A **new** route.")
        .addChapter(chapter)
        .addChapter(title: "Log") {
            BookBlock.heading("Morning", level: 2)
            for line in ["Sun", "Wind"] { BookBlock.paragraph(line) }
            BookBlock.paragraph([.bold([.text("Land")])])
        }.build()
    let updated = try markdown.addingChapter(title: "End", blocks: [.quote([.paragraph("Home")])])
    #expect(markdown.chapters.count == 3)
    #expect(updated.chapters.count == 4)
    #expect(updated.markdown().contains("**Land**"))
    #expect(updated.markdown().contains("# Log\n\n## Morning"))
    #expect(throws: BookAssetError.self) { try updated.addingChapter(chapter) }
    let book = try updated.ebook()
    #expect(book.metadata.title == "Journey")
    #expect(book.metadata.authors == ["Ada"])
    #expect(book.metadata.language == "en")
    #expect(book.chapters[1].id == "map")
    #expect(book.chapters[0].plainText().hasPrefix("Introduction"))
    #expect(try book.cbz().pages.map(\.data) == [pixel])
    #expect(try book.ebookMarkdown().ebook().metadata == book.metadata)

    let illustrated = try EBOOKMarkdown.Builder(editing: markdown).setCover(data: pixel)
        .addIllustration(data: pixel, to: "intro", alternativeText: "Map").build()
    #expect(try illustrated.ebook().coverData() == pixel)
    #expect(try illustrated.epub().ebook().coverData() == pixel)
    #expect(try illustrated.fb2().ebook().coverData() == pixel)
    #expect(try illustrated.cbz().pages.count == 2)
    #expect(try illustrated.ebook().ebookMarkdown().coverData == pixel)

    let comic = try CBZ.Builder(title: "Comic").addChapter(chapter).addPage(data: pixel).build()
    #expect(try comic.addingPage(data: pixel).pages.count == 3)
    #expect(comic.pages.count == 2)
    #expect(throws: BookAssetError.self) { try comic.addingChapter(title: "Text", blocks: [.paragraph("No")]) }
    let native: [any EbookConvertible] = [book, updated, comic, try book.epub(), try book.fb2()]
    for item in native {
        let result = try item.convert(to: .epub)
        #expect(try EBOOK(data: result.data).resources(matching: .images).first?.data() == pixel)
    }
}

@Test func markdownFolderResolvesLinksAndImages() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let images = dir.appendingPathComponent("images/maps", isDirectory: true)
    try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    try pixel.write(to: images.appendingPathComponent("old map.png"))
    try Data("unused".utf8).write(to: images.appendingPathComponent("unused.jpg"))
    let first = dir.appendingPathComponent("2.md")
    let second = dir.appendingPathComponent("10 final.md")
    try Data("# Start\n\n[Next](10%20final.md)\n\n![Here](./images/maps/old%20map.png)".utf8).write(to: first)
    try Data("# Finish\n\n![There](<images/maps/old map.png>)".utf8).write(to: second)
    let book = try EBOOK(contentsOf: dir)
    #expect(try EBOOK.detectFormat(of: dir) == .markdown)
    #expect(book.chapters.map(\.title) == ["Start", "Finish"])
    #expect(book.validate().isValid)
    #expect(book.resources.count == 1)
    #expect(try EBOOKMarkdown(directory: dir).ebook().resources.count == 1)
    #expect(try EBOOK(contentsOf: second).resources.count == 1)
    #expect(try EBOOK.Reader(contentsOf: dir).chapters.count == 2)
    #expect(throws: ReadingLimits.Failure.entryCount) {
        try EBOOK.Reader(contentsOf: dir, options: .init(limits: .init(maximumEntries: 2)))
    }
    for format in [EBOOK.Format.epub, .fb2(), .fb2(.zip)] {
        let converted = try book.convert(to: format)
        #expect(converted.warnings.isEmpty)
        let reopened = try EBOOK(data: converted.data)
        #expect(reopened.chapters.count == 2)
        #expect(try reopened.resources(matching: .images).first?.data() == pixel)
        #expect(!reopened.markdown().contains("10%20final.md"))
    }
}

@Test func markdownFolderRejectsMissingAndEscapingImages() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let images = dir.appendingPathComponent("images")
    try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let other = dir.appendingPathComponent("private.png")
    try pixel.write(to: other)
    try FileManager.default.createSymbolicLink(at: images.appendingPathComponent("link.png"), withDestinationURL: other)
    for src in ["images/link.png", "images/%2E%2E/private.png", "images/missing.png"] {
        try Data("![test](\(src))".utf8).write(to: dir.appendingPathComponent("one.md"))
        #expect(throws: (any Error).self) { try EBOOK(contentsOf: dir) }
        #expect(try EBOOK(markdownDirectory: dir, images: [src: pixel]).resources.count == 1)
    }
}

@Test func convertsAllFileAndDirectoryPairs() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: root) }
    let source = try EBOOK(markdown: "# One\n\nHello\n\n![Map](map.png)", images: ["map.png": pixel])
    let formats = ["epub", "fb2", "fb2.zip", "md", "cbz", "folder"]
    func url(_ name: String, _ type: String) -> URL {
        root.appendingPathComponent(name + "." + type, isDirectory: type == "folder")
    }
    for input in formats {
        let from = url("source", input)
        try source.export(to: from)
        for output in formats {
            let to = url("out-" + input, output)
            let warnings = try EBOOK.convert(from: from, to: to)
            let book = try EBOOK(contentsOf: to)
            #expect(try book.resources(matching: .images).first?.data() == pixel)
            if output == "cbz" { #expect(warnings.contains(.illustrationsOnly)) }
            if input != "cbz" && output != "cbz" { #expect(book.plainText().contains("Hello")) }
        }
    }
    #expect(throws: CocoaError.self) { try source.export(to: url("source", "md")) }
    #expect(throws: CBZ.Failure.self) { try EBOOK(markdown: "No pages").convert(to: .cbz) }
}

@Test func markdownSidecarPreservesPublicationAndStandaloneCover() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    var book = try EBOOK(markdown: "# Chapter\n\nText", language: "ru")
        .settingCover(data: pixel, attributes: ["alt": "Обложка"])
    book.metadata[.title] = ["Книга", "The Book"]
    book.metadata[.identifier] = ["urn:example:123", "urn:example:456"]
    book.metadata[.language] = ["ru", "en"]
    book.metadata[.subject] = ["Travel", "Maps"]
    book.metadata[.description] = ["С картинками"]
    book.metadata.contributors = [
        .init(
            name: "Ada Reed",
            roles: [.author, .illustrator],
            fileAs: "Reed, Ada",
            nameComponents: .init(first: "Ada", last: "Reed")
        ),
        .init(name: "Bob", roles: [.translator], isCreator: false, language: "ru"),
    ]
    book.metadata.series = [.init(name: "World", position: "1", children: [.init(name: "Europe", position: "2")])]
    book.metadata.additional = [.init("custom:label", value: "Value", kind: .property, attributes: ["id": "term"])]
    book.metadata.vocabularies = ["custom": "https://example.org/"]
    book.pageProgressionDirection = .rightToLeft
    try book.writeMarkdownDirectory(to: dir)
    let json = try String(contentsOf: dir.appendingPathComponent("metadata.json"), encoding: .utf8)
    #expect(json.contains("images/cover.png"))
    #expect(!json.contains(pixel.base64EncodedString()))
    #expect(try Data(contentsOf: dir.appendingPathComponent("images/cover.png")) == pixel)
    let parsed = try EBOOKMarkdown(directory: dir)
    #expect(parsed.metadata == book.metadata)
    #expect(parsed.coverData == pixel)
    let restored = try EBOOK(contentsOf: dir)
    #expect(restored.metadata == book.metadata)
    #expect(restored.coverAttributes == book.coverAttributes)
    #expect(restored.pageProgressionDirection == .rightToLeft)
    #expect(try restored.coverData() == pixel)
    #expect(try EBOOK(markdownDirectory: dir, language: "de").metadata.languages == ["de", "en"])
    #expect(try EBOOK.readMetadata(from: dir) == book.metadata)
    #expect(try EBOOK.readCover(from: dir) == pixel)
    #expect(throws: ReadingLimits.Failure.entryCount) {
        try EBOOK.Reader(contentsOf: dir, options: .init(limits: .init(maximumEntries: 2)))
    }
    let cover = dir.appendingPathComponent("images/cover.png")
    try FileManager.default.removeItem(at: cover)
    try FileManager.default.createSymbolicLink(
        at: cover,
        withDestinationURL: dir.appendingPathComponent("chapter-001.md")
    )
    #expect(throws: BookAssetError.self) { try EBOOK(contentsOf: dir) }
}

@Test func epubMarkdownModelAndDirectoryRoundTrip() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let source = try EBOOK.Builder(title: "Atlas", authors: ["Alice"], language: .english)
        .addChapter(id: "one", title: "Maps", blocks: [.image(data: pixel, alternativeText: "Map")])
        .setCover(data: pixel).build()
    let epub = try source.epub()
    let markdown = try epub.markdown()
    #expect(markdown.metadata.title == "Atlas")
    #expect(markdown.coverData == pixel)
    let text: String = markdown.markdown()
    #expect(text.contains("Map"))
    try markdown.writeMarkdownDirectory(to: dir)
    #expect(
        try FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("images").path) == ["cover.png"]
    )
    let restored = try EBOOK(contentsOf: dir)
    #expect(restored.resources.filter { $0.mediaType.isImage }.count == 1)
    for format in [EBOOK.Format.epub, .fb2(), .fb2(.zip)] {
        let output = try EBOOK(data: restored.data(as: format))
        #expect(output.metadata.title == "Atlas")
        #expect(output.metadata.authors == ["Alice"])
        #expect(output.metadata.language == "en")
        #expect(try output.coverData() == pixel)
    }
}
