import EBOOK
import EBOOKCore
import EPUB
import FB2
import Foundation
import Testing
import ZIPFoundation

@Test(arguments: [EPUB.Version.epub2, .epub3])
func roundTripsPageListsAndMetadataInBothEPUBVersions(version: EPUB.Version) throws {
    let created = try bookWithPagesAndCredits(version: version)
    let data = try created.data()
    var book = try EPUB(data: data, linkValidation: .onOpen)
    let pageList = try book.pageList()
    let pages = try #require(pageList)
    #expect(pages.title == "Printed pages")
    #expect(pages.pages.map(\.label) == ["iv", "1", "2"])
    #expect(pages.page(labeled: "2")?.href == "text-main.xhtml#p2")
    #expect(book.authors == ["Writer"])
    #expect(book.illustrators.map(\.name) == ["Illustrator"])
    #expect(book.translators.first?.fileAs == "Translator, A.")
    #expect(book.series.first?.name == "Books")
    #expect(book.series.first?.position == (version == .epub2 ? "2" : "2.1"))
    #expect(book.packageMetadata.values(for: .publisher).first?.text == "Press")
    #expect(book.packageMetadata.values(for: .rights).first?.language == "en")
    let metadata: PublicationMetadata = book.metadata
    #expect(metadata.authors == ["Writer"])
    #expect(metadata.languages == ["en"])
    #expect(metadata.identifier == book.identifier)
    #expect(metadata[.subject] == ["Fiction"])
    #expect(metadata[.publisher] == ["Press"])
    #expect(metadata[.description] == ["A short book."])
    #expect(metadata.contributors.first { $0.roles.contains(.translator) }?.fileAs == "Translator, A.")
    #expect(metadata.series.first?.position == (version == .epub2 ? "2" : "2.1"))
    #expect(try EBOOK(epub: book).metadata == metadata)
    if version == .epub2 {
        #expect(pages.pages.first?.ncx == .init(kind: .front, value: "4", id: "page-1"))
        #expect(pages.pages.dropFirst().first?.ncx?.kind == .normal)
    } else {
        #expect(pages.pages.allSatisfy { $0.ncx == nil })
        #expect(book.packageMetadata.entries.contains { $0.kind == .property("local:shelf") })
        #expect(book.series.first?.identifier == "urn:example:series")
        #expect(book.collections.last?.parentID == "series-main")
        #expect(metadata.series.first?.children.first?.name == "Subseries")
        #expect(metadata.vocabularies["local"] == "https://example.com/vocab/")
        #expect(metadata.additional.contains { $0.name == "local:shelf" && $0.value == "Fiction" })
    }

    let title = "Retitled & <updated>"
    try book.replaceTitle(with: title)
    let output = try book.data()
    let reopened = try EPUB(data: output, linkValidation: .onOpen)
    #expect(reopened.title == title)
    #expect(reopened.packageMetadata.values(for: .title).first?.content == [.text(title)])
    #expect(try reopened.pageList() == pages)
    #expect(reopened.contributors == book.contributors)
    #expect(reopened.collections == book.collections)
    #expect(reopened.packageMetadata == book.packageMetadata)
    let nav = try #require(book.navigationDocument)
    #expect(try reopened.resourceData(id: nav.id) == book.resourceData(id: nav.id))
}

@Test(arguments: [EPUB.Version.epub2, .epub3])
func refusesPagesWithMissingAnchorsBeforeCreationReturns(version: EPUB.Version) throws {
    #expect(throws: EPUB.Failure.self) {
        try bookWithPagesAndCredits(
            version: version,
            overridePage: .init(label: "1", href: "text-main.xhtml#missing")
        )
    }
}

@Test func readsHiddenNestedEPUB3PageListsWithImageLabels() throws {
    let original = try bookWithPagesAndCredits(version: .epub3)
    let data = try original.data()
    let zip = try Archive(data: data, accessMode: .read)
    let source = try makeEPUBArchive(
        zip.map { entry in
            let data = try extract(entry.path, from: zip)
            guard entry.path == "navigation.xhtml" else { return (entry.path, data) }
            let html = String(decoding: data, as: UTF8.self)
            let start = try #require(html.range(of: #"<nav epub:type="page-list">"#))
            let end = try #require(html.range(of: "</nav>", range: start.lowerBound..<html.endIndex))
            return (
                entry.path,
                Data(
                    html.replacingCharacters(
                        in: start.lowerBound..<end.upperBound,
                        with: """
                            <nav epub:type="page-list" hidden="hidden"><ol><li><span>Group</span><ol>
                              <li><a href="text-main.xhtml#p1"><img src="label.png" alt="Page one"/></a></li>
                              <li><a href="text-main.xhtml#p2">Page <em>two</em></a></li>
                            </ol></li></ol></nav>
                            """
                    ).utf8
                )
            )
        }
    )
    let book = try EPUB(data: source)
    #expect(try book.pageList()?.pages.map(\.label) == ["Page one", "Page two"])
    #expect(try book.pageListDiagnostics().isEmpty)
}

@Test func roundTripsAllFB2DescriptionGroupsAndCredits() throws {
    var book = try bookWithFB2Metadata()
    let before = try #require(book.description)
    #expect(book.authors.first?.homePages == ["https://example.com/author"])
    #expect(book.translators.map(\.nickname) == ["Translator"])
    #expect(book.illustrators == ["Illustrator"])
    #expect(book.series.first?.children.first?.number == "2")
    #expect(before.titleInfo?.keywords?.value == "fiction, sample")
    #expect(before.titleInfo?.annotation?.blocks.count == 1)
    #expect(before.sourceTitleInfo?.title?.value == "Original")
    #expect(before.documentInfo?.publishers.first?.nickname == "Copyright holder")
    #expect(before.documentInfo?.history?.blocks.count == 1)
    #expect(before.publishInfo?.series.first?.number == "2")
    #expect(before.outputs.first?.rules.count == 2)
    let metadata: PublicationMetadata = book.metadata
    #expect(metadata.authors == ["Ada Author"])
    #expect(metadata.languages == ["en"])
    #expect(metadata.identifiers == ["test-metadata", "urn:isbn:9781234567890"])
    #expect(metadata[.subject] == ["sf", "fiction", "sample"])
    #expect(metadata[.description] == ["Annotated"])
    #expect(metadata[.publisher] == ["Press"])
    #expect(metadata[.date] == ["1900-01-01"])
    #expect(metadata[.source] == ["https://example.com/source"])
    #expect(metadata.contributors.first { $0.roles.contains(.illustrator) }?.language == "en")
    #expect(metadata.contributors.first { $0.roles.contains(.translator) }?.name == "Translator")
    #expect(metadata.series.first?.children.first?.position == "2")
    #expect(metadata.additional.contains { $0.name == "custom" && $0.value == "Custom information" })
    #expect(try EBOOK(fb2: book).metadata == metadata)

    try book.replaceTitle(with: "Retitled")
    let reopened = try FB2(data: book.data(container: .zip))
    var expected = before
    expected.titleInfo?.title?.value = "Retitled"
    #expect(reopened.description == expected)
}

#if os(macOS) || os(Linux)
    @Test(
        .enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"] != nil),
        arguments: [EPUB.Version.epub2, .epub3]
    )
    func pageListsAndCreditsPassEPUBCheckBeforeAndAfterTitleEdit(version: EPUB.Version) throws {
        let executable = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"])
        let folder = try epubTestDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        var book = try bookWithPagesAndCredits(version: version)
        let original = folder.appendingPathComponent("pages.epub")
        try book.write(to: original)
        let edited = folder.appendingPathComponent("edited.epub")
        try book.replaceTitle(with: "Edited title")
        try book.write(to: edited)
        for url in [original, edited] {
            let validator = Process()
            validator.executableURL = URL(fileURLWithPath: executable)
            validator.arguments = [url.path]
            try validator.run()
            validator.waitUntilExit()
            #expect(validator.terminationStatus == 0)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_FB2_SCHEMA"] != nil))
    func fb2DescriptionPassesPinnedXSD() throws {
        let schema = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_FB2_SCHEMA"])
        let folder = try epubTestDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("metadata.fb2")
        try bookWithFB2Metadata().write(to: url)
        let validator = Process()
        validator.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        validator.arguments = ["xmllint", "--nonet", "--noout", "--schema", schema, url.path]
        try validator.run()
        validator.waitUntilExit()
        #expect(validator.terminationStatus == 0)
    }
#endif

private func bookWithPagesAndCredits(
    version: EPUB.Version,
    overridePage: EPUB.PageReference? = nil
) throws -> EPUB {
    let front = EPUB.XHTMLContentDocument(
        id: "front",
        title: "Foreword",
        blocks: [
            .init(content: [.text("Preface")], attributes: ["id": "p-iv"])
        ]
    )
    let main = EPUB.XHTMLContentDocument(
        id: "main",
        title: "Chapter",
        blocks: [
            .init(content: [.text("First page")], attributes: ["id": "p1"]),
            .init(content: [.text("Second page")], attributes: ["id": "p2"]),
        ]
    )
    let pages = EPUB.PageList(
        title: "Printed pages",
        pages: [
            .init(label: "iv", href: front.href + "#p-iv", ncx: .init(kind: .front, value: "4")),
            overridePage ?? .init(label: "1", href: main.href + "#p1"),
            .init(label: "2", href: main.href + "#p2"),
        ]
    )
    var metadata: [EPUB.MetadataEntry] = [
        .dublinCore(.publisher, "Press"), .dublinCore(.rights, "Sample", attributes: ["xml:lang": "en"]),
        .dublinCore(.subject, "Fiction"), .dublinCore(.description, "A short book."),
    ]
    if version == .epub3 { metadata.append(.property("local:shelf", "Fiction")) }
    let collections: [EPUB.Collection] =
        version == .epub2
        ? [.init(name: "Books", position: "2")]
        : [
            .init(name: "Books", position: "2.1", identifier: "urn:example:series", id: "series-main"),
            .init(name: "Subseries", position: "1", parentID: "series-main"),
        ]
    return try EPUB(
        version: version,
        title: "A book",
        language: "en",
        authors: ["Writer"],
        contentDocuments: [front, main],
        pageList: pages,
        contributors: [
            .init(name: "Illustrator", roles: [.illustrator], id: "illustrator"),
            .init(name: "Translator", roles: [.translator], fileAs: "Translator, A.", language: "en"),
        ],
        collections: collections,
        additionalMetadata: metadata,
        metadataPrefixes: version == .epub3 ? "local: https://example.com/vocab/" : nil
    )
}

private func bookWithFB2Metadata() throws -> FB2 {
    let nested = FB2.Series(name: "Volume", number: 2, language: "en")
    let author = FB2.Author(
        firstName: "Ada",
        lastName: "Author",
        homePages: ["https://example.com/author"],
        emails: ["author@example.com"],
        id: "person",
        nameLanguages: [.firstName: "en"]
    )
    let annotation = FB2.Annotation(blocks: [.richParagraph([.italic([.text("Annotated")])])], id: "annotation")
    let title = FB2.TitleInfo(
        title: .init("Translated book", language: "en"),
        language: "en",
        authors: [author],
        genres: [.init("sf", match: "95")],
        annotation: annotation,
        keywords: .init("fiction, sample", language: "en"),
        date: .init("1900", value: "1900-01-01"),
        sourceLanguage: "fr",
        translators: [.init(nickname: "Translator")],
        series: [.init(name: "Series", children: [nested])]
    )
    let original = FB2.TitleInfo(title: .init("Original"), language: "fr", authors: [author])
    let document = FB2.DocumentInfo(
        authors: [.init(nickname: "Digitizer")],
        date: .init("2026", value: "2026-01-01"),
        identifier: "test-metadata",
        version: "1.2",
        program: .init("Editor"),
        sourceURLs: ["https://example.com/source"],
        sourceOCR: .init("Scanner"),
        history: .init(blocks: [.richParagraph([.text("Updated")])]),
        publishers: [.init(nickname: "Copyright holder")]
    )
    let description = FB2.Description(
        titleInfo: title,
        sourceTitleInfo: original,
        documentInfo: document,
        publishInfo: .init(
            bookName: .init("Printed book"),
            publisher: .init("Press"),
            city: .init("Paris"),
            year: "1900",
            isbn: .init("9781234567890"),
            series: [nested]
        ),
        customInfo: [
            .illustrator("Illustrator", language: "en"), .init(type: "custom", text: .init("Custom information")),
        ],
        outputs: [
            .init(
                mode: .paid,
                includeAll: .allow,
                price: "1.50",
                currency: "USD",
                rules: [
                    .part(.init(href: "#chapter", include: .require)),
                    .documentClass(
                        .init(
                            name: "digital",
                            create: .allow,
                            price: "1.25",
                            parts: [.init(href: "#chapter", include: .allow)]
                        )
                    ),
                ]
            )
        ]
    )
    return try FB2(
        description: description,
        sections: [.init(id: "chapter", content: .blocks([.paragraph("Text")]))]
    )
}

@Test
func roundTripsTypedPublicationMetadataAcrossFormats() throws {
    let language = LanguageTag(rawValue: "sr-Latn-RS")
    let uuid = try #require(UUID(uuidString: "DAA7ABCD-A147-4BE1-9FD0-E57098CBF325"))
    let identifier = PublicationIdentifier.uuid(uuid)
    let epubBuilder = EPUB.Builder(title: "Atlas", language: language, identifier: identifier)
    epubBuilder
        .addContentDocument(id: "map", title: "Map", blocks: [.init(content: [.text("Map")])])
        .addMetadata(.identifier(.isbn("9780306406157")))
        .addMetadata(.identifier(.issn("1046-8188")))
    let epub = try EPUB(data: epubBuilder.build().data())
    #expect(epub.languageTag == language)
    #expect(epub.identifier == "urn:uuid:daa7abcd-a147-4be1-9fd0-e57098cbf325")
    #expect(epub.metadata.publicationIdentifiers == [identifier, .isbn("9780306406157"), .issn("1046-8188")])

    let fb2 = try FB2.Builder(
        title: "Atlas",
        language: language,
        authors: [.init(nickname: "Writer")],
        identifier: identifier
    )
    .addSection(title: "Map", blocks: [.paragraph("Map")])
    .build()
    #expect(fb2.languageTag == language)
    #expect(fb2.description?.documentInfo?.identifier == identifier.rawValue)

    let ebook = EBOOK.Builder(title: "Atlas", language: language, identifier: .doi("10.1000/182")).build()
    #expect(ebook.metadata.languageTag == language)
    #expect(ebook.metadata.identifier == "https://doi.org/10.1000/182")

    let resource = EPUB.Asset(
        id: "map",
        mediaType: .xhtml,
        source: .file(path: "map.xhtml", data: Data())
    )
    #expect(resource.mediaType == .xhtml)
    #expect(resource.mediaType.rawValue == "application/xhtml+xml")
    #expect(FB2.Attachment(id: "image", mediaType: .png, data: Data()).mediaType == "image/png")
}
