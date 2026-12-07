import EBOOK
import EBOOKCore
import EPUB
import Foundation
import Testing
import ZIPFoundation

private let container = """
    <?xml version="1.0" encoding="UTF-8"?>
    <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
      <rootfiles>
        <rootfile full-path="OEBPS/book.opf" media-type="application/oebps-package+xml"/>
      </rootfiles>
    </container>
    """

private let dublinCore = """
    <dc:identifier id="id" opf:scheme="UUID">urn:uuid:dfbc3821-f690-4fe4-be8b-d96458dd2467</dc:identifier>
    <dc:title xml:lang="ru">Старое издание</dc:title>
    <dc:language>ru</dc:language>
    <dc:creator opf:role="aut" opf:file-as="Иванова, Анна">Анна Иванова</dc:creator>
    <dc:date opf:event="publication">2011-01-01</dc:date>
    """

private let coverMetadata = #"<meta name="cover" content="cover-image"/>"#

private let ncx = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE ncx PUBLIC "-//NISO//DTD ncx 2005-1//EN" "http://www.daisy.org/z3986/2005/ncx-2005-1.dtd">
    <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1" xml:lang="ru">
      <head>
        <meta name="dtb:uid" content="urn:uuid:dfbc3821-f690-4fe4-be8b-d96458dd2467"/>
        <meta name="dtb:depth" content="2"/>
        <meta name="dtb:totalPageCount" content="0"/>
        <meta name="dtb:maxPageNumber" content="0"/>
      </head>
      <docTitle><text>Старое издание</text></docTitle>
      <navMap>
        <navPoint id="nav-chapter" playOrder="1">
          <navLabel><text>Глава</text></navLabel>
          <content src="../chapter.xhtml#chapter"/>
          <navPoint id="nav-section" playOrder="2">
            <navLabel><text>Раздел</text></navLabel>
            <content src="../chapter.xhtml#section"/>
          </navPoint>
        </navPoint>
      </navMap>
    </ncx>
    """

private let chapter = """
    <?xml version="1.0" encoding="UTF-8"?>
    <html xmlns="http://www.w3.org/1999/xhtml" xml:lang="ru">
      <head><title>Глава</title><link rel="stylesheet" type="text/css" href="styles.css"/></head>
      <body>
        <div><h1 id="chapter">Глава</h1><p><img src="cover.png" alt="Обложка"/></p></div>
        <div><h2 id="section">Раздел</h2><p>Текст <em>внутри</em> раздела.</p></div>
      </body>
    </html>
    """

@Test(arguments: [false, true])
func readsAndEditsEPUB2WithDirectAndLegacyMetadata(legacyMetadata: Bool) throws {
    let data = try makeEPUB2(legacyMetadata: legacyMetadata)
    var book = try EPUB(data: data)
    #expect(book.version == .epub2)
    #expect(book.version.rawValue == "2.0")
    #expect(book.title == "Старое издание")
    #expect(book.metadata.authors == ["Анна Иванова"])
    #expect(book.metadata.languages == ["ru"])
    #expect(book.identifier == "urn:uuid:dfbc3821-f690-4fe4-be8b-d96458dd2467")
    #expect(book.coverImage?.id == "cover-image")
    #expect(book.coverImage?.location == .archive(path: "OEBPS/cover.png"))
    #expect(book.navigationDocument?.id == "toc-id")
    #expect(book.navigationDocument?.location == .archive(path: "OEBPS/nav/contents.ncx"))
    #expect(book.readingOrder.map(\.resourceID) == ["text-id"])
    #expect(book.guide.first?.type == "text")
    #expect(book.guide.first?.href == "chapter.xhtml#chapter")

    let contents = try book.tableOfContents()
    #expect(contents.first?.title == "Глава")
    #expect(contents.first?.href == "../chapter.xhtml#chapter")
    #expect(contents.first?.children.first?.title == "Раздел")
    #expect(contents.first?.children.first?.href == "../chapter.xhtml#section")

    try book.replaceTitle(with: "Новое <издание> & текст")
    let edited = try book.data()
    let reopened = try EPUB(data: edited)
    #expect(reopened.version == .epub2)
    #expect(reopened.title == "Новое <издание> & текст")
    #expect(try reopened.tableOfContents() == contents)
    #expect(reopened.guide == book.guide)

    let originalArchive = try Archive(data: data, accessMode: .read)
    let editedArchive = try Archive(data: edited, accessMode: .read)
    for entry in originalArchive where entry.path != "OEBPS/book.opf" {
        #expect(try extract(entry.path, from: editedArchive) == extract(entry.path, from: originalArchive))
    }
    let editedOPF = String(decoding: try extract("OEBPS/book.opf", from: editedArchive), as: UTF8.self)
    #expect(editedOPF.contains(#"opf:role="aut""#))
    #expect(editedOPF.contains(#"<dc:date opf:event="publication">2011-01-01</dc:date>"#))
    #expect(!editedOPF.contains("dcterms:modified"))
}

@Test(arguments: ["missing-id", "text-id"])
func reportsMissingOrIncorrectNCXReference(tocID: String) throws {
    let data = try makeEPUB2(tocID: tocID)
    let recovery = try EPUB(data: data, mode: .recovery)
    #expect(recovery.diagnostics.map(\.code) == [.missingNavigationDocument])
    #expect(recovery.diagnostics.map(\.context) == [tocID])
    #expect(recovery.navigationDocument == nil)
    #expect(throws: EPUB.Failure.invalidNavigationDocument) { try recovery.tableOfContents() }
    #expect(throws: EPUB.Failure.invalidBook(recovery.diagnostics)) { try EPUB(data: data) }
    #expect(throws: EPUB.Failure.invalidBook(recovery.diagnostics)) { try recovery.data() }
}

@Test func createsEPUB2WithNCXAndCover() throws {
    let book = try makeNewEPUB2()
    let reopened = try EPUB(data: book.data())
    #expect(reopened.version == .epub2)
    #expect(reopened.title == "Новое издание EPUB 2")
    #expect(reopened.coverImage?.id == "cover")
    #expect(reopened.navigationDocument?.id == "toc")
    #expect(try reopened.resourceData(id: "toc") == Data(ncx.utf8))
    #expect(try reopened.tableOfContents().first?.children.first?.title == "Раздел")
}

@Test func rejectsAnEPUB2NCXWithADifferentPublicationIdentifier() {
    #expect(throws: EPUB.CreationError.invalidNavigation("toc")) {
        try makeNewEPUB2(identifier: "a-different-book")
    }
}

@Test func convertsAnExistingEPUB2ToEPUB3() throws {
    let folder = try epubTestDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let inputURL = folder.appendingPathComponent("source.epub")
    let outputURL = folder.appendingPathComponent("converted.epub")
    let sourceData = try makeEPUB2(legacyMetadata: true)
    try sourceData.write(to: inputURL)
    let source = try EPUB(contentsOf: inputURL)
    let modifiedAt = Date(timeIntervalSince1970: 1_735_689_600)
    let converted = try source.convertedToEPUB3(modifiedAt: modifiedAt)
    try converted.write(to: outputURL)
    let output = try EPUB(contentsOf: outputURL, linkValidation: .onOpen)

    #expect(output.version == .epub3)
    #expect(output.title == source.title)
    #expect(output.identifier == source.identifier)
    #expect(output.authors == source.authors)
    #expect(output.coverImage?.location == source.coverImage?.location)
    #expect(output.resources.filter { $0.mediaType == MediaType.ncx }.count == 1)
    #expect(output.navigationDocument?.mediaType == MediaType.xhtml)
    #expect(output.readingOrder == source.readingOrder)
    #expect(try output.resourceData(id: "cover-image") == source.resourceData(id: "cover-image"))
    #expect(try output.resourceData(id: "styles") == source.resourceData(id: "styles"))
    let contents = try output.tableOfContents()
    let chapter = try #require(contents.first)
    #expect(contents.count == 1)
    #expect(chapter.title == "Глава")
    #expect(chapter.href == "OEBPS/chapter.xhtml#chapter")
    #expect(chapter.children.map(\.title) == ["Раздел"])
    #expect(chapter.children.map(\.href) == ["OEBPS/chapter.xhtml#section"])
    #expect(
        output.packageMetadata.entries.first { $0.kind == .property("dcterms:modified") }?.value
            == "2025-01-01T00:00:00Z"
    )
    let unchanged = try output.convertedToEPUB3(modifiedAt: Date(timeIntervalSince1970: 0))
    #expect(unchanged.packageMetadata == output.packageMetadata)
    #expect(try Data(contentsOf: inputURL) == sourceData)

    #if os(macOS) || os(Linux)
        if let validatorPath = ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"] {
            try validateEPUB(outputURL, with: validatorPath)
        }
    #endif
}

#if os(macOS) || os(Linux)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"] != nil), arguments: [false, true])
    func epub2OutputPassesEPUBCheck(created: Bool) throws {
        let validatorPath = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"])
        let folder = try epubTestDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("book.epub")
        var book: EPUB
        if created {
            book = try makeNewEPUB2()
        } else {
            try makeEPUB2().write(to: file)
            book = try EPUB(contentsOf: file)
            try book.replaceTitle(with: "Проверка EPUB 2")
        }
        try book.write(to: file)

        try validateEPUB(file, with: validatorPath)
    }

    private func validateEPUB(_ file: URL, with validatorPath: String) throws {
        let validator = Process()
        validator.executableURL = URL(fileURLWithPath: validatorPath)
        validator.arguments = [file.path]
        try validator.run()
        validator.waitUntilExit()
        #expect(validator.terminationStatus == 0)
    }
#endif

private func makeNewEPUB2(identifier: String = "urn:uuid:dfbc3821-f690-4fe4-be8b-d96458dd2467") throws -> EPUB {
    let cover = try coverData()
    return try EPUB(
        version: .epub2,
        title: "Новое издание EPUB 2",
        language: "ru",
        identifier: identifier,
        authors: ["Анна Иванова"],
        assets: [
            .init(
                id: "chapter",
                mediaType: .xhtml,
                source: .file(path: "OEBPS/chapter.xhtml", data: Data(chapter.utf8))
            ),
            .init(
                id: "toc",
                mediaType: .ncx,
                source: .file(path: "OEBPS/nav/contents.ncx", data: Data(ncx.utf8))
            ),
            .init(id: "cover", mediaType: .png, source: .file(path: "OEBPS/cover.png", data: cover)),
            .init(
                id: "css",
                mediaType: .css,
                source: .file(path: "OEBPS/styles.css", data: Data("p { color: black; }".utf8))
            ),
        ],
        readingOrder: [.init(resourceID: "chapter")],
        navigationID: "toc",
        coverImageID: "cover"
    )
}

private func makeEPUB2(legacyMetadata: Bool = false, tocID: String = "toc-id") throws -> Data {
    let metadata =
        legacyMetadata
        ? "<dc-metadata>\(dublinCore)</dc-metadata><x-metadata>\(coverMetadata)</x-metadata>"
        : dublinCore + coverMetadata
    let opf = """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="id">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:opf="http://www.idpf.org/2007/opf">
            \(metadata)
          </metadata>
          <manifest>
            <item id="text-id" href="chapter.xhtml" media-type="application/xhtml+xml"/>
            <item id="toc-id" href="nav/contents.ncx" media-type="application/x-dtbncx+xml"/>
            <item id="cover-image" href="cover.png" media-type="image/png"/>
            <item id="styles" href="styles.css" media-type="text/css"/>
          </manifest>
          <spine toc="\(tocID)"><itemref idref="text-id"/></spine>
          <guide><reference href="chapter.xhtml#chapter" type="text" title="Начало"/></guide>
        </package>
        """
    let cover = try coverData()
    let entries = [
        ("mimetype", "application/epub+zip"),
        ("META-INF/container.xml", container),
        ("OEBPS/book.opf", opf),
        ("OEBPS/chapter.xhtml", chapter),
        ("OEBPS/nav/contents.ncx", ncx),
        ("OEBPS/styles.css", "p { color: black; }"),
    ].map { ($0.0, Data($0.1.utf8)) }
    return try makeEPUBArchive(entries + [("OEBPS/cover.png", cover)])
}

private func coverData() throws -> Data {
    try #require(
        Data(
            base64Encoded:
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII="
        )
    )
}
