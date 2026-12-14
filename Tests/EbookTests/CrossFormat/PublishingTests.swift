import EBOOK
import EPUB
import FB2
import Testing

#if canImport(FoundationEssentials)
    import FoundationEssentials
    #if os(macOS) || os(Linux)
        import class Foundation.FileManager
        import class Foundation.Process
        import class Foundation.ProcessInfo
    #endif
#else
    import Foundation
#endif

private let spread = Data(
    base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAcAAAACAQMAAACuUVQjAAAAA1BMVEX/AAAZ4gk3AAAADElEQVQI12NgYGAAAAAEAAEnNCcKAAAAAElFTkSuQmCC"
)!

private func novel(chapterPath: String = "text/road-1.xhtml") throws -> EBOOK {
    try EBOOK.Builder(title: "旅", authors: ["Alex"], language: "ja")
        .applyTheme(.lightNovel)
        .setCover(data: spread)
        .addTitlePage(cover: spread, illustrator: "Yuki")
        .addIllustrations(id: "art", title: "Illustrations", images: [spread, spread], layout: .fixedLayout)
        .addDedication(blocks: [.paragraph("For a friend")])
        .addEpigraph(blocks: [.paragraph("A long road")])
        .addPreface(blocks: [.paragraph("Hello")])
        .addChapter(
            id: "main",
            title: "Chapter",
            path: chapterPath,
            blocks: [.paragraph([.ruby("旅", reading: "たび")])]
        )
        .addAfterword(blocks: [.paragraph("End")])
        .addGlossary(entries: [("旅", "Journey")])
        .addCredits(entries: [("Art", "Yuki")])
        .addCopyright(blocks: [.paragraph("© Alex")])
        .addAboutAuthor(blocks: [.paragraph("Author bio")])
        .build()
}

@Test func publishingPagesShareAssetsAndRoundTrip() throws {
    let book = try novel()
    #expect(book.resources.filter { $0.mediaType.isImage }.count == 1)
    #expect(book.chapters.count == 12)
    #expect(book.navigation.count == 11)
    #expect(book.documents.first?.content.first?.element?.name == "img")
    let epub = try EPUB(data: book.epub().data(), linkValidation: .onOpen)
    #expect(try epub.tableOfContents().count == 11)
    let page = try #require(epub.readingOrder.first { $0.resourceID == "art-2" })
    #expect(epub.effectiveRendition(for: page).layout == .prePaginated)
    #expect(try epub.fixedLayoutDimensions(for: page) != nil)
    #expect(try String(decoding: epub.resourceData(id: "main"), as: UTF8.self).contains("<ruby>旅<rt>たび</rt></ruby>"))
    let fb2 = try book.fb2()
    #expect(fb2.linkDiagnostics.isEmpty)
    #expect(try String(decoding: fb2.data(), as: UTF8.self).contains("旅 (たび)"))
}

@Test func publishingStylesAndRuby() throws {
    let style = BookStyle().height(.vh(95)).width(.vw(85)).aspectRatio(2, 3).writingMode(.verticalRL)
        .textCombine(.all).textEmphasis(.dot).lineBreak(.strict).objectFit(.contain)
        .hyphens(.auto).breakBefore(.page).breakAfter(.avoid).breakInside(.avoid)
    #expect(style[.height] == "95vh")
    #expect(style[.width] == "85vw")
    #expect(style[.writingMode] == "vertical-rl")
    #expect(style[.aspectRatio] == "2 / 3")
    #expect(style[.textCombine] == "all")
    #expect(BookTheme.classic.stylesheet.css.contains("Georgia"))
    #expect(BookTheme.manga.stylesheet.css.contains(".illustration"))
    let chapter = BookChapter(title: "A", blocks: [.paragraph([.ruby("旅", reading: "たび")])])
    let fb2 = try FB2(title: "A", language: "ja", authors: [.init(nickname: "Y")], chapters: [chapter])
    #expect(try String(decoding: fb2.data(), as: UTF8.self).contains("旅 (たび)"))
}

@Test func publishingIllustrationsAreAtomic() throws {
    let builder = EBOOK.Builder(title: "Book", language: "en")
    #expect(throws: EBOOK.Failure.self) {
        try builder.addIllustrations(id: "pages", title: "Art", images: [spread, Data()], layout: .fixedLayout)
    }
    #expect(builder.build().documents.isEmpty)
    let book = try builder.addIllustrations(
        title: "Art",
        illustrations: [
            .init(data: spread, alternativeText: "Red", caption: "Caption"), .init(data: spread),
        ],
        layout: .continuous
    ).build()
    #expect(book.chapters.count == 1)
    #expect(book.chapters.first?.content.count == 3)
    #expect(book.chapters.first?.content[1].element?.text == "Caption")
}

private let appleProfile = EBOOK.EPUBProfile.appleBooks(
    specifiedFonts: true,
    startPage: .chapter("main"),
    scrollAxis: .vertical
)

@Test func publishingAppleProfileAndStartPage() throws {
    let book = try novel(chapterPath: "text/road 1.xhtml")
    let epub = try EPUB(data: book.epub(profile: appleProfile).data(), linkValidation: .onOpen)
    let start = try #require(epub.landmarks()?.entries.first)
    #expect(start.href == "text/road%201.xhtml")
    #expect(start.roles.map(\.rawValue).contains("ibooks:reader-start-page"))
    #expect(epub.metadata.additional.contains { $0.name == "ibooks:specified-fonts" && $0.value == "true" })
    #expect(epub.metadata.additional.contains { $0.name == "ibooks:scroll-axis" && $0.value == "vertical" })
    #expect(try book.epub().landmarks() == nil)
    #expect(try book.validate(for: .appleBooks(startPage: .chapter("bad"))) == [.missingStartPage("bad")])
    #expect(throws: EBOOK.Failure.unknownDocument("bad")) {
        try book.epub(profile: .appleBooks(startPage: .chapter("bad")))
    }
}

@Test(arguments: [EBOOK.EPUBProfile.standard, .appleBooks, .kindle, .googlePlayBooks, .kobo, .universal])
func publishingProfiles(profile: EBOOK.EPUBProfile) throws {
    let book = try novel()
    #expect(try book.validate(for: profile).isEmpty)
}

@Test func publishingDetectsOversizedArt() throws {
    var large = spread
    large.replaceSubrange(16..<24, with: [0, 0, 11, 184, 0, 0, 11, 184])
    let book = try EBOOK.Builder(title: "A", language: "en").setCover(data: large)
        .addChapter(title: "A", blocks: [.paragraph("Text")]).build()
    #expect(throws: EBOOK.ProfileError.self) { try book.epub(profile: .appleBooks) }
    #expect(try book.epub(profile: .appleBooks, allowingIssues: true).coverImage != nil)
    #expect(try book.validate(for: .appleBooks).contains(.oversizedImage("cover-1", width: 3000, height: 3000)))
}

@Test func publishingVolumesKeepNotesAndFilterReferences() throws {
    let note = Note(id: "n", blocks: [.init(content: [.text("A note")])])
    let source = try EBOOK.Builder(title: "Story", authors: ["A"], language: "en")
        .setCover(data: spread)
        .addChapter(
            id: "first",
            title: "First",
            path: "first.xhtml",
            blocks: [
                .paragraph([note.reference(), .link(to: "second.xhtml", [.text("Next")])])
            ]
        )
        .addChapter(id: "second", title: "Second", path: "second.xhtml", blocks: [.paragraph("Ending")]).build()
    let merged = try EBOOK.merging([source, source])
    #expect(merged.navigation.map(\.children.count) == [2, 2])
    #expect(try merged.epub().linkDiagnostics().isEmpty)
    #expect(try merged.fb2().linkDiagnostics.isEmpty)
    let parts = try source.splitting(by: .chapterCount(1))
    #expect(parts.count == 2)
    #expect(parts[0].documents.count == 2)
    #expect(parts[1].documents.count == 1)
    #expect(parts[0].metadata.identifier != parts[1].metadata.identifier)
    let sample = try source.sample(chapterCount: 1)
    #expect(sample.documents == parts[0].documents)
    #expect(sample.navigation.count == 1)
    #expect(try sample.epub().linkDiagnostics().isEmpty)
    #expect(try sample.fb2().linkDiagnostics.isEmpty)
    #expect(throws: EBOOK.ChapterEditError.invalidSelection) { try source.splitting(by: .chapterCount(0)) }
}

private func checkImages(_ backend: EBOOK.ImageBackend) throws {
    let parts = try EBOOK.splittingSpreads([spread], direction: .rightToLeft, backend: backend)
    #expect(parts.compactMap { ImageInfo(data: $0)?.width } == [4, 3])
    let source = try EBOOK.Builder(title: "A", language: "en").setCover(data: spread)
        .addIllustrations(title: "Art", images: [spread, spread]).build()
    let book = try source.optimizingImages(maxWidth: 4, maxHeight: 3, format: .jpeg, backend: backend)
    let image = try #require(book.resources.first { $0.mediaType.isImage })
    #expect(image.mediaType == .jpeg)
    guard case let .file(path, data) = image.source else {
        Issue.record("No local image")
        return
    }
    #expect(path.hasSuffix(".jpg"))
    #expect(ImageInfo(data: data)?.width == 4)
    #expect(try book.epub().linkDiagnostics().isEmpty)
    #expect(source.resources.first?.mediaType == .png)
}

#if canImport(ImageIO) && canImport(CoreGraphics)
    @Test func publishingImageIO() throws { try checkImages(.automatic) }
#endif

#if os(macOS) || os(Linux)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_MAGICK"] != nil))
    func publishingImageMagick() throws {
        let path = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_MAGICK"])
        try checkImages(.imageMagick(URL(fileURLWithPath: path)))
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_TEST_FONT"] != nil))
    func publishingFontTools() throws {
        let env = ProcessInfo.processInfo.environment
        let font = try Data(contentsOf: URL(fileURLWithPath: #require(env["SWIFT_EBOOK_TEST_FONT"])))
        let tool = URL(fileURLWithPath: try #require(env["SWIFT_EBOOK_PYFTSUBSET"]))
        let source = try novel().addingFont(data: font, family: "Demo")
        let book = try source.subsettingFonts(using: tool, additionalText: "ABC")
        let asset = try #require(book.resources.first { $0.mediaType.isFont })
        guard case let .file(_, bytes) = asset.source else {
            Issue.record("No subset")
            return
        }
        #expect(bytes.count < font.count)
        #expect(
            try book.epub(profile: .appleBooks).metadata.additional.contains { $0.name == "ibooks:specified-fonts" }
        )
    }

    @Test(
        .enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"] != nil),
        arguments: [[appleProfile], [.kindle], [.universal, appleProfile]]
    )
    func publishingEPUBCheck(profiles: [EBOOK.EPUBProfile]) throws {
        let directory = try epubTestDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("novel.epub")
        var sample = try novel()
        sample.pageProgressionDirection = .rightToLeft
        try sample.epub(profiles: profiles).write(to: url)
        let check = Process()
        let path = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"])
        check.executableURL = URL(fileURLWithPath: path)
        check.arguments = [url.path]
        try check.run()
        check.waitUntilExit()
        #expect(check.terminationStatus == 0)
    }
#endif

@Test func publishingTargetChecksAndOverrides() throws {
    var book = try EBOOK.Builder(title: "Guide", language: .english)
        .addChapter(title: "A", blocks: [.paragraph("Read")]).build()
    book.documents[0].properties = [.scripted]
    #expect(try book.validate(for: .googlePlayBooks).contains(.scriptedContent("chapter-1")))
    #expect(throws: EBOOK.ProfileError.self) { try book.epub(profile: .googlePlayBooks) }
    let gif = Data("GIF89a".utf8) + Data([1, 0, 1, 0, 0, 0, 0])
    let illustrated = try book.settingCover(data: gif)
    #expect(try illustrated.validate(for: .kindle).contains(.nonPreferredImage("cover-1")))
    let kindle = try illustrated.epub(profile: .kindle)
    #expect(kindle.coverImage?.id == "cover-1")
    #expect(try kindle.landmarks()?.entries.first?.roles == [.tableOfContents])
    #expect(kindle.readingOrder.first?.resourceID == kindle.navigationDocument?.id)
}

@Test func publishingSampleOmitsUnselectedImagesAndNotes() throws {
    let hidden = Note(id: "hidden", blocks: [.init(content: [.text("Spoiler")])])
    let book = try EBOOK.Builder(title: "A", language: .english)
        .addChapter(title: "A", blocks: [.paragraph("Intro")])
        .addChapter(title: "B", blocks: [.image(data: spread), .paragraph([hidden.reference()])]).build()
    let sample = try book.sample(chapterCount: 1)
    #expect(sample.documents.count == 1)
    #expect(sample.resources.isEmpty)
    #expect(try sample.epub().linkDiagnostics().isEmpty)
    #expect(book.documents.count == 3)
}

@Test func publishingFontEngineReceivesRuby() throws {
    let mockFont = Data([0, 1, 0, 0, 1, 2, 3])
    let source = try novel().addingFont(data: mockFont, family: "Example")
    let book = try source.subsettingFonts(additionalText: "Ж") { input, scalars in
        #expect(Set("旅たびЖ".unicodeScalars).isSubset(of: scalars))
        return input
    }
    #expect(book.resources == source.resources)
    #expect(throws: EBOOK.MediaError.self) { try book.subsettingFonts { _, _ in Data() } }
}

@Test(arguments: [EPUB.PageProgressionDirection.leftToRight, .rightToLeft, .default])
func publishingReadingDirection(direction: EPUB.PageProgressionDirection) throws {
    let source = try EBOOK.Builder(title: "Book", language: "ja")
        .setReadingDirection(direction)
        .addChapter(id: "first", title: "A", blocks: [.paragraph("ABC").direction(.leftToRight)])
        .addChapter(id: "second", title: "B", blocks: [.paragraph("日本語").writingMode(.verticalRL)])
        .build()
    let epub = try EPUB(data: source.epub(profile: .appleBooks).data())
    #expect(epub.pageProgressionDirection == direction)
    #expect(epub.readingOrder.map(\.resourceID) == ["first", "second"])
    #expect(try String(decoding: epub.resourceData(id: "first"), as: UTF8.self).contains("dir=\"ltr\""))
    let reopened = try EBOOK(epub: epub)
    #expect(try reopened.epub().pageProgressionDirection == direction)
    #expect(try reopened.sample(chapterCount: 1).pageProgressionDirection == direction)
    #expect(try EBOOK.merging([source, source]).pageProgressionDirection == direction)
    #expect(try source.epub(version: .epub2).pageProgressionDirection == nil)
}

@Test func publishingCombinesProfilesInOneNavigationDocument() throws {
    let source = try novel(chapterPath: "text/road 1.xhtml")
    let profiles: [EBOOK.EPUBProfile] = [
        .kindle, .appleBooks(startPage: .chapter("main")), .kobo, .appleBooks(scrollAxis: .vertical),
        .googlePlayBooks, .kindle, .appleBooks(specifiedFonts: true), .appleBooks,
    ]
    let epub = try EPUB(data: source.epub(profiles: profiles).data(), linkValidation: .onOpen)
    let nav = try #require(epub.navigationDocument)
    #expect(epub.readingOrder.filter { $0.resourceID == nav.id }.count == 1)
    #expect(epub.readingOrder.first?.resourceID == nav.id)
    let landmarks = try #require(try epub.landmarks())
    #expect(landmarks.entries.count == 2)
    #expect(landmarks.entries.first?.href == "text/road%201.xhtml")
    #expect(landmarks.entries.first?.roles.map(\.rawValue).contains("ibooks:reader-start-page") == true)
    #expect(landmarks.entries.last?.roles == [.tableOfContents])
    #expect(landmarks.entries.last?.href == nav.href)
    #expect(try epub.landmarkDiagnostics().isEmpty)
    for name in ["ibooks:specified-fonts", "ibooks:scroll-axis"] {
        #expect(epub.metadata.additional.filter { $0.name == name }.count == 1)
    }
    let universal = try source.epub(profiles: [.universal, appleProfile, .universal])
    #expect(try universal.landmarks() == landmarks)
    #expect(try universal.resourceData(id: nav.id) == epub.resourceData(id: nav.id))
    #expect(universal.readingOrder == epub.readingOrder)
    #expect(universal.resources.map(\.id) == epub.resources.map(\.id))
    let standard = try source.epub()
    #expect(universal.resources.count == standard.resources.count)
    #expect(try source.epub(profiles: []).landmarks() == nil)
    #expect(try source.epub(profiles: [.standard, .standard]).readingOrder == standard.readingOrder)
}

@Test func publishingConflictsCannotSilentlyOverrideSettings() throws {
    let book = try novel()
    let opposite = EBOOK.EPUBProfile.appleBooks(
        specifiedFonts: false,
        startPage: .chapter("art"),
        scrollAxis: .horizontal
    )
    let expected: [EBOOK.ProfileIssue] = [
        .conflictingAppleSetting(.specifiedFonts), .conflictingAppleSetting(.startPage),
        .conflictingAppleSetting(.scrollAxis),
    ]
    for profiles in [[appleProfile, opposite, appleProfile], [opposite, appleProfile]] {
        #expect(try book.validate(for: profiles) == expected)
        #expect(throws: EBOOK.ProfileError.self) { try book.epub(profiles: profiles, allowingIssues: true) }
    }
}

@Test func publishingChecksAllProfilesOnSameBook() throws {
    var source = try EBOOK.Builder(title: "Combined", language: .english)
        .addChapter(id: "a", title: "A", blocks: [.paragraph("Start")]).build()
    source.documents[0].properties = [.scripted]
    let profiles: [EBOOK.EPUBProfile] = [.standard, .googlePlayBooks, .appleBooks, .kindle, .kobo, .googlePlayBooks]
    let expected: [EBOOK.ProfileIssue] = [.missingCover, .scriptedContent("a")]
    #expect(try source.validate(for: profiles) == expected)
    #expect(try source.validate(for: .universal) == expected)
    #expect(
        try source.validate(for: [.universal, .appleBooks(startPage: .chapter("bad"))]) == [.missingStartPage("bad")]
            + expected
    )
    #expect(throws: EBOOK.ProfileError.self) { try source.epub(profile: .universal) }
    let epub = try source.epub(profiles: profiles, allowingIssues: true)
    #expect(try epub.landmarks()?.entries.first?.roles == [.tableOfContents])
    let image = try source.settingCover(data: Data("BM".utf8), mediaType: .bmp)
    #expect(
        try image.validate(for: .universal) == [
            .unknownImageSize("cover-1"), .nonPreferredImage("cover-1"), .unsupportedImage("cover-1"),
            .scriptedContent("a"),
        ]
    )
}
